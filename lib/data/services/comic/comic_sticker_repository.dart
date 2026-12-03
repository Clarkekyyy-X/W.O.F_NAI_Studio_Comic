import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show BlendMode;

import 'package:flutter/services.dart' show AssetBundle, rootBundle;
import 'package:path/path.dart' as p;

import '../../../core/utils/app_logger.dart';
import '../../../core/utils/app_support_directory.dart';
import '../../../core/utils/file_explorer_utils.dart';

/// 漫画贴纸分区元数据（内置三分区 + 用户自定义分区）。
class ComicStickerPackInfo {
  const ComicStickerPackInfo({
    required this.id,
    required this.nameZh,
    required this.nameEn,
    required this.nameJa,
    required this.isMature,
    required this.order,
    required this.count,
  });

  final String id;
  final String nameZh;
  final String nameEn;
  final String nameJa;
  final bool isMature;
  final int order;
  final int count;

  factory ComicStickerPackInfo.fromJson(Map<String, dynamic> json) {
    return ComicStickerPackInfo(
      id: (json['id'] as String?) ?? '',
      nameZh: (json['name_zh'] as String?) ?? '',
      nameEn: (json['name_en'] as String?) ?? '',
      nameJa: (json['name_ja'] as String?) ?? '',
      isMature: (json['is_mature'] as bool?) ?? false,
      order: (json['order'] as num?)?.toInt() ?? 0,
      count: (json['count'] as num?)?.toInt() ?? 0,
    );
  }

  ComicStickerPackInfo copyWith({int? count}) {
    return ComicStickerPackInfo(
      id: id,
      nameZh: nameZh,
      nameEn: nameEn,
      nameJa: nameJa,
      isMature: isMature,
      order: order,
      count: count ?? this.count,
    );
  }
}

/// 单枚漫画贴纸元数据（同时兼容 Flutter 内置资产与用户本地文件）。
class ComicStickerEntry {
  const ComicStickerEntry({
    required this.id,
    required this.pack,
    required this.category,
    required this.categoryZh,
    required this.nameZh,
    required this.nameEn,
    required this.nameJa,
    required this.tags,
    required this.assetPath,
    this.svgAssetPath,
    required this.isBuiltin,
    required this.format,
    required this.width,
    required this.height,
    required this.defaultBlendMode,
    required this.tintable,
    required this.tileable,
    required this.isMature,
    required this.license,
  });

  final String id;
  final String pack;
  final String category;
  final String categoryZh;
  final String nameZh;
  final String nameEn;
  final String nameJa;
  final List<String> tags;

  /// 内置贴纸为 Flutter asset key（如 `assets/comic_stickers/...`）；
  /// 自定义贴纸为本机绝对文件路径。
  final String assetPath;

  /// 可选伴生纯矢量 SVG 资产路径（仅内置矢量类贴纸提供）。
  final String? svgAssetPath;

  final bool isBuiltin;
  final String format; // png | webp | svg
  final int width;
  final int height;
  final String defaultBlendMode; // normal | multiply | screen
  final bool tintable;
  final bool tileable;
  final bool isMature;
  final String license;

  BlendMode get blendMode {
    switch (defaultBlendMode.toLowerCase()) {
      case 'multiply':
        return BlendMode.multiply;
      case 'screen':
        return BlendMode.screen;
      default:
        return BlendMode.srcOver;
    }
  }

  bool get isSvg => format.toLowerCase() == 'svg';

  bool matchesQuery(String rawQuery) {
    final q = rawQuery.trim().toLowerCase();
    if (q.isEmpty) return true;
    final tokens = q.split(RegExp(r'\s+')).where((t) => t.isNotEmpty);
    final haystack = <String>[
      id,
      nameZh,
      nameEn,
      nameJa,
      category,
      categoryZh,
      ...tags,
    ].join(' ').toLowerCase();
    for (final token in tokens) {
      if (!haystack.contains(token)) return false;
    }
    return true;
  }

