import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../core/comic/comic_geometry.dart';
import '../../../core/comic/comic_page_render_engine.dart';
import '../../../core/comic/comic_templates.dart';
import '../../../data/models/comic/comic_models.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_text.dart';
import 'comic_ui_contract.dart';

final class _TileShaderKey {
  const _TileShaderKey(this.imageId, this.width, this.height, this.scaleQ);
  final int imageId;
  final int width;
  final int height;
  final int scaleQ;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _TileShaderKey &&
          imageId == other.imageId &&
          width == other.width &&
          height == other.height &&
          scaleQ == other.scaleQ;

  @override
  int get hashCode => Object.hash(imageId, width, height, scaleQ);
}

final class _BubbleGeomKey {
  const _BubbleGeomKey(this.spec, this.widthQ, this.heightQ);
  final SpeechBubbleSpec spec;
  final int widthQ;
  final int heightQ;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _BubbleGeomKey &&
          spec == other.spec &&
          widthQ == other.widthQ &&
          heightQ == other.heightQ;

  @override
  int get hashCode => Object.hash(spec, widthQ, heightQ);
}

final class _CachedBubbleGeom {
  const _CachedBubbleGeom({
    required this.paths,
    this.speedLinesPath,
    this.dashedPaths,
  });

  final List<Path> paths;
  final Path? speedLinesPath;
  final List<Path>? dashedPaths;
}

final class _PanelBadgeKey {
  const _PanelBadgeKey(this.index, this.fontSizeQ, this.colorValue);
  final int index;
  final int fontSizeQ;
  final int colorValue;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _PanelBadgeKey &&
          index == other.index &&
          fontSizeQ == other.fontSizeQ &&
          colorValue == other.colorValue;

  @override
  int get hashCode => Object.hash(index, fontSizeQ, colorValue);
}

bool _sameDecodedImageMap(Map<String, ui.Image> a, Map<String, ui.Image> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (final entry in a.entries) {
    if (!identical(b[entry.key], entry.value)) return false;
  }
  return true;
}

bool _sameStringSet(Set<String> a, Set<String> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (final s in a) {
    if (!b.contains(s)) return false;
  }
  return true;
}

bool _sameList<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// 漫画页 Layer 0 渲染引擎（白纸 + 投影 + 统一 z-order 渲染分镜、气泡、横竖排文字、贴纸与笔迹）。
///
/// 同时暴露静态 [paintPage]，供画布与离线 PNG/ZIP 导出共用，保证所见即所得。
class ComicPagePainter extends CustomPainter {
  const ComicPagePainter({
    required this.page,
    required this.decodedImages,
    this.decodedImagesRevision,
    this.textCacheVersion = 0,
    this.drawPaperShadow = true,
    this.isDarkTheme = false,
    this.imageFilterQuality = FilterQuality.medium,
    this.excludedPanelIds = const {},
    this.excludedElementIds = const {},
    this.onPaintCallback,
  });

  final ComicPage page;
  final Map<String, ui.Image> decodedImages;
  final int? decodedImagesRevision;
  final int textCacheVersion;
  final bool drawPaperShadow;
  final bool isDarkTheme;
  final FilterQuality imageFilterQuality;
  final Set<String> excludedPanelIds;
  final Set<String> excludedElementIds;
  @visibleForTesting
  final VoidCallback? onPaintCallback;

  static const int _maxTileShaders = 64;
  static const int _maxBubbleGeoms = 128;
  static const int _maxBadgePainters = 128;

  static final LinkedHashMap<_TileShaderKey, ui.ImageShader> _tileShaderCache =
      LinkedHashMap<_TileShaderKey, ui.ImageShader>();
  static final LinkedHashMap<_BubbleGeomKey, _CachedBubbleGeom>
  _bubbleGeomCache = LinkedHashMap<_BubbleGeomKey, _CachedBubbleGeom>();
  static final LinkedHashMap<_PanelBadgeKey, TextPainter> _badgePainterCache =
      LinkedHashMap<_PanelBadgeKey, TextPainter>();

  /// 清理 Painter 侧有界渲染缓存并释放原生 Shader / TextPainter 句柄。
  static void clearRenderCaches() {
    for (final shader in _tileShaderCache.values) {
      shader.dispose();
    }
    _tileShaderCache.clear();
    _bubbleGeomCache.clear();
    for (final tp in _badgePainterCache.values) {
      tp.dispose();
    }
    _badgePainterCache.clear();
  }

  static ui.ImageShader _resolveTileShader(ui.Image image, double scale) {
    final clamped = scale.clamp(0.1, 8.0);
    final key = _TileShaderKey(
      identityHashCode(image),
      image.width,
      image.height,
      (clamped * 100).round(),
    );
    final hit = _tileShaderCache.remove(key);
    if (hit != null) {
      _tileShaderCache[key] = hit;
      return hit;
    }
    final shaderMatrix = Float64List.fromList([
      clamped, 0, 0, 0,
      0, clamped, 0, 0,
      0, 0, 1, 0,
      0, 0, 0, 1,
    ]);
    final shader = ui.ImageShader(
      image,
      TileMode.repeated,
      TileMode.repeated,
      shaderMatrix,
    );
    _tileShaderCache[key] = shader;
    while (_tileShaderCache.length > _maxTileShaders) {
      _tileShaderCache.remove(_tileShaderCache.keys.first)?.dispose();
    }
    return shader;
  }

  static _CachedBubbleGeom _resolveBubbleGeom(
    SpeechBubbleSpec spec,
    Size size,
  ) {
    final key = _BubbleGeomKey(
      spec,
      (size.width * 2).round(),
      (size.height * 2).round(),
    );
    final hit = _bubbleGeomCache.remove(key);
    if (hit != null) {
      _bubbleGeomCache[key] = hit;
      return hit;
    }
    final paths = buildSpeechBubblePaths(spec, size);
    final speedPath = (spec.effectiveSpeedLines && paths.isNotEmpty)
        ? buildBubbleSpeedLinesPath(spec.preset, size, spec.strokeWidth)
        : null;
    List<Path>? dashedPaths;
    if (spec.strokeWidth > 0 && spec.preset.isDashed) {
      final dashLen = math.max(5.0, spec.strokeWidth * 2.4);
      final gapLen = math.max(4.0, spec.strokeWidth * 2.0);
      dashedPaths = [
        for (final p in paths) _buildDashedPath(p, dashLen, gapLen),
      ];
    }
    final entry = _CachedBubbleGeom(
      paths: paths,
      speedLinesPath: speedPath,
      dashedPaths: dashedPaths,
    );
    _bubbleGeomCache[key] = entry;
    while (_bubbleGeomCache.length > _maxBubbleGeoms) {
      _bubbleGeomCache.remove(_bubbleGeomCache.keys.first);
    }
    return entry;
  }

