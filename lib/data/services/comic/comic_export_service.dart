import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../core/comic/comic_page_render_engine.dart';
import '../../../core/utils/app_logger.dart';
import '../../../core/utils/app_support_directory.dart';
import '../../models/comic/comic_models.dart';
import 'comic_project_repository.dart';

/// 漫画页面导出与可编辑工程包 `.wofcomic.zip` 导入导出服务。
///
/// 离线栅格化直接复用 [ComicPageRenderEngine.paintPage]，与画布所见 1:1 像素一致。
class ComicExportService {
  ComicExportService({
    required ComicProjectRepository projectRepository,
    Future<String> Function()? userStickerRootResolver,
  }) : _projectRepo = projectRepository,
       _userStickerRootResolver =
           userStickerRootResolver ??
           (() => getUserAssetPath('comic_stickers'));

  static const _uuid = Uuid();
  static const String projectArchiveManifest = 'project.json';
  static const String templatesArchiveEntry = 'custom-templates.json';

  final ComicProjectRepository _projectRepo;
  final Future<String> Function() _userStickerRootResolver;

  Future<ui.Image?> _decodeBytes(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      codec.dispose();
      return frame.image;
    } catch (e) {
      AppLogger.w('解码漫画导出图片失败: $e', 'ComicExportService');
      return null;
    }
  }

  Future<
    ({
      Map<String, ui.Image> panels,
      Map<String, ui.Image> elements,
      List<ui.Image> ownedImages,
    })
  >
  _loadPageImages(
    String projectId,
    ComicPage page, {
    Map<String, ui.Image>? sharedStickerCache,
    Set<String>? cacheableStickerKeys,
    String? resolvedUserStickerRoot,
  }) async {
    final panelMap = <String, ui.Image>{};
    final elementMap = <String, ui.Image>{};
    final owned = <ui.Image>[];

    for (final panel in page.panels) {
      final path = panel.imagePath;
      if (path == null || path.isEmpty || panelMap.containsKey(path)) continue;
      final bytes = await _projectRepo.readAssetBytes(projectId, path);
      if (bytes == null) continue;
      final img = await _decodeBytes(bytes);
      if (img != null) {
        panelMap[path] = img;
        owned.add(img);
      }
    }

    String? userStickerRoot = resolvedUserStickerRoot;
    for (final el in page.elements) {
      final path = el.stickerAssetPath;
      if (path == null || path.isEmpty || elementMap.containsKey(path)) {
        continue;
      }
      final cacheKey = '${el.stickerIsBuiltin ? 'b' : 'u'}:$path';
      final cached = sharedStickerCache?[cacheKey];
      if (cached != null) {
        elementMap[path] = cached;
        continue;
      }
      Uint8List? bytes;
      if (el.stickerIsBuiltin) {
        try {
          final data = await rootBundle.load(path);
          bytes = data.buffer.asUint8List();
        } catch (e) {
          AppLogger.w('读取内置贴纸资源失败 ($path): $e', 'ComicExportService');
        }
      } else {
        bytes = await _projectRepo.readAssetBytes(projectId, path);
        if (bytes == null) {
          userStickerRoot ??= await _userStickerRootResolver();
          final file = p.isAbsolute(path)
              ? File(path)
              : File(p.join(userStickerRoot, path));
          if (await file.exists()) {
            bytes = await file.readAsBytes();
          }
        }
      }
      if (bytes != null) {
        final img = await _decodeBytes(bytes);
        if (img != null) {
          elementMap[path] = img;
          final shouldCache =
              sharedStickerCache != null &&
              (cacheableStickerKeys == null ||
                  cacheableStickerKeys.contains(cacheKey));
          if (shouldCache) {
            sharedStickerCache[cacheKey] = img;
          } else {
            owned.add(img);
          }
        }
      }
    }

    return (panels: panelMap, elements: elementMap, ownedImages: owned);
  }

  /// 将单张漫画页栅格化为 PNG 字节（支持自定义缩放倍率 [scale]，默认 1.0 原分辨率）。
  Future<Uint8List> exportPagePng(
    String projectId,
    ComicPage page, {
    double scale = 1.0,
    Map<String, ui.Image>? sharedStickerCache,
    Set<String>? cacheableStickerKeys,
    String? resolvedUserStickerRoot,
  }) async {
    final loaded = await _loadPageImages(
      projectId,
      page,
      sharedStickerCache: sharedStickerCache,
      cacheableStickerKeys: cacheableStickerKeys,
      resolvedUserStickerRoot: resolvedUserStickerRoot,
    );
    try {
      final outW = (page.width * scale).round().clamp(1, 16384);
      final outH = (page.height * scale).round().clamp(1, 16384);
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(
        recorder,
        ui.Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
      );
      if (scale != 1.0) {
        canvas.scale(scale, scale);
      }
      ComicPageRenderEngine.paintPage(
        canvas,
        page,
        panelImages: loaded.panels,
        elementImages: loaded.elements,
      );
      final picture = recorder.endRecording();
      final image = await picture.toImage(outW, outH);
      picture.dispose();
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (byteData == null) {
        throw StateError('Failed to encode comic page to PNG');
      }
      return byteData.buffer.asUint8List();
    } finally {
      for (final img in loaded.ownedImages) {
        img.dispose();
      }
    }
  }

  /// 离屏按页面像素坐标采样多个渲染后像素点（与画布 1:1 一致，单次录制 Picture，1x1 切片零整页内存开销）。
  Future<List<({int x, int y, int argb, int r, int g, int b, int a})>>
  samplePagePixels(
    String projectId,
    ComicPage page,
    List<ui.Offset> points,
  ) async {
    if (points.isEmpty) return const [];
    final loaded = await _loadPageImages(projectId, page);
    ui.Picture? fullPicture;
    try {
      final fullW = page.width.clamp(1, 16384);
      final fullH = page.height.clamp(1, 16384);
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(
        recorder,
        ui.Rect.fromLTWH(0, 0, fullW.toDouble(), fullH.toDouble()),
      );
      ComicPageRenderEngine.paintPage(
        canvas,
        page,
        panelImages: loaded.panels,
        elementImages: loaded.elements,
      );
      fullPicture = recorder.endRecording();

      final results = <({int x, int y, int argb, int r, int g, int b, int a})>[];
      for (final pt in points) {
        final px = pt.dx.floor().clamp(0, fullW - 1);
        final py = pt.dy.floor().clamp(0, fullH - 1);
        final sliceRecorder = ui.PictureRecorder();
        final sliceCanvas = ui.Canvas(
          sliceRecorder,
          const ui.Rect.fromLTWH(0, 0, 1, 1),
        );
        sliceCanvas.translate(-px.toDouble(), -py.toDouble());
        sliceCanvas.drawPicture(fullPicture);
        ui.Picture? slicePic;
        ui.Image? img;
        try {
          slicePic = sliceRecorder.endRecording();
          img = await slicePic.toImage(1, 1);
          final data = await img.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          if (data == null || data.lengthInBytes < 4) {
            throw StateError('Failed to sample comic pixel at ($px, $py)');
          }
          final r = data.getUint8(0);
          final g = data.getUint8(1);
          final b = data.getUint8(2);
          final a = data.getUint8(3);
          final argb = (a << 24) | (r << 16) | (g << 8) | b;
          results.add((x: px, y: py, argb: argb, r: r, g: g, b: b, a: a));
        } finally {
          img?.dispose();
          slicePic?.dispose();
        }
      }
      return results;
    } finally {
      fullPicture?.dispose();
      for (final img in loaded.ownedImages) {
        img.dispose();
      }
    }
  }

  /// 导出单页（若为双页且开启 `splitSpreadOnExport`，自动按 RTL/LTR 拆分为 2 张 PNG）。
  ///
  /// 跨页拆分仅录制 1 次整页 `ui.Picture` 并按左右半区裁剪光栅化，省去 50% 重复绘制。
  Future<List<Uint8List>> exportPageSplitPngs(
    String projectId,
    ComicPage page, {
    double scale = 1.0,
    Map<String, ui.Image>? sharedStickerCache,
    Set<String>? cacheableStickerKeys,
    String? resolvedUserStickerRoot,
  }) async {
    final shouldSplit =
        page.splitSpreadOnExport &&
        page.layout == ComicLayoutType.spreadPortrait &&
        page.width >= 2;
    if (!shouldSplit) {
      return [
        await exportPagePng(
          projectId,
          page,
          scale: scale,
          sharedStickerCache: sharedStickerCache,
          cacheableStickerKeys: cacheableStickerKeys,
          resolvedUserStickerRoot: resolvedUserStickerRoot,
        ),
      ];
    }

    final loaded = await _loadPageImages(
      projectId,
      page,
      sharedStickerCache: sharedStickerCache,
      cacheableStickerKeys: cacheableStickerKeys,
      resolvedUserStickerRoot: resolvedUserStickerRoot,
    );
    ui.Picture? fullPicture;
    try {
      final fullW = (page.width * scale).round().clamp(2, 16384);
      final fullH = (page.height * scale).round().clamp(1, 16384);
      final splitX = fullW ~/ 2;
      final sides = page.readingDirection == ComicReadingDirection.rtl
          ? const ['right', 'left']
          : const ['left', 'right'];

      // 整页仅绘制一次至共享 Picture，左右拆分直接复用。
      final fullRecorder = ui.PictureRecorder();
      final fullCanvas = ui.Canvas(
        fullRecorder,
        ui.Rect.fromLTWH(0, 0, fullW.toDouble(), fullH.toDouble()),
      );
      if (scale != 1.0) {
        fullCanvas.scale(scale, scale);
      }
      ComicPageRenderEngine.paintPage(
        fullCanvas,
        page,
        panelImages: loaded.panels,
        elementImages: loaded.elements,
      );
      fullPicture = fullRecorder.endRecording();

      final results = <Uint8List>[];
      for (final side in sides) {
        final offsetX = side == 'right' ? splitX : 0;
        final w = side == 'right' ? fullW - splitX : splitX;
        final sliceRecorder = ui.PictureRecorder();
        final sliceCanvas = ui.Canvas(
          sliceRecorder,
          ui.Rect.fromLTWH(0, 0, w.toDouble(), fullH.toDouble()),
        );
        sliceCanvas.translate(-offsetX.toDouble(), 0);
        sliceCanvas.drawPicture(fullPicture);
        ui.Picture? slicePicture;
        ui.Image? image;
        try {
          slicePicture = sliceRecorder.endRecording();
          image = await slicePicture.toImage(w, fullH);
          final byteData = await image.toByteData(
            format: ui.ImageByteFormat.png,
          );
          if (byteData != null) {
            results.add(byteData.buffer.asUint8List());
          }
        } finally {
          image?.dispose();
          slicePicture?.dispose();
        }
      }
      return results;
    } finally {
      fullPicture?.dispose();
      for (final img in loaded.ownedImages) {
        img.dispose();
      }
    }
  }

  /// 按页序导出整本漫画为图片 ZIP（`001.png`, `002.png`...），跨页自动按 RTL/LTR 拆页。
  ///
  /// 整本导出期间共享贴纸解码缓存并在页间让出事件循环，避免长本导出卡顿 UI。
  Future<Uint8List> exportProjectImagesZip(
    ComicProject project, {
    double scale = 1.0,
    void Function(int completedPages, int totalPages)? onProgress,
  }) async {
    final archive = Archive();
    final orderedPages = [...project.pages]
      ..sort((a, b) => a.order.compareTo(b.order));
    final sharedStickers = <String, ui.Image>{};
    // 仅跨 >=2 页复用的贴纸才常驻共享缓存，单页独占贴纸随该页即时释放以压低峰值显存。
    final stickerPageFreq = <String, int>{};
    for (final page in orderedPages) {
      final seenOnPage = <String>{};
      for (final el in page.elements) {
        final path = el.stickerAssetPath;
        if (path == null || path.isEmpty) continue;
        final key = '${el.stickerIsBuiltin ? 'b' : 'u'}:$path';
        if (seenOnPage.add(key)) {
          stickerPageFreq[key] = (stickerPageFreq[key] ?? 0) + 1;
        }
      }
    }
    final cacheableStickerKeys = <String>{
      for (final entry in stickerPageFreq.entries)
        if (entry.value >= 2) entry.key,
    };
    final userStickerRoot = await _userStickerRootResolver();
    var fileNumber = 1;

    try {
      for (var i = 0; i < orderedPages.length; i++) {
        final page = orderedPages[i];
        final pngs = await exportPageSplitPngs(
          project.id,
          page,
          scale: scale,
          sharedStickerCache: sharedStickers,
          cacheableStickerKeys: cacheableStickerKeys,
          resolvedUserStickerRoot: userStickerRoot,
        );
        for (final png in pngs) {
          final name = '${fileNumber.toString().padLeft(3, '0')}.png';
          fileNumber++;
          archive.addFile(ArchiveFile.noCompress(name, png.length, png));
        }
        onProgress?.call(i + 1, orderedPages.length);
        if (i + 1 < orderedPages.length) {
          await Future<void>.delayed(Duration.zero);
        }
      }
    } finally {
      for (final img in sharedStickers.values) {
        img.dispose();
      }
      sharedStickers.clear();
    }

    final encoded = ZipEncoder().encode(archive);
    if (encoded == null) {
      throw StateError('Failed to encode comic images ZIP');
    }
    return Uint8List.fromList(encoded);
  }

  /// 导出可编辑工程归档 `.wofcomic.zip`（包含 `project.json`、全部工程素材与可选自定义模板）。
  Future<Uint8List> exportEditableProjectZip(
    ComicProject project, {
    List<ComicTemplate> customTemplates = const [],
  }) async {
    final archive = Archive();
    final projectJsonBytes = utf8.encode(
      const JsonEncoder.withIndent('  ').convert(project.toJson()),
    );
    archive.addFile(
      ArchiveFile(
        projectArchiveManifest,
        projectJsonBytes.length,
        projectJsonBytes,
      ),
    );

    if (customTemplates.isNotEmpty) {
      final tplBytes = utf8.encode(
        const JsonEncoder.withIndent('  ').convert(
          customTemplates.map((t) => t.toJson()).toList(),
        ),
      );
      archive.addFile(
        ArchiveFile(templatesArchiveEntry, tplBytes.length, tplBytes),
      );
    }

    // 打包工程目录下 assets/ 与 thumbnails/ 里的全部文件
    final dir = await _projectRepo.projectDir(project.id);
    for (final sub in ['assets', 'thumbnails']) {
      final subDir = Directory(p.join(dir.path, sub));
      if (!await subDir.exists()) continue;
      await for (final entity in subDir.list(recursive: true, followLinks: false)) {
        if (entity is! File) continue;
        final rel = p
            .relative(entity.path, from: dir.path)
            .replaceAll('\\', '/');
        final bytes = await entity.readAsBytes();
        archive.addFile(ArchiveFile(rel, bytes.length, bytes));
      }
    }

    final encoded = ZipEncoder().encode(archive);
    if (encoded == null) {
      throw StateError('Failed to encode editable comic project archive');
    }
    return Uint8List.fromList(encoded);
  }

  /// 导入 `.wofcomic.zip` 可编辑工程归档作为新副本（分配新工程 UUID，绝不覆盖现有工程）。
  Future<({ComicProject project, List<ComicTemplate> customTemplates})>
  importEditableProjectZip(Uint8List zipBytes) async {
    final archive = ZipDecoder().decodeBytes(zipBytes);
    final manifestEntry = archive.findFile(projectArchiveManifest);
    if (manifestEntry == null) {
      throw const FormatException(
        'Not a valid .wofcomic.zip archive: missing project.json',
      );
    }
    final decoded = jsonDecode(utf8.decode(manifestEntry.content as List<int>));
    if (decoded is! Map) {
      throw const FormatException('Corrupted comic project.json');
    }
    final map = Map<String, dynamic>.from(decoded);
    if (map['format'] != null && map['format'] != ComicProject.formatId) {
      throw const FormatException('Unsupported comic project archive format');
    }

    final parsed = ComicProject.fromJson(map);
    final newProjectId = _uuid.v4();
    final now = DateTime.now();
    final imported = parsed.copyWith(
      id: newProjectId,
      createdAt: now,
      updatedAt: now,
    );

    // 先落盘工程结构，再还原全部安全相对路径资产
    await _projectRepo.saveProject(imported);
    for (final file in archive.files) {
      if (!file.isFile) continue;
      final rel = file.name.replaceAll('\\', '/');
      if (rel == projectArchiveManifest || rel == templatesArchiveEntry) {
        continue;
      }
      if (!rel.startsWith('assets/') && !rel.startsWith('thumbnails/')) {
        continue;
      }
      final target = await _projectRepo.resolveAssetFile(newProjectId, rel);
      if (!await target.parent.exists()) {
        await target.parent.create(recursive: true);
      }
      await target.writeAsBytes(
        Uint8List.fromList(file.content as List<int>),
        flush: true,
      );
    }

    final templates = <ComicTemplate>[];
    final tplEntry = archive.findFile(templatesArchiveEntry);
    if (tplEntry != null) {
      try {
        final rawTpls = jsonDecode(utf8.decode(tplEntry.content as List<int>));
        if (rawTpls is List) {
          for (final item in rawTpls.whereType<Map>()) {
            final tpl = ComicTemplate.fromJson(Map<String, dynamic>.from(item))
                .copyWith(
                  id: _uuid.v4(),
                  custom: true,
                  category: ComicTemplateCategory.custom,
                );
            if (tpl.panels.isNotEmpty) templates.add(tpl);
          }
        }
      } catch (e) {
        AppLogger.w('读取工程包内附带自定义模板失败: $e', 'ComicExportService');
      }
    }

    return (project: imported, customTemplates: templates);
  }
}