  factory ComicStickerEntry.fromBuiltinJson(
    Map<String, dynamic> json, {
    String assetRoot = ComicStickerRepository.assetRoot,
  }) {
    final relFile = ((json['file'] as String?) ?? '').replaceAll('\\', '/');
    final relSvg = (json['svg_file'] as String?)?.replaceAll('\\', '/');
    final rawTags = json['tags'];
    final tags = rawTags is List
        ? rawTags.whereType<String>().toList(growable: false)
        : const <String>[];
    return ComicStickerEntry(
      id: (json['id'] as String?) ?? relFile,
      pack: (json['pack'] as String?) ?? '01_manga_general',
      category: (json['category'] as String?) ?? 'general',
      categoryZh:
          (json['category_zh'] as String?) ??
          (json['category'] as String?) ??
          '通用',
      nameZh: (json['name_zh'] as String?) ?? '',
      nameEn: (json['name_en'] as String?) ?? '',
      nameJa: (json['name_ja'] as String?) ?? '',
      tags: tags,
      assetPath: '$assetRoot/$relFile',
      svgAssetPath: (relSvg != null && relSvg.isNotEmpty)
          ? '$assetRoot/$relSvg'
          : null,
      isBuiltin: true,
      format: (json['format'] as String?) ?? 'png',
      width: (json['width'] as num?)?.toInt() ?? 512,
      height: (json['height'] as num?)?.toInt() ?? 512,
      defaultBlendMode: (json['default_blend_mode'] as String?) ?? 'normal',
      tintable: (json['tintable'] as bool?) ?? false,
      tileable: (json['tileable'] as bool?) ?? false,
      isMature: (json['is_mature'] as bool?) ?? false,
      license: (json['license'] as String?) ?? 'CC0-1.0',
    );
  }
}

/// 外部免费/开源漫画素材推荐站条目。
class ComicExternalStickerSource {
  const ComicExternalStickerSource({
    required this.id,
    required this.name,
    required this.url,
    required this.formats,
    required this.license,
    required this.redistributable,
    required this.tags,
    required this.descriptionZh,
    required this.categoryId,
    required this.categoryNameZh,
  });

  final String id;
  final String name;
  final String url;
  final List<String> formats;
  final String license;
  final bool redistributable;
  final List<String> tags;
  final String descriptionZh;
  final String categoryId;
  final String categoryNameZh;

  factory ComicExternalStickerSource.fromJson(
    Map<String, dynamic> json, {
    required String categoryId,
    required String categoryNameZh,
  }) {
    return ComicExternalStickerSource(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      url: (json['url'] as String?) ?? '',
      formats: (json['formats'] is List)
          ? (json['formats'] as List).whereType<String>().toList(growable: false)
          : const <String>[],
      license: (json['license'] as String?) ?? '',
      redistributable: (json['redistributable'] as bool?) ?? false,
      tags: (json['tags'] is List)
          ? (json['tags'] as List).whereType<String>().toList(growable: false)
          : const <String>[],
      descriptionZh: (json['description_zh'] as String?) ?? '',
      categoryId: categoryId,
      categoryNameZh: categoryNameZh,
    );
  }
}

class ComicExternalStickerCategory {
  const ComicExternalStickerCategory({
    required this.id,
    required this.nameZh,
    required this.nameEn,
    required this.sources,
  });

  final String id;
  final String nameZh;
  final String nameEn;
  final List<ComicExternalStickerSource> sources;

  factory ComicExternalStickerCategory.fromJson(Map<String, dynamic> json) {
    final id = (json['id'] as String?) ?? '';
    final nameZh = (json['name_zh'] as String?) ?? '';
    final nameEn = (json['name_en'] as String?) ?? '';
    final rawSources = json['sources'];
    final sources = rawSources is List
        ? rawSources
              .whereType<Map<String, dynamic>>()
              .map(
                (item) => ComicExternalStickerSource.fromJson(
                  item,
                  categoryId: id,
                  categoryNameZh: nameZh,
                ),
              )
              .toList(growable: false)
        : const <ComicExternalStickerSource>[];
    return ComicExternalStickerCategory(
      id: id,
      nameZh: nameZh,
      nameEn: nameEn,
      sources: sources,
    );
  }
}

/// 贴纸收藏与最近使用本地持久化记录（位于 `user-data/comic_stickers/user_prefs.json`）。
class ComicStickerUserPrefs {
  const ComicStickerUserPrefs({
    this.favorites = const <String>[],
    this.recent = const <String>[],
  });

  final List<String> favorites;
  final List<String> recent;

  factory ComicStickerUserPrefs.fromJson(Map<String, dynamic> json) {
    return ComicStickerUserPrefs(
      favorites: (json['favorites'] is List)
          ? (json['favorites'] as List).whereType<String>().toList(growable: false)
          : const <String>[],
      recent: (json['recent'] is List)
          ? (json['recent'] as List).whereType<String>().toList(growable: false)
          : const <String>[],
    );
  }