  static Path _buildDashedPath(
    Path path,
    double dashLength,
    double gapLength,
  ) {
    final out = Path();
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = math.min(distance + dashLength, metric.length);
        out.addPath(metric.extractPath(distance, end), Offset.zero);
        distance += dashLength + gapLength;
      }
    }
    return out;
  }

  static TextPainter _resolveBadgePainter(
    int index,
    double fontSize,
    Color color,
  ) {
    final key = _PanelBadgeKey(
      index,
      (fontSize * 10).round(),
      color.toARGB32(),
    );
    final hit = _badgePainterCache.remove(key);
    if (hit != null) {
      _badgePainterCache[key] = hit;
      return hit;
    }
    final tp = TextPainter(
      text: TextSpan(
        text: '#$index',
        style: UiText.mono(
          fontSize,
          weight: FontWeight.w700,
          color: color,
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    _badgePainterCache[key] = tp;
    while (_badgePainterCache.length > _maxBadgePainters) {
      _badgePainterCache.remove(_badgePainterCache.keys.first)?.dispose();
    }
    return tp;
  }

  /// 将单个 [ComicPage] 绘制到 [canvas] 的 `(0, 0, size.width, size.height)` 区域内。
  ///
  /// 渲染坐标基于页面逻辑像素 `(page.width, page.height)`，并自动按 [size] 等比缩放，
  /// 既可用于 1:1 离线导出，也可用于任意尺寸的画布与缩略图预览。
  static void paintPage(
    Canvas canvas,
    Size size,
    ComicPage page, {
    required Map<String, ui.Image> decodedImages,
    bool drawPaperShadow = true,
    bool isDarkTheme = false,
    FilterQuality imageFilterQuality = FilterQuality.medium,
    Set<String> excludedPanelIds = const {},
    Set<String> excludedElementIds = const {},
    Rect? clipRect,
  }) {
    if (size.width <= 0 || size.height <= 0) return;
    final pageW = math.max(1.0, page.width.toDouble());
    final pageH = math.max(1.0, page.height.toDouble());
    final sx = size.width / pageW;
    final sy = size.height / pageH;

    canvas.save();
    canvas.scale(sx, sy);

    final pageRect = Rect.fromLTWH(0, 0, pageW, pageH);
    final paperColor = Color(page.backgroundColorValue);

    // 1. 双层柔和纸张投影（对齐 gen_canvas.dart 舞台投影参数）
    if (drawPaperShadow) {
      final farShadow = Paint()
        ..color = Colors.black.withValues(alpha: isDarkTheme ? 0.42 : 0.16)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16);
      final nearShadow = Paint()
        ..color = Colors.black.withValues(alpha: isDarkTheme ? 0.24 : 0.09)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
      canvas.drawRect(pageRect.shift(const Offset(0, 6)), farShadow);
      canvas.drawRect(pageRect.shift(const Offset(0, 2)), nearShadow);
    }

    // 2. 纸张底色并裁切到纸张区域
    canvas.clipRect(clipRect ?? pageRect);
    canvas.drawRect(pageRect, Paint()..color = paperColor);

    // 3. 统一 z-order 渲染所有可见图层项（自动跳过正处于独立拖拽草稿层的对象）
    final items = comicRenderItems(page);
    for (final item in items) {
      final layerOpacity = item.layer.opacity.clamp(0.0, 1.0);
      if (layerOpacity <= 0) continue;

      switch (item) {
        case ComicPanelRenderItem(:final panel):
          if (excludedPanelIds.contains(panel.id)) continue;
        case ComicElementRenderItem(:final element):
          if (excludedElementIds.contains(element.id)) continue;
        case ComicStrokeRenderItem():
          break;
      }

      final needsLayerSave = layerOpacity < 0.999;
      if (needsLayerSave) {
        canvas.saveLayer(
          pageRect,
          Paint()
            ..color = Color.fromARGB((layerOpacity * 255).round(), 255, 255, 255),
        );
      }

      switch (item) {
        case ComicPanelRenderItem(:final panel):
          _paintPanel(
            canvas,
            panel,
            decodedImages: decodedImages,
            paperColor: paperColor,
            filterQuality: imageFilterQuality,
          );
        case ComicElementRenderItem(:final element):
          _paintElement(
            canvas,
            element,
            decodedImages: decodedImages,
            filterQuality: imageFilterQuality,
          );
        case ComicStrokeRenderItem(:final stroke):
          _paintStroke(
            canvas,
            stroke,
            paperColor: paperColor,
          );
      }

      if (needsLayerSave) {
        canvas.restore();
      }
    }

    canvas.restore();
  }

  static Path _polygonPath(List<Offset> points) {
    final path = Path();
    if (points.length < 3) return path;
    path.moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      path.lineTo(points[i].dx, points[i].dy);
    }
    path.close();
    return path;
  }

  static void _paintPanel(
    Canvas canvas,
    ComicPanel panel, {
    required Map<String, ui.Image> decodedImages,
    required Color paperColor,
    FilterQuality filterQuality = FilterQuality.medium,
  }) {
    if (panel.points.length < 3) return;
    final polyPath = _polygonPath(panel.points);

    // 叠格或空框先填白纸底色，确保叠格能干净遮挡下层分镜
    canvas.drawPath(
      polyPath,
      Paint()
        ..color = paperColor
        ..style = PaintingStyle.fill,
    );

    final imagePath = panel.imagePath;
    final image = imagePath != null ? decodedImages[imagePath] : null;
    if (image != null) {
      canvas.save();
      canvas.clipPath(polyPath);

      final natW = (panel.imageNaturalWidth ?? image.width).toDouble();
      final natH = (panel.imageNaturalHeight ?? image.height).toDouble();
      final drawW = natW * panel.imageScale;
      final drawH = natH * panel.imageScale;
      final cx = panel.imageOffset.dx + drawW / 2.0;
      final cy = panel.imageOffset.dy + drawH / 2.0;

      canvas.translate(cx, cy);
      if (panel.imageRotationDeg.abs() > 1e-4) {
        canvas.rotate(panel.imageRotationDeg * math.pi / 180.0);
      }
      final src = Rect.fromLTWH(
        0,
        0,
        image.width.toDouble(),
        image.height.toDouble(),
      );
      final dst = Rect.fromCenter(
        center: Offset.zero,
        width: drawW,
        height: drawH,
      );
      canvas.drawImageRect(
        image,
        src,
        dst,
        Paint()
          ..filterQuality = filterQuality
          ..isAntiAlias = true,
      );
      canvas.restore();
    }

    if (panel.borderWidth > 0) {
      canvas.drawPath(
        polyPath,
        Paint()
          ..color = Color(panel.borderColorValue)
          ..style = PaintingStyle.stroke
          ..strokeWidth = panel.borderWidth
          ..strokeJoin = StrokeJoin.miter
          ..strokeMiterLimit = 4.0
          ..isAntiAlias = true,
      );
    }
  }

  static void _paintElement(
    Canvas canvas,
    ComicElement element, {
    required Map<String, ui.Image> decodedImages,
    FilterQuality filterQuality = FilterQuality.medium,
  }) {
    if (element.width <= 0 || element.height <= 0 || element.opacity <= 0) {
      return;
    }

    canvas.save();
    final matrix = comicElementMatrix(element);
    canvas.transform(matrix.storage);

    final localRect = Rect.fromLTWH(0, 0, element.width, element.height);
    final needsAlphaLayer =
        element.opacity < 0.999 || element.blendMode != BlendMode.srcOver;
    if (needsAlphaLayer) {
      final layerPaint = Paint()
        ..color = Color.fromARGB(
          (element.opacity.clamp(0.0, 1.0) * 255).round(),
          255,
          255,
          255,
        )
        ..blendMode = element.kind == ComicElementKind.sticker
            ? element.blendMode
            : BlendMode.srcOver;
      canvas.saveLayer(localRect.inflate(element.featherPx + 24), layerPaint);
    }

    if (element.cropMask.length >= 3 &&
        !_isFullCropMask(element.cropMask)) {
      final maskPath = Path();
      for (var i = 0; i < element.cropMask.length; i++) {
        final p = element.cropMask[i];
        final px = p.dx * element.width;
        final py = p.dy * element.height;
        if (i == 0) {
          maskPath.moveTo(px, py);
        } else {
          maskPath.lineTo(px, py);
        }
      }
      maskPath.close();
      canvas.clipPath(maskPath);
    }

    switch (element.kind) {
      case ComicElementKind.bubble:
        _paintSpeechBubble(canvas, element);
      case ComicElementKind.text:
        _paintTextElement(canvas, element);
      case ComicElementKind.sticker:
        _paintStickerElement(
          canvas,
          element,
          decodedImages: decodedImages,
          filterQuality: filterQuality,
        );
    }

    if (needsAlphaLayer) {
      canvas.restore();
    }
    canvas.restore();
  }

  static bool _isFullCropMask(List<Offset> mask) {
    if (mask.length != 4) return false;
    return (mask[0] - const Offset(0, 0)).distance < 1e-4 &&
        (mask[1] - const Offset(1, 0)).distance < 1e-4 &&
        (mask[2] - const Offset(1, 1)).distance < 1e-4 &&
        (mask[3] - const Offset(0, 1)).distance < 1e-4;
  }

  static void _paintSpeechBubble(Canvas canvas, ComicElement element) {
    final spec = element.bubble ?? const SpeechBubbleSpec();
    final size = Size(element.width, element.height);
    final geom = _resolveBubbleGeom(spec, size);
    final paths = geom.paths;

    if (spec.hasFill) {
      final fillPaint = Paint()
        ..color = Color(spec.fillColorValue)
        ..style = PaintingStyle.fill
        ..isAntiAlias = true;
      for (final path in paths) {
        canvas.drawPath(path, fillPaint);
      }
    }

    if (geom.speedLinesPath != null && paths.isNotEmpty) {
      canvas.save();
      canvas.clipPath(paths.first);
      canvas.drawPath(
        geom.speedLinesPath!,
        Paint()
          ..color = Color(spec.strokeColorValue)
          ..style = PaintingStyle.fill
          ..isAntiAlias = true,
      );
      canvas.restore();
    }

    if (spec.strokeWidth > 0) {
      final strokePaint = Paint()
        ..color = Color(spec.strokeColorValue)
        ..style = PaintingStyle.stroke
        ..strokeWidth = spec.strokeWidth
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..isAntiAlias = true;
      final strokePaths = geom.dashedPaths ?? paths;
      for (final path in strokePaths) {
        canvas.drawPath(path, strokePaint);
      }
    }

    if (element.text.isNotEmpty) {
      final tb = spec.preset.textBox;
      final textRect = Rect.fromLTWH(
        tb.left * element.width,
        tb.top * element.height,
        tb.width * element.width,
        tb.height * element.height,
      );
      ComicPageRenderEngine.paintComicText(
        canvas,
        element,
        textRect,
        drawBackground: false,
      );
    }
  }

  static void _paintTextElement(Canvas canvas, ComicElement element) {
    final rect = Rect.fromLTWH(0, 0, element.width, element.height);
    ComicPageRenderEngine.paintComicText(
      canvas,
      element,
      rect.deflate(4),
      drawBackground: true,
    );
  }

  static void _paintStickerElement(
    Canvas canvas,
    ComicElement element, {
    required Map<String, ui.Image> decodedImages,
    FilterQuality filterQuality = FilterQuality.medium,
  }) {
    final rect = Rect.fromLTWH(0, 0, element.width, element.height);
    final image =
        (element.stickerAssetPath != null
            ? decodedImages[element.stickerAssetPath!]
            : null) ??
        (element.stickerId != null ? decodedImages[element.stickerId!] : null);

    if (image == null) {
      // 尚未解码完成时绘制极轻量占位虚框
      final placeholderPaint = Paint()
        ..color = const Color(0x55888888)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5;
      drawDashedPath(
        canvas,
        Path()..addRect(rect),
        placeholderPaint,
        dashLength: 6,
        gapLength: 4,
      );
      return;
    }

    final paint = Paint()
      ..isAntiAlias = true
      ..filterQuality = filterQuality;

    if (element.tintColorValue != null) {
      paint.colorFilter = ColorFilter.mode(
        Color(element.tintColorValue!),
        BlendMode.srcIn,
      );
    }
    if (element.featherPx > 0.1) {
      paint.maskFilter = MaskFilter.blur(
        BlurStyle.normal,
        element.featherPx * 0.5,
      );
    }

    if (element.tileable) {
      paint.shader = _resolveTileShader(image, element.tileScale);
      canvas.drawRect(rect, paint);
      return;
    }

    final src = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    canvas.drawImageRect(image, src, rect, paint);
  }

  static void _paintStroke(
    Canvas canvas,
    ComicStroke stroke, {
    required Color paperColor,
  }) {
    if (stroke.points.isEmpty) return;
    final color = stroke.isEraser
        ? paperColor
        : Color(stroke.colorValue).withValues(
            alpha: stroke.opacity.clamp(0.0, 1.0),
          );
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke.strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    if (stroke.points.length == 1) {
      canvas.drawCircle(
        stroke.points.first,
        stroke.strokeWidth / 2.0,
        Paint()..color = color,
      );
      return;
    }

    final path = Path()
      ..moveTo(stroke.points.first.dx, stroke.points.first.dy);
    for (var i = 1; i < stroke.points.length - 1; i++) {
      final curr = stroke.points[i];
      final next = stroke.points[i + 1];
      path.quadraticBezierTo(
        curr.dx,
        curr.dy,
        (curr.dx + next.dx) / 2.0,
        (curr.dy + next.dy) / 2.0,
      );
    }
    path.lineTo(stroke.points.last.dx, stroke.points.last.dy);
    canvas.drawPath(path, paint);
  }

  /// 通用虚线绘制辅助函数。
  static void drawDashedPath(
    Canvas canvas,
    Path path,
    Paint paint, {
    double dashLength = 6.0,
    double gapLength = 4.0,
  }) {
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = math.min(distance + dashLength, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance += dashLength + gapLength;
      }
    }
  }

  /// 漫画横排 / 日漫竖排（从右向左列、从上向下逐字排版 + 标点旋转与偏移映射）渲染器。
  static void paintComicText(
    Canvas canvas,
    Rect box, {
    required String text,
    required String fontFamily,
    required double fontSize,
    required double lineHeight,
    required TextAlign textAlign,
    required ComicWritingMode writingMode,
    required Color color,
    required Color strokeColor,
    required double strokeWidth,
    required bool bold,
  }) {
    if (text.isEmpty || box.width <= 1 || box.height <= 1) return;

    canvas.save();
    canvas.clipRect(box.inflate(strokeWidth + 2));

    if (writingMode == ComicWritingMode.horizontalTb) {
      _paintHorizontalText(
        canvas,
        box,
        text: text,
        fontFamily: fontFamily,
        fontSize: fontSize,
        lineHeight: lineHeight,
        textAlign: textAlign,
        color: color,
        strokeColor: strokeColor,
        strokeWidth: strokeWidth,
        bold: bold,
      );
    } else {
      _paintVerticalRlText(
        canvas,
        box,
        text: text,
        fontFamily: fontFamily,
        fontSize: fontSize,
        lineHeight: lineHeight,
        textAlign: textAlign,
        color: color,
        strokeColor: strokeColor,
        strokeWidth: strokeWidth,
        bold: bold,
      );
    }

    canvas.restore();
  }

  static void _paintHorizontalText(
    Canvas canvas,
    Rect box, {
    required String text,
    required String fontFamily,
    required double fontSize,
    required double lineHeight,
    required TextAlign textAlign,
    required Color color,
    required Color strokeColor,
    required double strokeWidth,
    required bool bold,
  }) {
    final weight = bold ? FontWeight.w700 : FontWeight.w500;
    final fillStyle = TextStyle(
      fontFamily: fontFamily,
      fontSize: fontSize,
      height: lineHeight,
      fontWeight: weight,
      color: color,
    );

    final fillPainter = TextPainter(
      text: TextSpan(text: text, style: fillStyle),
      textAlign: textAlign,
      textDirection: TextDirection.ltr,
    )..layout(minWidth: box.width, maxWidth: box.width);

    final dy = box.top + math.max(0.0, (box.height - fillPainter.height) / 2.0);
    final origin = Offset(box.left, dy);

    if (strokeWidth > 0.05) {
      final strokePainter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: fontFamily,
            fontSize: fontSize,
            height: lineHeight,
            fontWeight: weight,
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = strokeWidth * 2.0
              ..strokeJoin = StrokeJoin.round
              ..strokeCap = StrokeCap.round
              ..color = strokeColor,
          ),
        ),
        textAlign: textAlign,
        textDirection: TextDirection.ltr,
      )..layout(minWidth: box.width, maxWidth: box.width);
      strokePainter.paint(canvas, origin);
    }

    fillPainter.paint(canvas, origin);
  }

  static const _verticalRotateChars = {
    '—', '–', '…', '‥', 'ー', '－', '-', '~', '～',
    '(', ')', '（', '）', '[', ']', '「', '」', '『', '』',
    '【', '】', '《', '》', '〈', '〉', '＝', '=', '：', ':', '；', ';',
  };

  static const _verticalCornerPunct = {'、', '。', '，', '．', ',', '.'};

  static const _verticalSmallKana = {
    'ぁ', 'ぃ', 'ぅ', 'ぇ', 'ぉ', 'っ', 'ゃ', 'ゅ', 'ょ', 'ゎ',
    'ァ', 'ィ', 'ゥ', 'ェ', 'ォ', 'ッ', 'ャ', 'ュ', 'ョ', 'ヮ',
  };

  static void _paintVerticalRlText(
    Canvas canvas,
    Rect box, {
    required String text,
    required String fontFamily,
    required double fontSize,
    required double lineHeight,
    required TextAlign textAlign,
    required Color color,
    required Color strokeColor,
    required double strokeWidth,
    required bool bold,
  }) {
    final weight = bold ? FontWeight.w700 : FontWeight.w500;
    final colStep = fontSize * lineHeight.clamp(0.9, 2.5);
    final charStep = fontSize * 1.06;
    final maxRowsPerCol = math.max(1, (box.height / charStep).floor());

    // 将原始文本按换行与列高拆成从右向左排列的字符列
    final columns = <List<String>>[];
    final paragraphs = text.replaceAll('\r\n', '\n').split('\n');
    for (final para in paragraphs) {
      final chars = para.runes.map(String.fromCharCode).toList();
      if (chars.isEmpty) {
        columns.add(const []);
        continue;
      }
      for (var i = 0; i < chars.length; i += maxRowsPerCol) {
        final end = math.min(i + maxRowsPerCol, chars.length);
        columns.add(chars.sublist(i, end));
      }
    }
    if (columns.isEmpty) return;

    final totalWidth = (columns.length - 1) * colStep + fontSize;
    final startRightCenterX = switch (textAlign) {
      TextAlign.left || TextAlign.start => box.right - fontSize / 2.0,
      TextAlign.right || TextAlign.end => box.left + totalWidth - fontSize / 2.0,
      _ => box.center.dx + (totalWidth - fontSize) / 2.0,
    };

    final fillStyle = TextStyle(
      fontFamily: fontFamily,
      fontSize: fontSize,
      height: 1.0,
      fontWeight: weight,
      color: color,
    );
    final strokeStyle = strokeWidth > 0.05
        ? TextStyle(
            fontFamily: fontFamily,
            fontSize: fontSize,
            height: 1.0,
            fontWeight: weight,
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = strokeWidth * 2.0
              ..strokeJoin = StrokeJoin.round
              ..strokeCap = StrokeCap.round
              ..color = strokeColor,
          )
        : null;

    for (var colIdx = 0; colIdx < columns.length; colIdx++) {
      final col = columns[colIdx];
      if (col.isEmpty) continue;
      final colCenterX = startRightCenterX - colIdx * colStep;
      final colHeight = col.length * charStep;
      final startY = switch (textAlign) {
        TextAlign.center =>
          box.top + math.max(0.0, (box.height - colHeight) / 2.0),
        TextAlign.right || TextAlign.end =>
          math.max(box.top, box.bottom - colHeight),
        _ => box.top,
      };

      for (var rowIdx = 0; rowIdx < col.length; rowIdx++) {
        final ch = col[rowIdx];
        if (ch == ' ' || ch == '\t') continue;

        final cellCenterY = startY + rowIdx * charStep + charStep / 2.0;
        final rotate90 = _verticalRotateChars.contains(ch);
        final isCornerPunct = _verticalCornerPunct.contains(ch);
        final isSmallKana = _verticalSmallKana.contains(ch);

        final tpFill = TextPainter(
          text: TextSpan(text: ch, style: fillStyle),
          textDirection: TextDirection.ltr,
        )..layout();

        TextPainter? tpStroke;
        if (strokeStyle != null) {
          tpStroke = TextPainter(
            text: TextSpan(text: ch, style: strokeStyle),
            textDirection: TextDirection.ltr,
          )..layout();
        }

        canvas.save();
        var tx = colCenterX;
        var ty = cellCenterY;
        if (isCornerPunct) {
          tx += fontSize * 0.24;
          ty -= fontSize * 0.24;
        } else if (isSmallKana) {
          tx += fontSize * 0.08;
        }
        canvas.translate(tx, ty);
        if (rotate90) {
          canvas.rotate(math.pi / 2.0);
        }
        final drawOffset = Offset(-tpFill.width / 2.0, -tpFill.height / 2.0);
        tpStroke?.paint(canvas, drawOffset);
        tpFill.paint(canvas, drawOffset);
        canvas.restore();
      }
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    onPaintCallback?.call();
    paintPage(
      canvas,
      size,
      page,
      decodedImages: decodedImages,
      drawPaperShadow: drawPaperShadow,
      isDarkTheme: isDarkTheme,
      imageFilterQuality: imageFilterQuality,
      excludedPanelIds: excludedPanelIds,
      excludedElementIds: excludedElementIds,
    );
  }

  @override
  bool shouldRepaint(ComicPagePainter oldDelegate) {
    if (oldDelegate.page != page ||
        oldDelegate.textCacheVersion != textCacheVersion ||
        oldDelegate.drawPaperShadow != drawPaperShadow ||
        oldDelegate.isDarkTheme != isDarkTheme ||
        oldDelegate.imageFilterQuality != imageFilterQuality ||
        !_sameStringSet(oldDelegate.excludedPanelIds, excludedPanelIds) ||
        !_sameStringSet(oldDelegate.excludedElementIds, excludedElementIds)) {
      return true;
    }
    if (decodedImagesRevision != null &&
        oldDelegate.decodedImagesRevision != null) {
      return oldDelegate.decodedImagesRevision != decodedImagesRevision;
    }
    return !_sameDecodedImageMap(oldDelegate.decodedImages, decodedImages);
  }
}

