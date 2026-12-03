import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../core/comic/comic_templates.dart';
import '../../../core/utils/app_logger.dart';
import '../../../core/utils/app_support_directory.dart';
import '../../models/comic/comic_models.dart';

/// 漫画工程本地仓储（统一落盘在 `user-data/comic_projects/`）。
///
/// 目录布局：
/// ```text
/// user-data/comic_projects/
/// ├── index.json
/// └── <projectId>/
///     ├── project.json          # 原子 .tmp 写入防坏档
///     ├── assets/panels/        # 分镜生成图与候选历史图
///     ├── assets/refs/          # 分镜私有图生图/Vibe/PreciseRef 副本
///     ├── assets/stickers/      # 导入到工程内的贴纸副本
///     └── thumbnails/           # 页面缩略图
/// ```
class ComicProjectRepository {
  ComicProjectRepository({Future<String> Function()? rootPathResolver})
    : _rootPathResolver =
          rootPathResolver ?? (() => getUserAssetPath('comic_projects'));

  static const _uuid = Uuid();
  final Future<String> Function() _rootPathResolver;

  Future<Directory> rootDir() async {
    final dir = Directory(await _rootPathResolver());
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<Directory> projectDir(String projectId) async {
    final root = await rootDir();
    final dir = Directory(p.join(root.path, projectId));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> _indexFile() async {
    final root = await rootDir();
    return File(p.join(root.path, 'index.json'));
  }

  Future<void> _atomicWriteString(File target, String content) async {
    final parent = target.parent;
    if (!await parent.exists()) {
      await parent.create(recursive: true);
    }
    final tmp = File('${target.path}.tmp.${_uuid.v4()}');
    await tmp.writeAsString(content, flush: true);
    try {
      await tmp.rename(target.path);
    } on FileSystemException {
      // Windows 下目标已存在时先删后改名兜底
      if (await target.exists()) {
        await target.delete();
      }
      await tmp.rename(target.path);
    }
  }

  Future<void> _atomicWriteBytes(File target, Uint8List bytes) async {
    final parent = target.parent;
    if (!await parent.exists()) {
      await parent.create(recursive: true);
    }
    final tmp = File('${target.path}.tmp.${_uuid.v4()}');
    await tmp.writeAsBytes(bytes, flush: true);
    try {
      await tmp.rename(target.path);
    } on FileSystemException {
      if (await target.exists()) {
        await target.delete();
      }
      await tmp.rename(target.path);
    }
  }

  /// 读取全部工程摘要列表（按最近修改降序）。
  Future<List<ComicProjectSummary>> listProjects() async {
    final file = await _indexFile();
    if (await file.exists()) {
      try {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map && decoded['projects'] is List) {
          final items = (decoded['projects'] as List)
              .whereType<Map>()
              .map(
                (e) =>
                    ComicProjectSummary.fromJson(Map<String, dynamic>.from(e)),
              )
              .where((e) => e.id.isNotEmpty)
              .toList();
          items.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
          return items;
        }
      } catch (e) {
        AppLogger.w('读取漫画工程索引失败，尝试扫描目录重建: $e', 'ComicProjectRepo');
      }
    }
    return _rebuildIndexFromDisk();
  }

  Future<List<ComicProjectSummary>> _rebuildIndexFromDisk() async {
    final root = await rootDir();
    final summaries = <ComicProjectSummary>[];
    await for (final entity in root.list(followLinks: false)) {
      if (entity is! Directory) continue;
      final projectFile = File(p.join(entity.path, 'project.json'));
      if (!await projectFile.exists()) continue;
      try {
        final decoded = jsonDecode(await projectFile.readAsString());
        if (decoded is Map) {
          final project = ComicProject.fromJson(
            Map<String, dynamic>.from(decoded),
          );
          summaries.add(project.toSummary());
        }
      } catch (e) {
        AppLogger.w('跳过损坏的漫画工程 ${entity.path}: $e', 'ComicProjectRepo');
      }
    }
    summaries.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    await _writeIndex(summaries);
    return summaries;
  }

  Future<void> _writeIndex(List<ComicProjectSummary> summaries) async {
    final file = await _indexFile();
    final payload = jsonEncode({
      'format': 'wof-comic-projects-index',
      'schemaVersion': 1,
      'updatedAt': DateTime.now().toIso8601String(),
      'projects': summaries.map((e) => e.toJson()).toList(),
    });
    await _atomicWriteString(file, payload);
  }

  /// 创建并落盘一个新的空白漫画工程。
  Future<ComicProject> createProject({
    String title = '未命名漫画',
    ComicLayoutType initialLayout = ComicLayoutType.portrait,
    String initialTemplateId = 'blank',
    ComicReadingDirection readingDirection = ComicReadingDirection.rtl,
  }) async {
    final now = DateTime.now();
    final firstPage = createBlankComicPage(
      layout: initialLayout,
      templateId: initialTemplateId,
      readingDirection: readingDirection,
      title: '第 1 页',
      order: 0,
    );
    final project = ComicProject(
      id: _uuid.v4(),
      title: title,
      readingDirection: readingDirection,
      defaultSinglePageWidth: initialLayout.sectionWidth,
      defaultSinglePageHeight: initialLayout.sectionHeight,
      pages: [firstPage],
      activePageId: firstPage.id,
      createdAt: now,
      updatedAt: now,
    );
    await saveProject(project);
    return project;
  }

  /// 读取完整漫画工程。
  Future<ComicProject?> loadProject(String projectId) async {
    final dir = await projectDir(projectId);
    final file = File(p.join(dir.path, 'project.json'));
    if (!await file.exists()) return null;
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return null;
      return ComicProject.fromJson(Map<String, dynamic>.from(decoded));
    } catch (e) {
      AppLogger.e('加载漫画工程失败 ($projectId): $e', 'ComicProjectRepo');
      return null;
    }
  }