  Map<String, dynamic> toJson() => {
    'schema_version': 1,
    'favorites': favorites,
    'recent': recent,
  };

  ComicStickerUserPrefs copyWith({
    List<String>? favorites,
    List<String>? recent,
  }) {
    return ComicStickerUserPrefs(
      favorites: favorites ?? this.favorites,
      recent: recent ?? this.recent,
    );
  }
}

/// WOF 漫画贴纸库仓储：
/// - 读取打包内置的 `assets/comic_stickers/manifest.json` 与 `external_sources.json`
/// - 热扫描 `user-data/comic_stickers/custom/` 下用户直接放入的 PNG/WebP/SVG（文件夹名自动成为子分类）
/// - 管理 `user-data/comic_stickers/user_prefs.json` 收藏与最近使用记录
/// - 一键在系统文件管理器打开自定义贴纸目录
class ComicStickerRepository {
  ComicStickerRepository({
    Future<String> Function(String folder)? resolveUserAssetPath,
  }) : _resolveUserAssetPath = resolveUserAssetPath ?? getUserAssetPath;

  static const String assetRoot = 'assets/comic_stickers';
  static const String manifestAssetPath = '$assetRoot/manifest.json';
  static const String externalSourcesAssetPath =
      '$assetRoot/external_sources.json';
  static const String userFolderName = 'comic_stickers';
  static const String customPackId = 'custom';
  static const String uncategorizedKey = '_uncategorized';
  static const String uncategorizedLabel = '未分类';
  static const Set<String> supportedExtensions = {'.png', '.webp', '.svg'};

  final Future<String> Function(String folder) _resolveUserAssetPath;

  Future<String> getStickersRootPath() =>
      _resolveUserAssetPath(userFolderName);

  Future<String> getCustomStickersPath() async =>
      p.join(await getStickersRootPath(), 'custom');

  Future<String> _getUserPrefsPath() async =>
      p.join(await getStickersRootPath(), 'user_prefs.json');

  /// 确保 `user-data/comic_stickers/custom/` 目录存在；首次创建时写入使用说明。
  Future<Directory> ensureCustomStickersDir() async {
    final customPath = await getCustomStickersPath();
    final dir = Directory(customPath);
    final existed = await dir.exists();
    if (!existed) {
      await dir.create(recursive: true);
      final readme = File(p.join(customPath, 'README_贴纸导入说明.txt'));
      if (!await readme.exists()) {
        await readme.writeAsString(
          'W.O.F NAI Studio 漫画工作台 — 自定义贴纸目录说明\n'
          '==============================================\n'
          '1. 将任意透明 PNG / WebP / SVG 贴纸直接放进本目录，或在里面新建子文件夹分类存放。\n'
          '2. 每个子文件夹名称会自动成为「自定义」分区下的二级分类标签。\n'
          '3. 放入后在漫画工作台右侧「贴纸库」点击刷新按钮即可立即使用。\n',
          flush: true,
        );
      }
    }
    return dir;
  }

  /// 读取内置预置三分区贴纸包清单。
  Future<
    ({
      List<ComicStickerPackInfo> packs,
      List<ComicStickerEntry> items,
    })
  >
  loadBuiltinStickers({AssetBundle? bundle}) async {
    final b = bundle ?? rootBundle;
    final raw = await b.loadString(manifestAssetPath);
    final decoded = jsonDecode(raw) as Map<String, dynamic>;

    final rawPacks = decoded['packs'];
    final packs = rawPacks is List
        ? rawPacks
              .whereType<Map<String, dynamic>>()
              .map(ComicStickerPackInfo.fromJson)
              .toList(growable: false)
        : const <ComicStickerPackInfo>[];

    final rawItems = decoded['items'];
    final items = rawItems is List
        ? rawItems
              .whereType<Map<String, dynamic>>()
              .map(ComicStickerEntry.fromBuiltinJson)
              .toList(growable: false)
        : const <ComicStickerEntry>[];

    final sortedPacks = List<ComicStickerPackInfo>.from(packs)
      ..sort((a, b) => a.order.compareTo(b.order));
    return (packs: sortedPacks, items: items);
  }