/// 漫画画布 Layer 0.5 动静分离草稿层：拖拽/缩放/旋转/调构图时仅绘制当前被交互的单个分镜或元素，
/// 让静态 Layer 0（整页其余高清分镜/文字/贴纸）在 60fps 拖拽期间保持 0 次重绘。
class ComicSingleDraftPainter extends CustomPainter {
  const ComicSingleDraftPainter({
    required this.pageSize,
    required this.paperColor,
    required this.decodedImages,
    this.decodedImagesRevision,
    this.draftPanel,
    this.draftElement,
    this.layerOpacity = 1.0,
    this.imageFilterQuality = FilterQuality.low,
    this.onPaintCallback,
  });

  final Size pageSize;
  final Color paperColor;
  final Map<String, ui.Image> decodedImages;
  final int? decodedImagesRevision;
  final ComicPanel? draftPanel;
  final ComicElement? draftElement;
  final double layerOpacity;
  final FilterQuality imageFilterQuality;
  @visibleForTesting
  final VoidCallback? onPaintCallback;

  @override
  void paint(Canvas canvas, Size size) {
    onPaintCallback?.call();
    if (size.width <= 0 || size.height <= 0) return;
    if (draftPanel == null && draftElement == null) return;
    final opacity = layerOpacity.clamp(0.0, 1.0);
    if (opacity <= 0) return;

    final pageW = math.max(1.0, pageSize.width);
    final pageH = math.max(1.0, pageSize.height);
    final sx = size.width / pageW;
    final sy = size.height / pageH;
    final pageRect = Rect.fromLTWH(0, 0, pageW, pageH);

    canvas.save();
    canvas.scale(sx, sy);
    canvas.clipRect(pageRect);

    final needsLayerSave = opacity < 0.999;
    if (needsLayerSave) {
      canvas.saveLayer(
        pageRect,
        Paint()..color = Color.fromARGB((opacity * 255).round(), 255, 255, 255),
      );
    }

    if (draftPanel != null) {
      ComicPagePainter._paintPanel(
        canvas,
        draftPanel!,
        decodedImages: decodedImages,
        paperColor: paperColor,
        filterQuality: imageFilterQuality,
      );
    }
    if (draftElement != null) {
      ComicPagePainter._paintElement(
        canvas,
        draftElement!,
        decodedImages: decodedImages,
        filterQuality: imageFilterQuality,
      );
    }

    if (needsLayerSave) {
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(ComicSingleDraftPainter oldDelegate) {
    if (oldDelegate.pageSize != pageSize ||
        oldDelegate.paperColor != paperColor ||
        oldDelegate.draftPanel != draftPanel ||
        oldDelegate.draftElement != draftElement ||
        oldDelegate.layerOpacity != layerOpacity ||
        oldDelegate.imageFilterQuality != imageFilterQuality) {
      return true;
    }
    if (decodedImagesRevision != null &&
        oldDelegate.decodedImagesRevision != null) {
      return oldDelegate.decodedImagesRevision != decodedImagesRevision;
    }
    return !_sameDecodedImageMap(oldDelegate.decodedImages, decodedImages);
  }
}

/// 漫画画布 Layer 1 交互覆盖层（选框、顶点/边/8向缩放旋转手柄、吸附线、切割预览带、
/// 自适应分镜编号徽章、双页半页指示与 V5 角色自由坐标落点）。
class ComicOverlayPainter extends CustomPainter {
  const ComicOverlayPainter({
    required this.page,
    required this.colors,
    required this.viewportScale,
    this.activePanelId,
    this.activeElementId,
    this.generatingPanelId,
    this.activeSection = 0,
    this.showGrid = false,
    this.showPanelBadges = true,
    this.isAdjustingImage = false,
    this.snapGuides = const [],
    this.cutStart,
    this.cutEnd,
    this.cutGutter = 14.0,
    this.cutHoverHit,
    this.draftPanelRect,
    this.draftPanelType = ComicPanelType.normal,
    this.liveStroke,
    this.characterMarkers = const [],
    this.showCharacterMarkers = false,
    this.draggingCharacterId,
    this.onPaintCallback,
  });

  final ComicPage page;
  final UiColors colors;
  final double viewportScale;
  final String? activePanelId;
  final String? activeElementId;
  final String? generatingPanelId;
  final int activeSection;
  final bool showGrid;
  final bool showPanelBadges;
  final bool isAdjustingImage;
  final List<ComicSnapGuide> snapGuides;
  final Offset? cutStart;
  final Offset? cutEnd;
  final double cutGutter;
  final ComicCutHit? cutHoverHit;
  final Rect? draftPanelRect;
  final ComicPanelType draftPanelType;
  final ComicStroke? liveStroke;
  final List<ComicCharacterMarker> characterMarkers;
  final bool showCharacterMarkers;
  final String? draggingCharacterId;
  @visibleForTesting
  final VoidCallback? onPaintCallback;

  double get _inv => (1.0 / viewportScale.clamp(0.2, 5.0));

  @override
  void paint(Canvas canvas, Size size) {
    onPaintCallback?.call();
    final pageW = math.max(1.0, page.width.toDouble());
    final pageH = math.max(1.0, page.height.toDouble());
    final sx = size.width / pageW;
    final sy = size.height / pageH;

    canvas.save();
    canvas.scale(sx, sy);

    // 1. 辅助网格
    if (showGrid) {
      _paintGrid(canvas, pageW, pageH);
    }

    // 2. 双页跨页分界线 & 当前编辑半页虚线指示
    if (page.layout.isSpread) {
      _paintSpreadGuide(canvas);
    }

    // 3. 实时手绘笔迹预览
    if (liveStroke != null) {
      ComicPagePainter._paintStroke(
        canvas,
        liveStroke!,
        paperColor: Color(page.backgroundColorValue),
      );
    }

    // 4. 所有可见分镜格编号徽章 & 生成中脉冲高亮
    final sortedPanels = sortPanelsByReadingOrder(
      page.panels,
      page.readingDirection,
    );
    final visibleLayerIds = {
      for (final l in page.ensureLayers().layers)
        if (l.visible) l.id,
    };

    for (var i = 0; i < sortedPanels.length; i++) {
      final panel = sortedPanels[i];
      if (!visibleLayerIds.contains(panel.layerId)) continue;
      final isSelected = panel.id == activePanelId;
      final isGenerating = panel.id == generatingPanelId;

      if (isGenerating) {
        _paintGeneratingFrame(canvas, panel);
      }
      if (showPanelBadges) {
        _paintPanelBadge(
          canvas,
          panel,
          index: i + 1,
          selected: isSelected,
          generating: isGenerating,
        );
      }
    }

    // 5. 当前选中画框选框 + 顶点/边中点/旋转手柄 + 调构图指示
    if (activePanelId != null) {
      final selectedPanel = page.panels
          .where((p) => p.id == activePanelId)
          .firstOrNull;
      if (selectedPanel != null &&
          visibleLayerIds.contains(selectedPanel.layerId)) {
        _paintSelectedPanelHandles(canvas, selectedPanel);
        if (showCharacterMarkers && characterMarkers.isNotEmpty) {
          _paintCharacterMarkers(canvas, selectedPanel);
        }
      }
    }

    // 6. 当前选中元素（气泡/文字/贴纸）选框 + 8向缩放与旋转柄 + 气泡尾尖手柄
    if (activeElementId != null) {
      final selectedEl = page.elements
          .where((e) => e.id == activeElementId)
          .firstOrNull;
      if (selectedEl != null && visibleLayerIds.contains(selectedEl.layerId)) {
        _paintSelectedElementHandles(canvas, selectedEl);
      }
    }

    // 7. 拖拽新建画框预览
    if (draftPanelRect != null &&
        draftPanelRect!.width > 2 &&
        draftPanelRect!.height > 2) {
      final color = draftPanelType == ComicPanelType.overlay
          ? colors.amber
          : colors.brand;
      canvas.drawRect(
        draftPanelRect!,
        Paint()..color = color.withValues(alpha: 0.12),
      );
      ComicPagePainter.drawDashedPath(
        canvas,
        Path()..addRect(draftPanelRect!),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0 * _inv,
        dashLength: 7 * _inv,
        gapLength: 5 * _inv,
      );
    }

    // 8. 紫色对齐/等距吸附参考线
    if (snapGuides.isNotEmpty) {
      _paintSnapGuides(canvas);
    }

    // 9. 自由切割红虚线 + gutter 沟槽预览带 + 边缘吸附环
    if (cutHoverHit != null) {
      canvas.drawCircle(
        cutHoverHit!.point,
        6.0 * _inv,
        Paint()
          ..color = colors.error.withValues(alpha: 0.25)
          ..style = PaintingStyle.fill,
      );
      canvas.drawCircle(
        cutHoverHit!.point,
        6.0 * _inv,
        Paint()
          ..color = colors.error
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8 * _inv,
      );
    }
    if (cutStart != null && cutEnd != null) {
      _paintCutPreview(canvas, cutStart!, cutEnd!);
    }

    canvas.restore();
  }

  void _paintGrid(Canvas canvas, double w, double h) {
    const step = 64.0;
    final p = Paint()
      ..color = colors.ink.withValues(alpha: 0.08)
      ..strokeWidth = 1.0 * _inv;
    for (var x = step; x < w; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, h), p);
    }
    for (var y = step; y < h; y += step) {
      canvas.drawLine(Offset(0, y), Offset(w, y), p);
    }
  }