  /// 原子保存完整漫画工程并同步更新索引。
  Future<void> saveProject(
    ComicProject project, {
    String? coverThumbnailPath,
  }) async {
    final dir = await projectDir(project.id);
    for (final sub in [
      p.join('assets', 'panels'),
      p.join('assets', 'refs'),
      p.join('assets', 'stickers'),
      'thumbnails',
    ]) {
      final subDir = Directory(p.join(dir.path, sub));
      if (!await subDir.exists()) {
        await subDir.create(recursive: true);
      }
    }

    final file = File(p.join(dir.path, 'project.json'));
    await _atomicWriteString(
      file,
      const JsonEncoder.withIndent('  ').convert(project.toJson()),
    );

    final summaries = await listProjects();
    final nextSummary = project.toSummary(
      coverThumbnailPath: coverThumbnailPath,
    );
    final updated = [
      nextSummary,
      ...summaries.where((s) => s.id != project.id),
    ];
    updated.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    await _writeIndex(updated);
  }

  /// 删除整个漫画工程目录并从索引移除。
  Future<void> deleteProject(String projectId) async {
    final root = await rootDir();
    final dir = Directory(p.join(root.path, projectId));
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
    final summaries = await listProjects();
    await _writeIndex(summaries.where((s) => s.id != projectId).toList());
  }

  /// 将相对工程目录的资源路径解析为绝对 [File]（防路径穿越）。
  Future<File> resolveAssetFile(String projectId, String relativePath) async {
    final dir = await projectDir(projectId);
    final normalized = p.normalize(relativePath.replaceAll('\\', '/'));
    if (p.isAbsolute(normalized) || normalized.startsWith('..')) {
      throw ArgumentError('Invalid relative comic asset path: $relativePath');
    }
    return File(p.join(dir.path, normalized));
  }

  /// 读取相对工程目录的二进制资产；不存在时返回 null。
  Future<Uint8List?> readAssetBytes(
    String projectId,
    String relativePath,
  ) async {
    try {
      final file = await resolveAssetFile(projectId, relativePath);
      if (!await file.exists()) return null;
      return await file.readAsBytes();
    } catch (_) {
      return null;
    }
  }

  /// 将分镜图片写入 `assets/panels/` 并返回相对路径。
  Future<String> savePanelImageBytes(
    String projectId,
    Uint8List bytes, {
    String extension = 'png',
    String? preferredFileName,
  }) async {
    final ext = extension.replaceAll('.', '').toLowerCase();
    final fileName = preferredFileName ?? '${_uuid.v4()}.$ext';
    final rel = 'assets/panels/$fileName';
    final target = await resolveAssetFile(projectId, rel);
    await _atomicWriteBytes(target, bytes);
    return rel;
  }

  /// 将分镜私有参考图（img2img/Vibe/PreciseRef）写入 `assets/refs/` 并返回相对路径。
  Future<String> saveRefImageBytes(
    String projectId,
    Uint8List bytes, {
    String extension = 'png',
    String prefix = 'ref',
  }) async {
    final ext = extension.replaceAll('.', '').toLowerCase();
    final rel = 'assets/refs/${prefix}_${_uuid.v4()}.$ext';
    final target = await resolveAssetFile(projectId, rel);
    await _atomicWriteBytes(target, bytes);
    return rel;
  }

  /// 将外部贴纸或自定义图片气泡拷贝进工程 `assets/stickers/` 以保证工程包自包含。
  Future<String> saveProjectStickerBytes(
    String projectId,
    Uint8List bytes, {
    String extension = 'png',
  }) async {
    final ext = extension.replaceAll('.', '').toLowerCase();
    final rel = 'assets/stickers/${_uuid.v4()}.$ext';
    final target = await resolveAssetFile(projectId, rel);
    await _atomicWriteBytes(target, bytes);
    return rel;
  }

  /// 保存页面缩略图到 `thumbnails/<pageId>.png` 并返回相对路径。
  Future<String> saveThumbnailBytes(
    String projectId,
    String pageId,
    Uint8List pngBytes,
  ) async {
    final rel = 'thumbnails/$pageId.png';
    final target = await resolveAssetFile(projectId, rel);
    await _atomicWriteBytes(target, pngBytes);
    return rel;
  }
}