  /// 读取内置推荐外部免费/开源漫画素材站列表。
  Future<List<ComicExternalStickerCategory>> loadExternalSources({
    AssetBundle? bundle,
  }) async {
    try {
      final b = bundle ?? rootBundle;
      final raw = await b.loadString(externalSourcesAssetPath);
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final rawCats = decoded['categories'];
      if (rawCats is! List) return const <ComicExternalStickerCategory>[];
      return rawCats
          .whereType<Map<String, dynamic>>()
          .map(ComicExternalStickerCategory.fromJson)
          .toList(growable: false);
    } catch (e, st) {
      AppLogger.w(
        'Failed to load comic external sticker sources: $e',
        'ComicStickerRepository',
      );
      AppLogger.d('$st', 'ComicStickerRepository');
      return const <ComicExternalStickerCategory>[];
    }
  }

  /// 热扫描 `user-data/comic_stickers/custom/` 下用户自定义导入的 PNG/WebP/SVG。
  Future<List<ComicStickerEntry>> scanCustomStickers() async {
    final customDir = await ensureCustomStickersDir();
    final rootPath = customDir.path;
    final entries = <ComicStickerEntry>[];
    final folderMetaCache = <String, Map<String, dynamic>>{};

    await for (final entity in customDir.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File) continue;
      final ext = p.extension(entity.path).toLowerCase();
      if (!supportedExtensions.contains(ext)) continue;

      final relPath = p.relative(entity.path, from: rootPath);
      final parts = p.split(relPath);
      if (parts.isEmpty) continue;
      // 忽略隐藏目录/隐藏文件（如 .cache / .DS_Store）
      if (parts.any((segment) => segment.startsWith('.'))) continue;

      final String categoryKey;
      final String categoryLabel;
      if (parts.length == 1) {
        categoryKey = uncategorizedKey;
        categoryLabel = uncategorizedLabel;
      } else {
        categoryKey = parts.first;
        categoryLabel = parts.first == uncategorizedKey
            ? uncategorizedLabel
            : parts.first;
      }

      // 读取可选的同级 pack.json 覆盖（如自定义混合模式、标签）
      final dirPath = p.dirname(entity.path);
      final folderMeta = folderMetaCache[dirPath] ??= await _readOptionalPackMeta(
        dirPath,
      );

      final relPosix = parts.join('/');
      final baseName = p.basenameWithoutExtension(entity.path);
      final cleanTitle = _cleanDisplayName(baseName);
      final dims = ext == '.png'
          ? await _readPngDimensions(entity)
          : (width: 512, height: 512);

      final defaultBlend =
          (folderMeta['default_blend_mode'] as String?) ?? 'normal';
      final tintable = (folderMeta['tintable'] as bool?) ?? (ext == '.svg');
      final tileable = (folderMeta['tileable'] as bool?) ?? false;
      final extraTags = folderMeta['tags'] is List
          ? (folderMeta['tags'] as List).whereType<String>().toList()
          : const <String>[];

      entries.add(
        ComicStickerEntry(
          id: 'custom:$relPosix',
          pack: customPackId,
          category: categoryKey,
          categoryZh: categoryLabel,
          nameZh: cleanTitle,
          nameEn: cleanTitle,
          nameJa: cleanTitle,
          tags: <String>[
            '自定义',
            'custom',
            categoryLabel,
            cleanTitle,
            ...extraTags,
          ],
          assetPath: entity.path,
          svgAssetPath: ext == '.svg' ? entity.path : null,
          isBuiltin: false,
          format: ext.substring(1),
          width: dims.width,
          height: dims.height,
          defaultBlendMode: defaultBlend,
          tintable: tintable,
          tileable: tileable,
          isMature: false,
          license: 'USER-CUSTOM',
        ),
      );
    }