  void _paintSpreadGuide(Canvas canvas) {
    final halfRect = sectionBounds(page, activeSection);
    final activePaint = Paint()
      ..color = colors.accent.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0 * _inv;
    ComicPagePainter.drawDashedPath(
      canvas,
      Path()..addRect(halfRect.deflate(4 * _inv)),
      activePaint,
      dashLength: 10 * _inv,
      gapLength: 6 * _inv,
    );

    final spinePaint = Paint()
      ..color = colors.strong.withValues(alpha: 0.5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5 * _inv;
    if (page.layout == ComicLayoutType.spreadPortrait) {
      final midX = page.width / 2.0;
      ComicPagePainter.drawDashedPath(
        canvas,
        Path()
          ..moveTo(midX, 0)
          ..lineTo(midX, page.height.toDouble()),
        spinePaint,
        dashLength: 8 * _inv,
        gapLength: 6 * _inv,
      );
    } else if (page.layout == ComicLayoutType.spreadLandscape) {
      final midY = page.height / 2.0;
      ComicPagePainter.drawDashedPath(
        canvas,
        Path()
          ..moveTo(0, midY)
          ..lineTo(page.width.toDouble(), midY),
        spinePaint,
        dashLength: 8 * _inv,
        gapLength: 6 * _inv,
      );
    }
  }

  void _paintGeneratingFrame(Canvas canvas, ComicPanel panel) {
    final path = ComicPagePainter._polygonPath(panel.points);
    canvas.drawPath(
      path,
      Paint()
        ..color = colors.brand.withValues(alpha: 0.10)
        ..style = PaintingStyle.fill,
    );
    ComicPagePainter.drawDashedPath(
      canvas,
      path,
      Paint()
        ..color = colors.brand
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0 * _inv,
      dashLength: 9 * _inv,
      gapLength: 5 * _inv,
    );
  }

  void _paintPanelBadge(
    Canvas canvas,
    ComicPanel panel, {
    required int index,
    required bool selected,
    required bool generating,
  }) {
    final placed = placeComicPanelBadge(panel.points);
    if (placed == null) return;

    final isOverlay = panel.type == ComicPanelType.overlay;
    final accent = isOverlay ? colors.amber : colors.brand;
    final w = 30.0 * placed.scale;
    final h = 24.0 * placed.scale;
    final rect = Rect.fromLTWH(placed.x, placed.y, w, h);

    final bg = selected || generating
        ? accent
        : (colors.dark
              ? const Color(0xCC161616)
              : const Color(0xE6FFFFFF));
    final fg = selected || generating
        ? (isOverlay ? const Color(0xFF111111) : colors.onBrand)
        : (isOverlay ? colors.amber : colors.ink);

    final rrect = RRect.fromRectAndRadius(
      rect,
      Radius.circular(6.0 * placed.scale),
    );
    canvas.drawRRect(rrect, Paint()..color = bg);
    if (!selected && !generating) {
      canvas.drawRRect(
        rrect,
        Paint()
          ..color = accent.withValues(alpha: 0.65)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
    }

    final tp = ComicPagePainter._resolveBadgePainter(
      index,
      11.5 * placed.scale,
      fg,
    );
    tp.paint(
      canvas,
      Offset(
        rect.center.dx - tp.width / 2.0,
        rect.center.dy - tp.height / 2.0,
      ),
    );
  }

  void _paintSelectedPanelHandles(Canvas canvas, ComicPanel panel) {
    final isOverlay = panel.type == ComicPanelType.overlay;
    final color = isAdjustingImage
        ? colors.ok
        : (isOverlay ? colors.amber : colors.brand);
    final polyPath = ComicPagePainter._polygonPath(panel.points);

    canvas.drawPath(
      polyPath,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2 * _inv
        ..strokeJoin = StrokeJoin.round,
    );

    if (isAdjustingImage) {
      // 调构图模式下仅画高亮提示外框与图片实际边界虚框
      final natSize = panel.imageNaturalSize;
      if (panel.hasImage && natSize != null) {
        final imgRect = Rect.fromLTWH(
          panel.imageOffset.dx,
          panel.imageOffset.dy,
          natSize.width * panel.imageScale,
          natSize.height * panel.imageScale,
        );
        ComicPagePainter.drawDashedPath(
          canvas,
          Path()..addRect(imgRect),
          Paint()
            ..color = colors.ok.withValues(alpha: 0.75)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4 * _inv,
          dashLength: 6 * _inv,
          gapLength: 4 * _inv,
        );
      }
      return;
    }

    final vertexR = 5.2 * _inv;
    final edgeHalf = 4.0 * _inv;
    final fillWhite = Paint()..color = Colors.white;
    final strokeHandle = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8 * _inv;

    // 边中点方柄
    for (var i = 0; i < panel.points.length; i++) {
      final a = panel.points[i];
      final b = panel.points[(i + 1) % panel.points.length];
      final mid = Offset((a.dx + b.dx) / 2.0, (a.dy + b.dy) / 2.0);
      final sq = Rect.fromCenter(
        center: mid,
        width: edgeHalf * 2,
        height: edgeHalf * 2,
      );
      canvas.drawRect(sq, fillWhite);
      canvas.drawRect(sq, strokeHandle);
    }

    // 多边形顶点圆柄
    for (final pt in panel.points) {
      canvas.drawCircle(pt, vertexR, fillWhite);
      canvas.drawCircle(pt, vertexR, strokeHandle);
    }

    // 顶部旋转柄
    final box = panelBounds(panel.points);
    final stemStart = Offset(box.center.dx, box.top);
    final rotCenter = Offset(box.center.dx, box.top - 26.0 * _inv);
    canvas.drawLine(
      stemStart,
      rotCenter,
      Paint()
        ..color = color
        ..strokeWidth = 1.5 * _inv,
    );
    canvas.drawCircle(rotCenter, 5.5 * _inv, fillWhite);
    canvas.drawCircle(rotCenter, 5.5 * _inv, strokeHandle);
  }

  void _paintSelectedElementHandles(Canvas canvas, ComicElement el) {
    final color = colors.evo;
    final matrix = comicElementMatrix(el);

    Offset toPage(Offset local) => MatrixUtils.transformPoint(matrix, local);

    final tl = toPage(Offset.zero);
    final tr = toPage(Offset(el.width, 0));
    final br = toPage(Offset(el.width, el.height));
    final bl = toPage(Offset(0, el.height));

    final borderPath = Path()
      ..moveTo(tl.dx, tl.dy)
      ..lineTo(tr.dx, tr.dy)
      ..lineTo(br.dx, br.dy)
      ..lineTo(bl.dx, bl.dy)
      ..close();

    canvas.drawPath(
      borderPath,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8 * _inv,
    );

    final handleHalf = 4.2 * _inv;
    final fillWhite = Paint()..color = Colors.white;
    final strokeHandle = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7 * _inv;

    // 8 向缩放柄
    final handles = [
      tl,
      Offset((tl.dx + tr.dx) / 2, (tl.dy + tr.dy) / 2),
      tr,
      Offset((tr.dx + br.dx) / 2, (tr.dy + br.dy) / 2),
      br,
      Offset((br.dx + bl.dx) / 2, (br.dy + bl.dy) / 2),
      bl,
      Offset((bl.dx + tl.dx) / 2, (bl.dy + tl.dy) / 2),
    ];
    for (final h in handles) {
      final r = Rect.fromCenter(
        center: h,
        width: handleHalf * 2,
        height: handleHalf * 2,
      );
      canvas.drawRect(r, fillWhite);
      canvas.drawRect(r, strokeHandle);
    }

    // 顶部旋转柄
    final topMid = toPage(Offset(el.width / 2, 0));
    final rotPt = toPage(Offset(el.width / 2, -26.0 * _inv));
    canvas.drawLine(
      topMid,
      rotPt,
      Paint()
        ..color = color
        ..strokeWidth = 1.4 * _inv,
    );
    canvas.drawCircle(rotPt, 5.2 * _inv, fillWhite);
    canvas.drawCircle(rotPt, 5.2 * _inv, strokeHandle);

    // 气泡尾尖拖拽手柄（带尾部的预设显示琥珀菱形柄）
    if (el.kind == ComicElementKind.bubble) {
      final spec = el.bubble ?? const SpeechBubbleSpec();
      final tailNorm = resolveBubbleTailTip(spec);
      if (tailNorm != null) {
        final tailPage = toPage(
          Offset(
            tailNorm.dx / 100.0 * el.width,
            tailNorm.dy / 100.0 * el.height,
          ),
        );
        final d = 6.0 * _inv;
        final diamond = Path()
          ..moveTo(tailPage.dx, tailPage.dy - d)
          ..lineTo(tailPage.dx + d, tailPage.dy)
          ..lineTo(tailPage.dx, tailPage.dy + d)
          ..lineTo(tailPage.dx - d, tailPage.dy)
          ..close();
        canvas.drawPath(diamond, Paint()..color = colors.amber);
        canvas.drawPath(
          diamond,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6 * _inv,
        );
      }
    }
  }

  /// 解析带尾巴预设的默认或自定义尾尖坐标（0..100 空间）；无尾预设返回 null。
  static Offset? resolveBubbleTailTip(SpeechBubbleSpec spec) {
    if (spec.tailTip != null) return spec.tailTip;
    return switch (spec.preset) {
      ComicSpeechBubblePreset.speech ||
      ComicSpeechBubblePreset.whisper => const Offset(18, 96),
      ComicSpeechBubblePreset.speechRight => const Offset(82, 96),
      ComicSpeechBubblePreset.roundBox => const Offset(21, 96),
      _ => null,
    };
  }

  void _paintCharacterMarkers(Canvas canvas, ComicPanel panel) {
    final bounds = panelBounds(panel.points);
    if (bounds.isEmpty) return;

    for (final marker in characterMarkers) {
      if (!marker.enabled) continue;
      final raw = Offset(
        bounds.left + marker.position.dx.clamp(0.0, 1.0) * bounds.width,
        bounds.top + marker.position.dy.clamp(0.0, 1.0) * bounds.height,
      );
      final clamped = clampPointToPolygon(panel.points, raw);
      final isDragging = marker.id == draggingCharacterId;

      final dotColor = switch (marker.gender) {
        'male' => colors.brand,
        'female' => colors.fav,
        _ => colors.evo,
      };
      final r = (isDragging ? 13.0 : 11.0) * _inv;

      if (isDragging) {
        canvas.drawCircle(
          clamped,
          r + 5.0 * _inv,
          Paint()..color = dotColor.withValues(alpha: 0.24),
        );
      }
      canvas.drawCircle(clamped, r, Paint()..color = dotColor);
      canvas.drawCircle(
        clamped,
        r,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0 * _inv,
      );

      final tp = TextPainter(
        text: TextSpan(
          text: '${marker.index + 1}',
          style: UiText.mono(
            11.0 * _inv,
            weight: FontWeight.w700,
            color: Colors.white,
            height: 1.0,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(
          clamped.dx - tp.width / 2.0,
          clamped.dy - tp.height / 2.0,
        ),
      );
      tp.dispose();
    }
  }

  void _paintSnapGuides(Canvas canvas) {
    for (final guide in snapGuides) {
      final paint = Paint()
        ..color = colors.evo
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4 * _inv;
      final path = Path()
        ..moveTo(guide.a.dx, guide.a.dy)
        ..lineTo(guide.b.dx, guide.b.dy);
      if (guide.isMeasure) {
        ComicPagePainter.drawDashedPath(
          canvas,
          path,
          paint,
          dashLength: 5 * _inv,
          gapLength: 4 * _inv,
        );
      } else {
        canvas.drawPath(path, paint);
      }
    }
  }

  void _paintCutPreview(Canvas canvas, Offset a, Offset b) {
    final diff = b - a;
    final len = diff.distance;
    if (len < 1.0) return;

    // 1. gutter 沟槽预览带
    if (cutGutter > 0.5) {
      final nx = -diff.dy / len * (cutGutter / 2.0);
      final ny = diff.dx / len * (cutGutter / 2.0);
      final ribbon = Path()
        ..moveTo(a.dx + nx, a.dy + ny)
        ..lineTo(b.dx + nx, b.dy + ny)
        ..lineTo(b.dx - nx, b.dy - ny)
        ..lineTo(a.dx - nx, a.dy - ny)
        ..close();
      canvas.drawPath(
        ribbon,
        Paint()..color = colors.error.withValues(alpha: 0.18),
      );
    }

    // 2. 红色中心虚线
    ComicPagePainter.drawDashedPath(
      canvas,
      Path()
        ..moveTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy),
      Paint()
        ..color = colors.error
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0 * _inv,
      dashLength: 8 * _inv,
      gapLength: 5 * _inv,
    );

    // 3. 起点与终点圆点
    final dotFill = Paint()..color = colors.error;
    canvas.drawCircle(a, 4.0 * _inv, dotFill);
    canvas.drawCircle(b, 4.0 * _inv, dotFill);
  }

  @override
  bool shouldRepaint(ComicOverlayPainter oldDelegate) =>
      oldDelegate.page != page ||
      oldDelegate.colors != colors ||
      oldDelegate.viewportScale != viewportScale ||
      oldDelegate.activePanelId != activePanelId ||
      oldDelegate.activeElementId != activeElementId ||
      oldDelegate.generatingPanelId != generatingPanelId ||
      oldDelegate.activeSection != activeSection ||
      oldDelegate.showGrid != showGrid ||
      oldDelegate.showPanelBadges != showPanelBadges ||
      oldDelegate.isAdjustingImage != isAdjustingImage ||
      !_sameList(oldDelegate.snapGuides, snapGuides) ||
      oldDelegate.cutStart != cutStart ||
      oldDelegate.cutEnd != cutEnd ||
      oldDelegate.cutGutter != cutGutter ||
      oldDelegate.cutHoverHit != cutHoverHit ||
      oldDelegate.draftPanelRect != draftPanelRect ||
      oldDelegate.draftPanelType != draftPanelType ||
      oldDelegate.liveStroke != liveStroke ||
      !_sameList(oldDelegate.characterMarkers, characterMarkers) ||
      oldDelegate.showCharacterMarkers != showCharacterMarkers ||
      oldDelegate.draggingCharacterId != draggingCharacterId;
}

/// 分镜模板矢量缩略图绘制器（普通框用 `c.ink`，叠格用 `c.amber`，无框用虚线，支持 RTL 实时镜像与格号 ①②③ 预览）。
class ComicTemplateThumbPainter extends CustomPainter {
  const ComicTemplateThumbPainter({
    required this.template,
    required this.colors,
    this.mirrorRtl = false,
    this.showPanelNumbers = false,
  });

  final ComicTemplate template;
  final UiColors colors;
  final bool mirrorRtl;
  final bool showPanelNumbers;

  static const _circledDigits = [
    '①', '②', '③', '④', '⑤', '⑥', '⑦', '⑧', '⑨', '⑩',
    '⑪', '⑫', '⑬', '⑭', '⑮', '⑯', '⑰', '⑱', '⑲', '⑳',
  ];

  @override
  void paint(Canvas canvas, Size size) {
    const pad = 6.0;
    final content = Rect.fromLTWH(
      pad,
      pad,
      math.max(1.0, size.width - pad * 2),
      math.max(1.0, size.height - pad * 2),
    );
    final gutterPx = template.gutter > 0 ? 2.2 : 0.0;

    final normalFill = Paint()
      ..color = colors.card
      ..style = PaintingStyle.fill;
    final overlayFill = Paint()
      ..color = colors.amber.withValues(alpha: 0.18)
      ..style = PaintingStyle.fill;
    final normalStroke = Paint()
      ..color = colors.ink.withValues(alpha: 0.82)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25
      ..strokeJoin = StrokeJoin.miter;
    final overlayStroke = Paint()
      ..color = colors.amber
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35
      ..strokeJoin = StrokeJoin.miter;
    final borderlessStroke = Paint()
      ..color = colors.muted.withValues(alpha: 0.65)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    final mappedPolys = <({ComicTemplatePanel panel, List<Offset> pts})>[];
    for (final p in template.panels) {
      if (p.points.length < 3) continue;
      var mapped = p.points.map((pt) {
        final nx = mirrorRtl ? (1.0 - pt.dx) : pt.dx;
        return Offset(
          content.left + nx * content.width,
          content.top + pt.dy * content.height,
        );
      }).toList();
      if (mirrorRtl) {
        mapped = mapped.reversed.toList();
      }
      if (!p.isOverlay && gutterPx > 0) {
        final inset = insetPolygon(mapped, gutterPx / 2.0, outerBounds: content);
        if (inset.length >= 3) mapped = inset;
      }
      mappedPolys.add((panel: p, pts: mapped));

      final path = ComicPagePainter._polygonPath(mapped);
      canvas.drawPath(path, p.isOverlay ? overlayFill : normalFill);
      if (p.borderWidth <= 0) {
        ComicPagePainter.drawDashedPath(
          canvas,
          path,
          borderlessStroke,
          dashLength: 3.0,
          gapLength: 2.5,
        );
      } else {
        canvas.drawPath(path, p.isOverlay ? overlayStroke : normalStroke);
      }
    }

    if (showPanelNumbers) {
      for (var i = 0; i < mappedPolys.length; i++) {
        final entry = mappedPolys[i];
        final box = panelBounds(entry.pts);
        final center = clampPointToPolygon(entry.pts, box.center);
        final label = i < _circledDigits.length
            ? _circledDigits[i]
            : '${i + 1}';
        final fontSize = math.min(12.0, math.min(box.width, box.height) * 0.48);
        if (fontSize < 6.5) continue;
        final tp = TextPainter(
          text: TextSpan(
            text: label,
            style: UiText.mono(
              fontSize,
              weight: FontWeight.w700,
              color: entry.panel.isOverlay ? colors.amber : colors.accent,
              height: 1.0,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(
          canvas,
          Offset(center.dx - tp.width / 2.0, center.dy - tp.height / 2.0),
        );
        tp.dispose();
      }
    }
  }

  @override
  bool shouldRepaint(ComicTemplateThumbPainter oldDelegate) =>
      oldDelegate.template != template ||
      oldDelegate.colors != colors ||
      oldDelegate.mirrorRtl != mirrorRtl ||
      oldDelegate.showPanelNumbers != showPanelNumbers;
}

/// 漫画页微缩矢量预览绘制器（供右侧页面库列表使用）。
class ComicPageMiniPainter extends CustomPainter {
  const ComicPageMiniPainter({
    required this.page,
    required this.colors,
  });

  final ComicPage page;
  final UiColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final pageRect = Offset.zero & size;
    canvas.drawRect(pageRect, Paint()..color = Color(page.backgroundColorValue));

    final sx = size.width / math.max(1.0, page.width.toDouble());
    final sy = size.height / math.max(1.0, page.height.toDouble());

    for (final panel in page.panels) {
      if (panel.points.length < 3) continue;
      final scaled = [
        for (final p in panel.points) Offset(p.dx * sx, p.dy * sy),
      ];
      final path = ComicPagePainter._polygonPath(scaled);
      final fillColor = panel.hasImage
          ? colors.accent.withValues(alpha: 0.24)
          : (panel.type == ComicPanelType.overlay
                ? colors.amber.withValues(alpha: 0.16)
                : const Color(0xFFF3F4F6));
      canvas.drawPath(path, Paint()..color = fillColor);

      if (panel.borderWidth > 0) {
        canvas.drawPath(
          path,
          Paint()
            ..color = panel.type == ComicPanelType.overlay
                ? colors.amber
                : const Color(0xFF222222)
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(0.8, panel.borderWidth * sx),
        );
      }
    }
  }

  @override
  bool shouldRepaint(ComicPageMiniPainter oldDelegate) =>
      oldDelegate.page != page || oldDelegate.colors != colors;
}
