import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../../core/utils/app_logger.dart';
import '../../../core/utils/app_support_directory.dart';
import '../../../data/models/comic/comic_models.dart';
import '../../../data/services/comic/comic_project_repository.dart';

/// 漫画画布与贴纸缩略图专用的 LRU `ui.Image` 解码缓存。
///
/// - 统一缓存分镜生成图（`panel.imagePath`）与贴纸图（`element.stickerAssetPath`）；
/// - 内置并发去重（同一路径不会重复解码）；
/// - 超过容量自动淘汰最久未用项并安全释放原生纹理内存；
/// - 页面销毁时调用 [dispose] 全量释放。
class ComicDecodedImageCache {
  ComicDecodedImageCache({
    required this.projectRepository,
    required this.onUpdated,
    this.maxEntries = 256,
  });

  final ComicProjectRepository projectRepository;
  final VoidCallback onUpdated;
  final int maxEntries;

  final LinkedHashMap<String, ui.Image> _entries =
      LinkedHashMap<String, ui.Image>();
  final Set<String> _inFlight = <String>{};
  final Set<String> _failedKeys = <String>{};
  String? _userStickersRoot;
  bool _disposed = false;

  /// 当前只读快照（直接传给 `ComicCanvasUiState.decodedImages` 与 `ComicRightDrawerState.decodedImages`）。
  Map<String, ui.Image> get snapshot => Map<String, ui.Image>.unmodifiable(_entries);

  /// 清理失败记录（如用户覆盖或刷新自定义贴纸目录后重新尝试解码）。
  void clearFailures() => _failedKeys.clear();

  /// 确保多页总览模式下全部页面（或当前批次页）的分镜图与贴纸图均已发起预解码。
  void prefetchForPages(
    String projectId,
    Iterable<ComicPage> pages, {
    int maxPages = 40,
  }) {
    if (_disposed) return;
    var count = 0;
    for (final page in pages) {
      if (count >= maxPages) break;
      prefetchForPage(projectId, page);
      count++;
    }
  }

  /// 确保当前页所需全部分镜图与贴纸图均已发起解码。
  void prefetchForPage(String projectId, ComicPage page) {
    if (_disposed) return;
    for (final panel in page.panels) {
      final path = panel.imagePath;
      if (path != null && path.isNotEmpty) {
        ensurePanelImage(projectId, path);
      }
      // 预取第一张历史候选图以外按需加载，避免大工程首帧内存暴涨
    }
    for (final element in page.elements) {
      final path = element.stickerAssetPath;
      if (path != null && path.isNotEmpty) {
        ensureStickerImage(
          projectId: projectId,
          assetPath: path,
          isBuiltin: element.stickerIsBuiltin,
        );
      }
    }
  }

  /// 确保指定分镜图片已解码。
  void ensurePanelImage(String projectId, String relativePath) {
    if (_disposed || relativePath.isEmpty) return;
    if (_touch(relativePath)) return;
    final inflightKey = 'panel:$projectId:$relativePath';
    if (_inFlight.contains(inflightKey) || _failedKeys.contains(inflightKey)) {
      return;
    }
    _inFlight.add(inflightKey);
    unawaited(() async {
      try {
        final bytes = await projectRepository.readAssetBytes(
          projectId,
          relativePath,
        );
        if (bytes == null || bytes.isEmpty) {
          _failedKeys.add(inflightKey);
          return;
        }
        await _decodeAndStore(relativePath, bytes);
      } catch (e) {
        _failedKeys.add(inflightKey);
        AppLogger.w('解码分镜图失败 ($relativePath): $e', 'ComicImageCache');
      } finally {
        _inFlight.remove(inflightKey);
      }
    }());
  }

  /// 确保指定贴纸资源（内置 PNG 或本地自定义 PNG/WebP）已解码。
  void ensureStickerImage({
    required String projectId,
    required String assetPath,
    required bool isBuiltin,
  }) {
    if (_disposed || assetPath.isEmpty) return;
    if (assetPath.toLowerCase().endsWith('.svg')) return;
    if (_touch(assetPath)) return;
    final inflightKey = 'sticker:${isBuiltin ? 'b' : 'u'}:$projectId:$assetPath';
    if (_inFlight.contains(inflightKey) || _failedKeys.contains(inflightKey)) {
      return;
    }
    _inFlight.add(inflightKey);
    unawaited(() async {
      try {
        Uint8List? bytes;
        if (isBuiltin) {
          final data = await rootBundle.load(assetPath);
          bytes = data.buffer.asUint8List();
        } else {
          bytes = await projectRepository.readAssetBytes(projectId, assetPath);
          if (bytes == null) {
            final directFile = p.isAbsolute(assetPath)
                ? File(assetPath)
                : File(
                    p.join(
                      _userStickersRoot ??= await getUserAssetPath(
                        'comic_stickers',
                      ),
                      assetPath,
                    ),
                  );
            if (await directFile.exists()) {
              bytes = await directFile.readAsBytes();
            }
          }
        }
        if (bytes == null || bytes.isEmpty) {
          _failedKeys.add(inflightKey);
          return;
        }
        await _decodeAndStore(assetPath, bytes);
      } catch (e) {
        _failedKeys.add(inflightKey);
        AppLogger.w('解码贴纸图失败 ($assetPath): $e', 'ComicImageCache');
      } finally {
        _inFlight.remove(inflightKey);
      }
    }());
  }

  bool _touch(String key) {
    final existing = _entries.remove(key);
    if (existing == null) return false;
    _entries[key] = existing;
    return true;
  }

  Future<void> _decodeAndStore(String key, Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    codec.dispose();
    if (_disposed) {
      frame.image.dispose();
      return;
    }
    final old = _entries.remove(key);
    old?.dispose();
    _entries[key] = frame.image;
    while (_entries.length > maxEntries) {
      final oldestKey = _entries.keys.first;
      final evicted = _entries.remove(oldestKey);
      evicted?.dispose();
    }
    onUpdated();
  }

  /// 移除并释放单个缓存条目（如强制刷新）。
  void evict(String key) {
    final removed = _entries.remove(key);
    removed?.dispose();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final image in _entries.values) {
      image.dispose();
    }
    _entries.clear();
    _inFlight.clear();
    _failedKeys.clear();
  }
}
