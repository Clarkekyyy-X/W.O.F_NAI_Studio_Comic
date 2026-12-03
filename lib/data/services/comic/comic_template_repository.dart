import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../core/utils/app_logger.dart';
import '../../../core/utils/app_support_directory.dart';
import '../../models/comic/comic_models.dart';

/// 用户自定义分镜模板与模板管理覆盖配置仓储（统一落盘在 `user-data/comic_templates/`）。
///
/// - 每套自定义模板独立存为 `<uuid>.template.json`，支持直接拷贝分享与目录热扫描；
/// - 模板分类移动、排序、收藏、隐藏、自定义分类与重命名覆盖配置原子落盘在 `overrides.json`。
class ComicTemplateRepository {
  ComicTemplateRepository({Future<String> Function()? rootPathResolver})
    : _rootPathResolver =
          rootPathResolver ?? (() => getUserAssetPath('comic_templates'));

  static const _uuid = Uuid();
  static const fileSuffix = '.template.json';
  static const overridesFileName = 'overrides.json';
  static const bundleFormatId = 'wof-comic-template-bundle';
  static const bundleSchemaVersion = 1;

  final Future<String> Function() _rootPathResolver;

  Future<Directory> rootDir() async {
    final dir = Directory(await _rootPathResolver());
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> _fileFor(String templateId) async {
    final dir = await rootDir();
    final safeId = templateId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
    if (safeId.isEmpty) {
      throw ArgumentError('Invalid template id: $templateId');
    }
    return File(p.join(dir.path, '$safeId$fileSuffix'));
  }

  Future<File> _overridesFile() async {
    final dir = await rootDir();
    return File(p.join(dir.path, overridesFileName));
  }

  Future<void> _atomicWriteString(File target, String content) async {
    final tmp = File('${target.path}.tmp.${_uuid.v4()}');
    await tmp.writeAsString(content, flush: true);
    try {
      await tmp.rename(target.path);
    } on FileSystemException {
      if (await target.exists()) await target.delete();
      await tmp.rename(target.path);
    }
  }

  /// 校验导入或读取的 JSON 模板对象是否合法。
  bool isValidTemplateJson(Map<String, dynamic> json) {
    if (json['format'] != null && json['format'] != ComicTemplate.formatId) {
      return false;
    }
    final panels = json['panels'];
    if (panels is! List || panels.isEmpty) return false;
    for (final panel in panels) {
      if (panel is! Map) return false;
      final points = panel['points'];
      if (points is! List || points.length < 3) return false;
      for (final pt in points) {
        if (pt is! Map) return false;
        final x = pt['x'];
        final y = pt['y'];
        if (x is! num || y is! num || !x.isFinite || !y.isFinite) return false;
      }
    }
    return true;
  }

  /// 扫描 `user-data/comic_templates/` 下所有合法 `.template.json` 自定义模板。
  Future<List<ComicTemplate>> listCustomTemplates() async {
    final dir = await rootDir();
    final result = <ComicTemplate>[];
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File || !entity.path.endsWith(fileSuffix)) continue;
      try {
        final decoded = jsonDecode(await entity.readAsString());
        if (decoded is! Map) continue;
        final map = Map<String, dynamic>.from(decoded);
        if (!isValidTemplateJson(map)) continue;
        final parsed = ComicTemplate.fromJson(map);
        final tpl = parsed.copyWith(
          custom: true,
          category: map['category'] is String
              ? parsed.category
              : ComicTemplateCategory.custom,
        );
        if (tpl.id.isNotEmpty && tpl.panels.isNotEmpty) {
          result.add(tpl);
        }
      } catch (e) {
        AppLogger.w('跳过损坏的自定义分镜模板 ${entity.path}: $e', 'ComicTemplateRepo');
      }
    }
    result.sort((a, b) {
      final ta =
          a.updatedAt ?? a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final tb =
          b.updatedAt ?? b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return tb.compareTo(ta);
    });
    return result;
  }

  /// 保存新的自定义分镜模板（若未指定有效分类，默认归入 `custom`）。
  Future<ComicTemplate> saveCustomTemplate(ComicTemplate template) async {
    final now = DateTime.now();
    final normalized = template.copyWith(
      id: template.id.isEmpty ? _uuid.v4() : template.id,
      custom: true,
      category: ComicTemplateCategory.custom,
      createdAt: template.createdAt ?? now,
      updatedAt: now,
    );
    final file = await _fileFor(normalized.id);
    await _atomicWriteString(
      file,
      const JsonEncoder.withIndent('  ').convert(normalized.toJson()),
    );
    return normalized;
  }

  /// 二次编辑更新已有自定义模板的名称、分类、标签或几何布局（保留原 ID 与创建时间）。
  Future<ComicTemplate> updateCustomTemplate(ComicTemplate template) async {
    if (template.id.trim().isEmpty) {
      return saveCustomTemplate(template);
    }
    final now = DateTime.now();
    final normalized = template.copyWith(
      custom: true,
      createdAt: template.createdAt ?? now,
      updatedAt: now,
    );
    final file = await _fileFor(normalized.id);
    await _atomicWriteString(
      file,
      const JsonEncoder.withIndent('  ').convert(normalized.toJson()),
    );
    return normalized;
  }

  /// 重命名自定义分镜模板。
  Future<ComicTemplate?> renameCustomTemplate(
    String templateId,
    String newName,
  ) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return null;
    final list = await listCustomTemplates();
    final existing = list.where((t) => t.id == templateId).firstOrNull;
    if (existing == null) return null;
    return updateCustomTemplate(
      existing.copyWith(nameZh: trimmed, nameEn: trimmed),
    );
  }

  /// 删除自定义分镜模板。
  Future<void> deleteCustomTemplate(String templateId) async {
    final file = await _fileFor(templateId);
    if (await file.exists()) {
      await file.delete();
    }
  }

  /// 从外部 JSON 字符串导入一套自定义模板（分配新 ID 防冲突）。
  Future<ComicTemplate> importTemplateFromJson(String rawJson) async {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map) {
      throw const FormatException('Invalid comic template JSON');
    }
    final map = Map<String, dynamic>.from(decoded);
    if (!isValidTemplateJson(map)) {
      throw const FormatException('Unsupported or corrupted comic template');
    }
    final parsed = ComicTemplate.fromJson(map).copyWith(
      id: _uuid.v4(),
      custom: true,
      category: ComicTemplateCategory.custom,
    );
    return saveCustomTemplate(parsed);
  }

  /// 将任意模板导出为带缩进的 JSON 字符串。
  String exportTemplateToJson(ComicTemplate template) {
    return const JsonEncoder.withIndent('  ').convert(template.toJson());
  }

  /// 将多套（或单套）模板导出为可分享的模板包 JSON 字符串。
  String exportTemplateBundleJson(List<ComicTemplate> templates) {
    return const JsonEncoder.withIndent('  ').convert({
      'format': bundleFormatId,
      'schemaVersion': bundleSchemaVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'templates': templates.map((t) => t.toJson()).toList(),
    });
  }

  /// 导入单模板 JSON 或整组模板包 JSON（`.json`），自动分配新 UUID 并保存为自定义模板。
  Future<List<ComicTemplate>> importTemplateBundleJson(String rawJson) async {
    final decoded = jsonDecode(rawJson);
    final rawItems = <Map<String, dynamic>>[];

    if (decoded is List) {
      for (final item in decoded) {
        if (item is Map) {
          rawItems.add(Map<String, dynamic>.from(item));
        }
      }
    } else if (decoded is Map) {
      final map = Map<String, dynamic>.from(decoded);
      if (map['templates'] is List) {
        for (final item in map['templates'] as List) {
          if (item is Map) {
            rawItems.add(Map<String, dynamic>.from(item));
          }
        }
      } else if (isValidTemplateJson(map)) {
        rawItems.add(map);
      }
    }

    if (rawItems.isEmpty) {
      throw const FormatException('No valid comic templates found in JSON');
    }

    final saved = <ComicTemplate>[];
    for (final map in rawItems) {
      if (!isValidTemplateJson(map)) continue;
      final parsed = ComicTemplate.fromJson(map).copyWith(
        id: _uuid.v4(),
        custom: true,
        category: ComicTemplateCategory.custom,
      );
      saved.add(await saveCustomTemplate(parsed));
    }
    if (saved.isEmpty) {
      throw const FormatException('All templates in bundle failed validation');
    }
    return saved;
  }

  // ==========================================================================
  // 模板管理覆盖配置持久化 (`overrides.json`)
  // ==========================================================================

  /// 读取模板管理覆盖配置（不存在或损坏时安全回退为空配置）。
  Future<ComicTemplateOverrides> loadOverrides() async {
    final file = await _overridesFile();
    if (!await file.exists()) return ComicTemplateOverrides.empty;
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return ComicTemplateOverrides.empty;
      return ComicTemplateOverrides.fromJson(
        Map<String, dynamic>.from(decoded),
      );
    } catch (e) {
      AppLogger.w('读取模板管理覆盖配置失败，已回退默认配置: $e', 'ComicTemplateRepo');
      return ComicTemplateOverrides.empty;
    }
  }

  /// 原子保存模板管理覆盖配置到 `user-data/comic_templates/overrides.json`。
  Future<void> saveOverrides(ComicTemplateOverrides overrides) async {
    final file = await _overridesFile();
    await _atomicWriteString(
      file,
      const JsonEncoder.withIndent('  ').convert(overrides.toJson()),
    );
  }

  /// 清空模板管理覆盖配置，恢复全部默认分类、顺序与名称。
  Future<void> resetOverrides() async {
    final file = await _overridesFile();
    if (await file.exists()) {
      await file.delete();
    }
  }
}