    entries.sort((a, b) {
      final catCmp = a.categoryZh.compareTo(b.categoryZh);
      if (catCmp != 0) return catCmp;
      return a.nameZh.compareTo(b.nameZh);
    });
    return entries;
  }

  /// 导入外部单张贴纸文件到 `custom/<categoryFolder>/` 目录。
  Future<ComicStickerEntry?> importCustomStickerFile(
    String sourceFilePath, {
    String? categoryFolder,
  }) async {
    final src = File(sourceFilePath);
    if (!await src.exists()) return null;
    final ext = p.extension(src.path).toLowerCase();
    if (!supportedExtensions.contains(ext)) return null;

    final customDir = await ensureCustomStickersDir();
    final safeFolder = _sanitizeFolderName(categoryFolder);
    final targetDir = safeFolder == null
        ? customDir
        : Directory(p.join(customDir.path, safeFolder));
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }

    final fileName = p.basename(src.path);
    var dstPath = p.join(targetDir.path, fileName);
    if (await File(dstPath).exists()) {
      final stem = p.basenameWithoutExtension(fileName);
      final ts = DateTime.now().millisecondsSinceEpoch;
      dstPath = p.join(targetDir.path, '${stem}_$ts$ext');
    }
    await src.copy(dstPath);

    final scanned = await scanCustomStickers();
    for (final entry in scanned) {
      if (p.equals(entry.assetPath, dstPath)) return entry;
    }
    return null;
  }

  /// 安全删除自定义贴纸（仅允许删除 `user-data/comic_stickers/custom/` 内部文件）。
  Future<bool> deleteCustomSticker(ComicStickerEntry entry) async {
    if (entry.isBuiltin) return false;
    final customRoot = p.canonicalize(await getCustomStickersPath());
    final target = p.canonicalize(entry.assetPath);
    if (!p.isWithin(customRoot, target)) return false;
    final file = File(target);
    if (!await file.exists()) return false;
    await file.delete();
    return true;
  }

  /// 在系统资源管理器/Finder 中一键打开自定义贴纸目录。
  Future<void> openCustomStickersFolder() async {
    final dir = await ensureCustomStickersDir();
    await FileExplorerUtils.openDirectory(dir.path);
  }

  /// 读取用户收藏与最近使用记录。
  Future<ComicStickerUserPrefs> loadUserPrefs() async {
    try {
      final file = File(await _getUserPrefsPath());
      if (!await file.exists()) return const ComicStickerUserPrefs();
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) {
        return const ComicStickerUserPrefs();
      }
      return ComicStickerUserPrefs.fromJson(decoded);
    } catch (e) {
      AppLogger.w(
        'Failed to load comic sticker user prefs: $e',
        'ComicStickerRepository',
      );
      return const ComicStickerUserPrefs();
    }
  }

  /// 原子写入用户收藏与最近使用记录（`.tmp` 替换，防半写损坏）。
  Future<void> saveUserPrefs(ComicStickerUserPrefs prefs) async {
    final targetPath = await _getUserPrefsPath();
    final targetFile = File(targetPath);
    await targetFile.parent.create(recursive: true);
    final tmpFile = File('$targetPath.tmp');
    final encoded = const JsonEncoder.withIndent('  ').convert(prefs.toJson());
    await tmpFile.writeAsString(encoded, flush: true);
    if (await targetFile.exists()) {
      await targetFile.delete();
    }
    await tmpFile.rename(targetPath);
  }

  Future<Map<String, dynamic>> _readOptionalPackMeta(String dirPath) async {
    try {
      final metaFile = File(p.join(dirPath, 'pack.json'));
      if (!await metaFile.exists()) return const <String, dynamic>{};
      final decoded = jsonDecode(await metaFile.readAsString());
      return decoded is Map<String, dynamic>
          ? decoded
          : const <String, dynamic>{};
    } catch (_) {
      return const <String, dynamic>{};
    }
  }

  /// 快速读取 PNG IHDR 宽高（仅读前 24 字节，无需整图解码）。
  Future<({int width, int height})> _readPngDimensions(File file) async {
    try {
      final raf = await file.open(mode: FileMode.read);
      try {
        final header = await raf.read(24);
        if (header.length >= 24 &&
            header[0] == 0x89 &&
            header[1] == 0x50 &&
            header[2] == 0x4E &&
            header[3] == 0x47) {
          final data = ByteData.sublistView(header);
          final w = data.getUint32(16, Endian.big);
          final h = data.getUint32(20, Endian.big);
          if (w > 0 && h > 0 && w <= 16384 && h <= 16384) {
            return (width: w, height: h);
          }
        }
      } finally {
        await raf.close();
      }
    } catch (_) {
      // Fallback to default dimensions on malformed headers.
    }
    return (width: 512, height: 512);
  }

  String _cleanDisplayName(String stem) {
    final cleaned = stem.replaceAll(RegExp(r'[_-]+'), ' ').trim();
    return cleaned.isEmpty ? stem : cleaned;
  }

  String? _sanitizeFolderName(String? raw) {
    if (raw == null) return null;
    final trimmed = raw
        .replaceAll(RegExp(r'[<>:"/\\|?*]'), '_')
        .replaceAll('..', '_')
        .trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}
