import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../../core/utils/app_logger.dart';
import '../../../core/utils/app_support_directory.dart';
import '../../../core/utils/nai_resolution_adapter.dart';
import '../../../data/models/comic/comic_models.dart';
import '../../../data/services/comic/comic_project_repository.dart';

/// 漫画画布与贴纸缩略图专用的 LRU `ui.Image` 解码缓存。
///
/// 性能优化特性：
/// - **稳定不可变快照引用**：`snapshot` 仅在缓存条目实际增删/淘汰时重建，重复读取返回
///   同一 `Map` 实例，彻底消除 `ComicPagePainter.shouldRepaint` 假阳性全页重绘；
/// - **单调递增 [revision] 与 [revisionNotifier]**：支持画布与右抽屉局部订阅图片解码完成，
///   无需触发整页及左侧生图编辑列重建；
/// - **微任务合批通知**：多张分镜/贴纸并发解码完成时自动合批为单次通知，防止 `setState` 风暴；
/// - **可选最大边解码上限**：总览模式或超大原图支持按比例降采样解码，显著降低显存峰值；
/// - 内置并发去重与 LRU 淘汰安全释放，页面销毁时调用 [dispose] 全量释放。
class ComicDecodedImageCache {
  ComicDecodedImageCache({
    required this.projectRepository,
    required this.onUpdated,
    this.maxEntries = 256,
    this.maxDecodeDimension = 2048,
  });

  final ComicProjectRepository projectRepository;
  final VoidCallback onUpdated;
  final int maxEntries;

  /// 单张图允许解码到 GPU 纹理的最大边长（像素）；超过时按原比例降采样解码，绝不放大。
  final int maxDecodeDimension;

  final LinkedHashMap<String, ui.Image> _entries =
      LinkedHashMap<String, ui.Image>();
  final Set<String> _inFlight = <String>{};
  final Set<String> _failedKeys = <String>{};
  final ValueNotifier<int> _revisionNotifier = ValueNotifier<int>(0);

  Map<String, ui.Image> _snapshot = const <String, ui.Image>{};
  bool _snapshotDirty = false;
  int _revision = 0;
  bool _notifyScheduled = false;
  String? _userStickersRoot;
  bool _disposed = false;

  /// 当前只读快照：惰性物化，仅在条目变更后的首次读取重建不可变 Map 实例（消除批量入库 O(N²) 复制）。
  Map<String, ui.Image> get snapshot {
    if (_snapshotDirty) {
      _snapshot = Map<String, ui.Image>.unmodifiable(_entries);
      _snapshotDirty = false;
    }
    return _snapshot;
  }

  /// 缓存内容单调递增版本号（每次新增、替换、淘汰或清空后 +1），供 Painter O(1) 比对。
  int get revision => _revision;

  /// 供 `ValueListenableBuilder` 局部监听解码刷新（避免重建无关栏位）。
  ValueListenable<int> get revisionListenable => _revisionNotifier;

  /// 当前缓存条目数。
  int get length => _entries.length;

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

  /// 直接写入已解码图像（测试或外部预解码复用）。
  @visibleForTesting
  void putDecodedForTesting(String key, ui.Image image) {
    if (_disposed) return;
    _storeImage(key, image);
  }

  bool _touch(String key) {
    final existing = _entries.remove(key);
    if (existing == null) return false;
    _entries[key] = existing;
    return true;
  }

  Future<void> _decodeAndStore(String key, Uint8List bytes) async {
    int? targetWidth;
    int? targetHeight;
    if (maxDecodeDimension > 0) {
      final dims = NaiResolutionAdapter.readImageSize(bytes);
      if (dims != null) {
        final maxSide = math.max(dims.$1, dims.$2);
        if (maxSide > maxDecodeDimension) {
          if (dims.$1 >= dims.$2) {
            targetWidth = maxDecodeDimension;
          } else {
            targetHeight = maxDecodeDimension;
          }
        }
      }
    }
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: targetWidth,
      targetHeight: targetHeight,
    );
    final frame = await codec.getNextFrame();
    codec.dispose();
    if (_disposed) {
      frame.image.dispose();
      return;
    }
    _storeImage(key, frame.image);
  }

  void _storeImage(String key, ui.Image image) {
    final old = _entries.remove(key);
    if (old != null && !identical(old, image)) {
      old.dispose();
    }
    _entries[key] = image;
    while (_entries.length > maxEntries) {
      final oldestKey = _entries.keys.first;
      final evicted = _entries.remove(oldestKey);
      evicted?.dispose();
    }
    _commitSnapshotAndScheduleNotify();
  }

  void _commitSnapshotAndScheduleNotify() {
    _snapshotDirty = true;
    _revision++;
    if (_notifyScheduled) return;
    _notifyScheduled = true;
    scheduleMicrotask(() {
      _notifyScheduled = false;
      if (_disposed) return;
      _revisionNotifier.value = _revision;
      onUpdated();
    });
  }

  /// 移除并释放单个缓存条目（如强制刷新）。
  void evict(String key) {
    final removed = _entries.remove(key);
    if (removed == null) return;
    removed.dispose();
    _commitSnapshotAndScheduleNotify();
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
    _snapshot = const <String, ui.Image>{};
    _snapshotDirty = false;
    _revisionNotifier.dispose();
  }
}
