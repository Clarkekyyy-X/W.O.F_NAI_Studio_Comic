import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart' show Characters;

import '../../data/models/comic/comic_models.dart';
import 'comic_geometry.dart';

/// 漫画排版文字 `ui.Picture` 缓存键（独立于绝对屏幕坐标，直接使用未量化排版尺寸避免列容量边界碰撞）。
final class _ComicTextPictureKey {
  const _ComicTextPictureKey({
    required this.jitterSeed,
    required this.text,
    required this.fontFamily,
    required this.fontSize,
    required this.lineHeight,
    required this.fontWeightValue,
    required this.italic,
    required this.slantDeg,
    required this.letterSpacing,
    required this.scaleX,
    required this.textAlign,
    required this.writingMode,
    required this.tateChuYoko,
    required this.textColorValue,
    required this.textStrokeColorValue,
    required this.textStrokeWidth,
    required this.glowEnabled,
    required this.glowColorValue,
    required this.glowBlurRadius,
    required this.glowOffsetX,
    required this.glowOffsetY,
    required this.jitterAmount,
    required this.textBgColorValue,
    required this.drawBackground,
    required this.width,
    required this.height,
  });

  final int jitterSeed;
  final String text;
  final String fontFamily;
  final double fontSize;
  final double lineHeight;
  final int fontWeightValue;
  final bool italic;
  final double slantDeg;
  final double letterSpacing;
  final double scaleX;
  final TextAlign textAlign;
  final ComicWritingMode writingMode;
  final bool tateChuYoko;
  final int textColorValue;
  final int textStrokeColorValue;
  final double textStrokeWidth;
  final bool glowEnabled;
  final int glowColorValue;
  final double glowBlurRadius;
  final double glowOffsetX;
  final double glowOffsetY;
  final double jitterAmount;
  final int? textBgColorValue;
  final bool drawBackground;
  final double width;
  final double height;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _ComicTextPictureKey &&
          jitterSeed == other.jitterSeed &&
          text == other.text &&
          fontFamily == other.fontFamily &&
          fontSize == other.fontSize &&
          lineHeight == other.lineHeight &&
          fontWeightValue == other.fontWeightValue &&
          italic == other.italic &&
          slantDeg == other.slantDeg &&
          letterSpacing == other.letterSpacing &&
          scaleX == other.scaleX &&
          textAlign == other.textAlign &&
          writingMode == other.writingMode &&
          tateChuYoko == other.tateChuYoko &&
          textColorValue == other.textColorValue &&
          textStrokeColorValue == other.textStrokeColorValue &&
          textStrokeWidth == other.textStrokeWidth &&
          glowEnabled == other.glowEnabled &&
          glowColorValue == other.glowColorValue &&
          glowBlurRadius == other.glowBlurRadius &&
          glowOffsetX == other.glowOffsetX &&
          glowOffsetY == other.glowOffsetY &&
          jitterAmount == other.jitterAmount &&
          textBgColorValue == other.textBgColorValue &&
          drawBackground == other.drawBackground &&
          width == other.width &&
          height == other.height;

  @override
  int get hashCode => Object.hashAll([
    jitterSeed,
    text,
    fontFamily,
    fontSize,
    lineHeight,
    fontWeightValue,
    italic,
    slantDeg,
    letterSpacing,
    scaleX,
    textAlign,
    writingMode,
    tateChuYoko,
    textColorValue,
    textStrokeColorValue,
    textStrokeWidth,
    glowEnabled,
    glowColorValue,
    glowBlurRadius,
    glowOffsetX,
    glowOffsetY,
    jitterAmount,
    textBgColorValue,
    drawBackground,
    width,
    height,
  ]);
}

/// 漫画页纯 Canvas 渲染引擎。
///
/// 画布 `CustomPainter` 与离线导出 (`ui.PictureRecorder`) 100% 共用此渲染实现，
/// 确保所见即所得、零双端差异。
abstract final class ComicPageRenderEngine {
  /// 竖排时需要顺时针旋转 90° 的常见标点与括号。
  static const Set<String> _verticalRotateGlyphs = {
    '「', '」', '『', '』', '（', '）', '(', ')', '[', ']', '{', '}',
    '【', '】', '《', '》', '〈', '〉', '—', '―', '…', '⋯', 'ー', '〜', '~',
    '-', '–', '－', '：', ':', '；', ';',
  };

  /// 竖排时需要向右上微移的小型标点。
  static const Set<String> _verticalCornerPunctuation = {
    '、', '。', '，', '．', ',', '.',
  };

  /// 在 [canvas] 上按页面像素坐标 (`0..page.width`, `0..page.height`) 完整绘制漫画页。
  static void paintPage(
    Canvas canvas,
    ComicPage page, {
    Map<String, ui.Image> panelImages = const {},
    Map<String, ui.Image> elementImages = const {},
    bool drawBackground = true,
    bool clipToPage = true,
  }) {
    final pageRect = Rect.fromLTWH(
      0,
      0,
      page.width.toDouble(),
      page.height.toDouble(),
    );

    canvas.save();
    if (clipToPage) {
      canvas.clipRect(pageRect);
    }
    if (drawBackground) {
      canvas.drawRect(
        pageRect,
        Paint()..color = Color(page.backgroundColorValue),
      );
    }

    final items = comicRenderItems(page);
    for (final item in items) {
      final layerOpacity = item.layer.opacity.clamp(0.0, 1.0);
      if (layerOpacity <= 0) continue;

      final needsLayerAlpha = layerOpacity < 0.999;
      if (needsLayerAlpha) {
        canvas.saveLayer(
          pageRect,
          Paint()..color = Color.fromRGBO(255, 255, 255, layerOpacity),
        );
      }

      switch (item) {
        case ComicPanelRenderItem(:final panel):
          _paintPanel(
            canvas,
            panel,
            panel.imagePath != null ? panelImages[panel.imagePath!] : null,
          );
        case ComicElementRenderItem(:final element):
          _paintElement(
            canvas,
            element,
            element.stickerAssetPath != null
                ? elementImages[element.stickerAssetPath!]
                : null,
          );
        case ComicStrokeRenderItem(:final stroke):
          _paintStroke(canvas, stroke, Color(page.backgroundColorValue));
      }

      if (needsLayerAlpha) {
        canvas.restore();
      }
    }

    canvas.restore();
  }

  static Path _polygonPath(List<Offset> points) {
    final path = Path();
    if (points.isEmpty) return path;
    path.moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      path.lineTo(points[i].dx, points[i].dy);
    }
    path.close();
    return path;
  }

  static void _paintPanel(Canvas canvas, ComicPanel panel, ui.Image? image) {
    if (panel.points.length < 3) return;
    final clipPath = _polygonPath(panel.points);

    canvas.save();
    canvas.clipPath(clipPath);
    if (image != null) {
      final natW = (panel.imageNaturalWidth ?? image.width).toDouble();
      final natH = (panel.imageNaturalHeight ?? image.height).toDouble();
      final drawW = natW * panel.imageScale;
      final drawH = natH * panel.imageScale;
      final cx = panel.imageOffset.dx + drawW / 2.0;
      final cy = panel.imageOffset.dy + drawH / 2.0;

      canvas.save();
      canvas.translate(cx, cy);
      if (panel.imageRotationDeg != 0) {
        canvas.rotate(panel.imageRotationDeg * math.pi / 180.0);
      }
      paintImage(
        canvas: canvas,
        rect: Rect.fromCenter(center: Offset.zero, width: drawW, height: drawH),
        image: image,
        fit: BoxFit.fill,
        filterQuality: FilterQuality.high,
      );
      canvas.restore();
    }
    canvas.restore();

    if (panel.borderWidth > 0) {
      final borderPaint = Paint()
        ..color = Color(panel.borderColorValue)
        ..style = PaintingStyle.stroke
        ..strokeWidth = panel.borderWidth
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..isAntiAlias = true;
      canvas.drawPath(clipPath, borderPaint);
    }
  }

  static void _paintElement(
    Canvas canvas,
    ComicElement element,
    ui.Image? assetImage,
  ) {
    if (element.width <= 0 || element.height <= 0 || element.opacity <= 0) {
      return;
    }

    canvas.save();
    canvas.transform(comicElementMatrix(element).storage);

    final localBounds = Rect.fromLTWH(0, 0, element.width, element.height);
    final useLayer =
        element.opacity < 0.999 ||
        element.blendMode != BlendMode.srcOver ||
        element.featherPx > 0;
    if (useLayer) {
      final glowPad = element.glowEnabled
          ? element.glowBlurRadius * 2.5 +
                math.max(element.glowOffsetX.abs(), element.glowOffsetY.abs())
          : 0.0;
      final layerPaint = Paint()
        ..color = Color.fromRGBO(255, 255, 255, element.opacity.clamp(0.0, 1.0))
        ..blendMode = element.blendMode;
      canvas.saveLayer(
        localBounds.inflate(
          element.featherPx + element.textStrokeWidth * 2.0 + glowPad + 12.0,
        ),
        layerPaint,
      );
    }

    if (element.cropMask.length >= 3) {
      final maskPts = element.cropMask
          .map((p) => Offset(p.dx * element.width, p.dy * element.height))
          .toList();
      canvas.clipPath(_polygonPath(maskPts));
    }

    final size = Size(element.width, element.height);

    // 1. 背景图形 / 贴纸 / 气泡轮廓 / 文字圆角底衬块
    if (assetImage != null &&
        (element.kind == ComicElementKind.sticker ||
            element.kind == ComicElementKind.bubble)) {
      _paintElementImage(canvas, element, assetImage, localBounds);
    } else if (element.kind == ComicElementKind.bubble) {
      final spec = element.bubble ?? const SpeechBubbleSpec();
      _paintSpeechBubble(canvas, spec, size, element.featherPx);
    } else if (element.kind == ComicElementKind.text &&
        element.textBgColorValue != null) {
      final radius = math.min(
        14.0,
        math.min(localBounds.width, localBounds.height) * 0.16,
      );
      final bgPaint = Paint()
        ..color = Color(element.textBgColorValue!)
        ..isAntiAlias = true;
      if (element.featherPx > 0) {
        bgPaint.maskFilter = MaskFilter.blur(
          BlurStyle.normal,
          element.featherPx / 3.0,
        );
      }
      canvas.drawRRect(
        RRect.fromRectAndRadius(localBounds, Radius.circular(radius)),
        bgPaint,
      );
    }

    // 2. 专业漫画排字内容（横排或日漫竖排，含白晕/描边/字重/斜切/长体/颤音/纵中横）
    if (element.text.isNotEmpty) {
      final textBox =
          element.kind == ComicElementKind.bubble && assetImage == null
          ? (element.bubble?.preset.textBox ??
                ComicSpeechBubblePreset.speech.textBox)
          : const Rect.fromLTWH(0.04, 0.04, 0.92, 0.92);
      final avail = Rect.fromLTWH(
        size.width * textBox.left,
        size.height * textBox.top,
        size.width * textBox.width,
        size.height * textBox.height,
      );
      paintComicText(
        canvas,
        element,
        avail,
        drawBackground:
            element.kind == ComicElementKind.bubble &&
            element.textBgColorValue != null,
      );
    }

    if (useLayer) {
      canvas.restore();
    }
    canvas.restore();
  }

  static void _paintElementImage(
    Canvas canvas,
    ComicElement element,
    ui.Image image,
    Rect bounds,
  ) {
    final paint = Paint()
      ..isAntiAlias = true
      ..filterQuality = FilterQuality.high;
    if (element.tintColorValue != null) {
      final tint = Color(element.tintColorValue!);
      // BlendMode.srcIn 完整保留贴纸原始透明通道并乘以任意 RGBA tint 的色相与透明通道。
      paint.colorFilter = ColorFilter.mode(tint, BlendMode.srcIn);
    }
    if (element.featherPx > 0) {
      paint.maskFilter = MaskFilter.blur(
        BlurStyle.normal,
        element.featherPx / 3.0,
      );
    }

    if (element.tileable) {
      final s = element.tileScale.clamp(0.1, 8.0);
      final matrix = Float64List.fromList([
        s, 0, 0, 0,
        0, s, 0, 0,
        0, 0, 1, 0,
        0, 0, 0, 1,
      ]);
      paint.shader = ui.ImageShader(
        image,
        TileMode.repeated,
        TileMode.repeated,
        matrix,
      );
      canvas.drawRect(bounds, paint);
    } else {
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        bounds,
        paint,
      );
    }
  }

  static void _paintSpeechBubble(
    Canvas canvas,
    SpeechBubbleSpec spec,
    Size size,
    double featherPx,
  ) {
    final paths = buildSpeechBubblePaths(spec, size);
    if (paths.isEmpty) return;

    if (spec.hasFill) {
      final fillPaint = Paint()
        ..color = Color(spec.fillColorValue)
        ..style = PaintingStyle.fill
        ..isAntiAlias = true;
      if (featherPx > 0) {
        fillPaint.maskFilter = MaskFilter.blur(
          BlurStyle.normal,
          featherPx / 3.0,
        );
      }
      for (final p in paths) {
        canvas.drawPath(p, fillPaint);
      }
    }

    if (spec.effectiveSpeedLines) {
      final combined = Path();
      for (final p in paths) {
        combined.addPath(p, Offset.zero);
      }
      canvas.save();
      canvas.clipPath(combined);
      final rays = buildBubbleSpeedLinesPath(
        spec.preset,
        size,
        spec.strokeWidth,
      );
      canvas.drawPath(
        rays,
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
        ..strokeCap = spec.preset == ComicSpeechBubblePreset.whisperOval
            ? StrokeCap.round
            : StrokeCap.butt
        ..isAntiAlias = true;

      for (final p in paths) {
        if (spec.preset.isDashed) {
          final dashLen = spec.preset == ComicSpeechBubblePreset.whisperOval
              ? math.max(1.5, spec.strokeWidth)
              : math.max(6.0, spec.strokeWidth * 3.0);
          final gapLen = spec.preset == ComicSpeechBubblePreset.whisperOval
              ? math.max(4.0, spec.strokeWidth * 2.5)
              : math.max(4.5, spec.strokeWidth * 2.2);
          canvas.drawPath(_dashPath(p, dashLen, gapLen), strokePaint);
        } else {
          canvas.drawPath(p, strokePaint);
        }
      }
    }
  }

  static Path _dashPath(Path source, double dashLength, double gapLength) {
    final dashed = Path();
    for (final metric in source.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = math.min(distance + dashLength, metric.length);
        dashed.addPath(metric.extractPath(distance, next), Offset.zero);
        distance += dashLength + gapLength;
      }
    }
    return dashed;
  }

  static const Set<String> _tateChuYokoPairs = {
    '!?',
    '?!',
    '!!',
    '??',
    '！？',
    '？！',
    '！！',
    '？？',
    '!？',
    '！?',
    '?！',
    '？!',
  };

  /// 确定性伪随机扰动（范围 `-1.0..1.0`），确保同一元素画布与导出 100% 像素一致。
  static double _jitterHash(int seed, int salt) {
    var x = (seed ^ (salt * 0x45D9F3B)) & 0x7FFFFFFF;
    x = ((x >> 16) ^ x) * 0x45D9F3B;
    x &= 0x7FFFFFFF;
    x = ((x >> 16) ^ x) * 0x45D9F3B;
    x &= 0x7FFFFFFF;
    x = (x >> 16) ^ x;
    return ((x & 0xFFFF) / 32767.5) - 1.0;
  }

  static bool _isAsciiDigit(String s) {
    if (s.length != 1) return false;
    final code = s.codeUnitAt(0);
    return code >= 0x30 && code <= 0x39;
  }

  /// 将单段竖排文本切分为字素单元（启用 [tateChuYoko] 时自动合并 `!?`/`!!`/两位数字）。
  static List<({String text, bool isTateChuYoko})> _tokenizeVerticalParagraph(
    String paragraph, {
    required bool tateChuYoko,
  }) {
    final graphemes = Characters(paragraph).toList();
    if (!tateChuYoko) {
      return [for (final g in graphemes) (text: g, isTateChuYoko: false)];
    }

    final result = <({String text, bool isTateChuYoko})>[];
    var i = 0;
    while (i < graphemes.length) {
      if (i + 1 < graphemes.length) {
        final pair = '${graphemes[i]}${graphemes[i + 1]}';
        if (_tateChuYokoPairs.contains(pair)) {
          result.add((text: pair, isTateChuYoko: true));
          i += 2;
          continue;
        }
        // 恰好 2 位独立数字（前后非数字）合为一格端正横排
        final prevIsDigit = i > 0 && _isAsciiDigit(graphemes[i - 1]);
        final nextIsDigit =
            i + 2 < graphemes.length && _isAsciiDigit(graphemes[i + 2]);
        if (!prevIsDigit &&
            !nextIsDigit &&
            _isAsciiDigit(graphemes[i]) &&
            _isAsciiDigit(graphemes[i + 1])) {
          result.add((text: pair, isTateChuYoko: true));
          i += 2;
          continue;
        }
      }
      result.add((text: graphemes[i], isTateChuYoko: false));
      i += 1;
    }
    return result;
  }

  static const int _maxTextPictureEntries = 192;
  static final LinkedHashMap<_ComicTextPictureKey, ui.Picture>
  _textPictureCache = LinkedHashMap<_ComicTextPictureKey, ui.Picture>();
  static int _textRenderCacheVersion = 0;

  static int _debugTextCacheHits = 0;
  static int _debugTextCacheMisses = 0;

  /// 文字渲染缓存版本号（每次调用 [clearTextRenderCache] 单调递增，供画布感知字体热加载并重绘）。
  static int get textRenderCacheVersion => _textRenderCacheVersion;

  @visibleForTesting
  static int get debugTextCacheHits => _debugTextCacheHits;

  @visibleForTesting
  static int get debugTextCacheMisses => _debugTextCacheMisses;

  @visibleForTesting
  static int get debugTextCacheSize => _textPictureCache.length;

  /// 清空文字渲染 `ui.Picture` 缓存、释放原生资源并递增版本号（供字体热加载与工作台销毁调用）。
  static void clearTextRenderCache() {
    for (final pic in _textPictureCache.values) {
      pic.dispose();
    }
    _textPictureCache.clear();
    _textRenderCacheVersion++;
  }

  @visibleForTesting
  static void resetDebugMetrics() {
    _debugTextCacheHits = 0;
    _debugTextCacheMisses = 0;
  }

  /// 权威漫画排字渲染入口（画布 `ComicPagePainter` 与离线导出 1:1 共享）。
  ///
  /// 完整支持：字重、斜体、倾斜角 `slantDeg`、横纵缩放 `scaleX`、字距、行距、圆角底衬块、
  /// 多层柔光白晕/投影、外描边、确定性伪随机颤音抖动，以及日漫竖排标点旋转与纵中横。
  /// 内置有界 LRU `ui.Picture` 缓存：静止/平移/拖拽中同样式文字 0 次 `TextPainter.layout()`。
  static void paintComicText(
    Canvas canvas,
    ComicElement element,
    Rect avail, {
    bool drawBackground = false,
    bool useCache = true,
  }) {
    if (element.text.isEmpty || avail.width <= 0 || avail.height <= 0) return;

    if (!useCache) {
      _paintComicTextDirect(
        canvas,
        element,
        avail,
        drawBackground: drawBackground,
      );
      return;
    }

    final key = _ComicTextPictureKey(
      jitterSeed: element.jitterAmount > 0.001 ? element.id.hashCode : 0,
      text: element.text,
      fontFamily: element.fontFamily,
      fontSize: element.fontSize,
      lineHeight: element.lineHeight,
      fontWeightValue: element.fontWeightValue,
      italic: element.italic,
      slantDeg: element.slantDeg,
      letterSpacing: element.letterSpacing,
      scaleX: element.scaleX,
      textAlign: element.textAlign,
      writingMode: element.writingMode,
      tateChuYoko: element.tateChuYoko,
      textColorValue: element.textColorValue,
      textStrokeColorValue: element.textStrokeColorValue,
      textStrokeWidth: element.textStrokeWidth,
      glowEnabled: element.glowEnabled,
      glowColorValue: element.glowColorValue,
      glowBlurRadius: element.glowBlurRadius,
      glowOffsetX: element.glowOffsetX,
      glowOffsetY: element.glowOffsetY,
      jitterAmount: element.jitterAmount,
      textBgColorValue: drawBackground ? element.textBgColorValue : null,
      drawBackground: drawBackground,
      width: avail.width,
      height: avail.height,
    );

    final cached = _textPictureCache.remove(key);
    if (cached != null) {
      _textPictureCache[key] = cached;
      _debugTextCacheHits++;
      canvas.save();
      canvas.translate(avail.left, avail.top);
      canvas.drawPicture(cached);
      canvas.restore();
      return;
    }

    _debugTextCacheMisses++;
    final recorder = ui.PictureRecorder();
    final localRect = Rect.fromLTWH(0, 0, avail.width, avail.height);
    final recCanvas = Canvas(recorder);
    _paintComicTextDirect(
      recCanvas,
      element,
      localRect,
      drawBackground: drawBackground,
    );
    final picture = recorder.endRecording();
    _textPictureCache[key] = picture;
    while (_textPictureCache.length > _maxTextPictureEntries) {
      final oldestKey = _textPictureCache.keys.first;
      _textPictureCache.remove(oldestKey)?.dispose();
    }

    canvas.save();
    canvas.translate(avail.left, avail.top);
    canvas.drawPicture(picture);
    canvas.restore();
  }

  static void _paintComicTextDirect(
    Canvas canvas,
    ComicElement element,
    Rect avail, {
    required bool drawBackground,
  }) {
    if (drawBackground && element.textBgColorValue != null) {
      final radius = math.min(
        12.0,
        math.min(avail.width, avail.height) * 0.16,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(avail, Radius.circular(radius)),
        Paint()
          ..color = Color(element.textBgColorValue!)
          ..isAntiAlias = true,
      );
    }

    if (element.writingMode == ComicWritingMode.verticalRl) {
      _paintVerticalText(canvas, element, avail);
    } else {
      _paintHorizontalText(canvas, element, avail);
    }
  }

  static void _paintStyledTextRun(
    Canvas canvas, {
    required String text,
    required TextStyle baseStyle,
    required ComicElement element,
    required TextAlign textAlign,
    required Offset offset,
    double maxWidth = double.infinity,
  }) {
    // 1. 柔光白晕 / 外发光 / 投影（双层模糊保证白晕在深浅画框上均清晰柔和）
    if (element.glowEnabled) {
      final glowColor = Color(element.glowColorValue);
      final blur = element.glowBlurRadius.clamp(0.5, 64.0);
      final glowOffset = Offset(
        offset.dx + element.glowOffsetX,
        offset.dy + element.glowOffsetY,
      );
      final baseSpread =
          element.textStrokeWidth * 2.0 + math.max(2.0, blur * 0.55);

      for (final pass in [
        (sigma: blur * 0.85, strokeW: baseSpread * 1.15, alphaScale: 0.92),
        (sigma: blur * 0.35, strokeW: baseSpread * 0.7, alphaScale: 0.85),
      ]) {
        final passColor = glowColor.withValues(
          alpha: (glowColor.a * pass.alphaScale).clamp(0.0, 1.0),
        );
        final haloStroke = TextPainter(
          text: TextSpan(
            text: text,
            style: baseStyle.copyWith(
              foreground: Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = pass.strokeW
                ..strokeJoin = StrokeJoin.round
                ..strokeCap = StrokeCap.round
                ..color = passColor
                ..maskFilter = MaskFilter.blur(BlurStyle.normal, pass.sigma),
            ),
          ),
          textAlign: textAlign,
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: maxWidth);
        haloStroke.paint(canvas, glowOffset);
        haloStroke.dispose();

        final haloFill = TextPainter(
          text: TextSpan(
            text: text,
            style: baseStyle.copyWith(
              foreground: Paint()
                ..style = PaintingStyle.fill
                ..color = passColor
                ..maskFilter = MaskFilter.blur(
                  BlurStyle.normal,
                  pass.sigma * 0.85,
                ),
            ),
          ),
          textAlign: textAlign,
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: maxWidth);
        haloFill.paint(canvas, glowOffset);
        haloFill.dispose();
      }
    }

    // 2. 外描边
    if (element.textStrokeWidth > 0) {
      final strokePainter = TextPainter(
        text: TextSpan(
          text: text,
          style: baseStyle.copyWith(
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = element.textStrokeWidth * 2.0
              ..strokeJoin = StrokeJoin.round
              ..strokeCap = StrokeCap.round
              ..color = Color(element.textStrokeColorValue),
          ),
        ),
        textAlign: textAlign,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: maxWidth);
      strokePainter.paint(canvas, offset);
      strokePainter.dispose();
    }

    // 3. 主填充
    final fillPainter = TextPainter(
      text: TextSpan(
        text: text,
        style: baseStyle.copyWith(color: Color(element.textColorValue)),
      ),
      textAlign: textAlign,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: maxWidth);
    fillPainter.paint(canvas, offset);
    fillPainter.dispose();
  }

  static void _applySlantAndScaleX(
    Canvas canvas,
    Offset pivot,
    double slantDeg,
    double scaleX,
  ) {
    final needSlant = slantDeg.abs() > 0.01;
    final needScale = (scaleX - 1.0).abs() > 0.001;
    if (!needSlant && !needScale) return;
    canvas.translate(pivot.dx, pivot.dy);
    if (needSlant) {
      canvas.transform(
        Matrix4.skewX(-slantDeg.clamp(-30.0, 30.0) * math.pi / 180.0).storage,
      );
    }
    if (needScale) {
      canvas.scale(scaleX.clamp(0.5, 1.6), 1.0);
    }
    canvas.translate(-pivot.dx, -pivot.dy);
  }

  static void _paintHorizontalText(
    Canvas canvas,
    ComicElement element,
    Rect avail,
  ) {
    final scaleX = element.scaleX.clamp(0.5, 1.6);
    final baseStyle = TextStyle(
      fontFamily: element.fontFamily,
      fontSize: element.fontSize,
      height: element.lineHeight,
      fontWeight: element.resolvedFontWeight,
      fontStyle: element.italic ? FontStyle.italic : FontStyle.normal,
      letterSpacing: element.letterSpacing,
    );

    final effectiveMaxWidth = math.max(1.0, avail.width / scaleX);

    // 无颤音抖动时走高速整块排版，完整保留字偶距与连字
    if (element.jitterAmount <= 0.001) {
      final probe = TextPainter(
        text: TextSpan(text: element.text, style: baseStyle),
        textAlign: element.textAlign,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: effectiveMaxWidth);
      final probeW = probe.width;
      final probeH = probe.height;
      probe.dispose();

      final visualW = probeW * scaleX;
      final dy = avail.top + (avail.height - probeH) / 2.0;
      final visualDx = switch (element.textAlign) {
        TextAlign.left || TextAlign.start => avail.left,
        TextAlign.right || TextAlign.end => avail.right - visualW,
        _ => avail.left + (avail.width - visualW) / 2.0,
      };
      final pivot = Offset(visualDx + visualW / 2.0, dy + probeH / 2.0);
      final paintOrigin = Offset(
        pivot.dx - probeW / 2.0,
        dy,
      );

      canvas.save();
      _applySlantAndScaleX(canvas, pivot, element.slantDeg, scaleX);
      _paintStyledTextRun(
        canvas,
        text: element.text,
        baseStyle: baseStyle,
        element: element,
        textAlign: element.textAlign,
        offset: paintOrigin,
        maxWidth: effectiveMaxWidth,
      );
      canvas.restore();
      return;
    }

    // 启用颤音抖动时按行与字素逐字绘制，叠加确定性微位移与微旋转
    final jitter = element.jitterAmount.clamp(0.0, 12.0);
    final lineStep = element.fontSize * element.lineHeight;
    final paragraphs = element.text.replaceAll('\r\n', '\n').split('\n');
    final wrappedLines = <List<({String ch, double width, double height})>>[];

    for (final para in paragraphs) {
      final chars = Characters(para).toList();
      if (chars.isEmpty) {
        wrappedLines.add(const []);
        continue;
      }
      var currentLine = <({String ch, double width, double height})>[];
      var lineW = 0.0;
      for (final ch in chars) {
        final tp = TextPainter(
          text: TextSpan(text: ch, style: baseStyle),
          textDirection: TextDirection.ltr,
        )..layout();
        final adv = tp.width;
        final charH = tp.height;
        tp.dispose();
        if (currentLine.isNotEmpty && lineW + adv > effectiveMaxWidth) {
          wrappedLines.add(currentLine);
          currentLine = [(ch: ch, width: adv, height: charH)];
          lineW = adv;
        } else {
          currentLine.add((ch: ch, width: adv, height: charH));
          lineW += adv;
        }
      }
      if (currentLine.isNotEmpty) wrappedLines.add(currentLine);
    }

    final totalH = wrappedLines.length * lineStep;
    final startY = avail.top + (avail.height - totalH) / 2.0;
    final baseSeed = element.id.hashCode;
    var charCounter = 0;

    for (var lineIdx = 0; lineIdx < wrappedLines.length; lineIdx++) {
      final line = wrappedLines[lineIdx];
      final rawLineW = line.fold<double>(0.0, (sum, item) => sum + item.width);
      final visualLineW = rawLineW * scaleX;
      var cursorX = switch (element.textAlign) {
        TextAlign.left || TextAlign.start => avail.left,
        TextAlign.right || TextAlign.end => avail.right - visualLineW,
        _ => avail.left + (avail.width - visualLineW) / 2.0,
      };
      final lineCenterY = startY + lineIdx * lineStep + lineStep / 2.0;

      for (final item in line) {
        final cellW = item.width * scaleX;
        final cx = cursorX + cellW / 2.0;
        final cy = lineCenterY;
        final seed = baseSeed ^ (charCounter * 0x9E3779B1);
        final jx = _jitterHash(seed, 1) * jitter * 0.72;
        final jy = _jitterHash(seed, 2) * jitter * 0.72;
        final jRot = _jitterHash(seed, 3) * (jitter / 12.0) * 0.18;
        charCounter++;

        canvas.save();
        canvas.translate(cx + jx, cy + jy);
        canvas.rotate(jRot);
        if (element.slantDeg.abs() > 0.01) {
          canvas.transform(
            Matrix4.skewX(
              -element.slantDeg.clamp(-30.0, 30.0) * math.pi / 180.0,
            ).storage,
          );
        }
        if ((scaleX - 1.0).abs() > 0.001) {
          canvas.scale(scaleX, 1.0);
        }
        _paintStyledTextRun(
          canvas,
          text: item.ch,
          baseStyle: baseStyle,
          element: element,
          textAlign: TextAlign.center,
          offset: Offset(-item.width / 2.0, -item.height / 2.0),
        );
        canvas.restore();

        cursorX += cellW;
      }
    }
  }

  static void _paintVerticalText(
    Canvas canvas,
    ComicElement element,
    Rect avail,
  ) {
    final fontSize = element.fontSize;
    final scaleX = element.scaleX.clamp(0.5, 1.6);
    final rowStep = math.max(fontSize * 0.55, fontSize + element.letterSpacing);
    final colStep = math.max(
      fontSize * 0.65,
      fontSize * scaleX * element.lineHeight,
    );
    final capacity = math.max(1, (avail.height / rowStep).floor());

    // 按换行符与列容量分列，支持纵中横合并单元
    final columns = <List<({String text, bool isTateChuYoko})>>[];
    for (final paragraph in element.text.replaceAll('\r\n', '\n').split('\n')) {
      final units = _tokenizeVerticalParagraph(
        paragraph,
        tateChuYoko: element.tateChuYoko,
      );
      if (units.isEmpty) {
        columns.add(const []);
        continue;
      }
      for (var i = 0; i < units.length; i += capacity) {
        columns.add(units.sublist(i, math.min(i + capacity, units.length)));
      }
    }
    if (columns.isEmpty) return;

    final colVisualWidth = fontSize * scaleX;
    final totalWidth = (columns.length - 1) * colStep + colVisualWidth;
    final startRightX =
        avail.left + (avail.width + totalWidth) / 2.0 - colVisualWidth / 2.0;

    final baseStyle = TextStyle(
      fontFamily: element.fontFamily,
      fontSize: fontSize,
      height: 1.0,
      fontWeight: element.resolvedFontWeight,
      fontStyle: element.italic ? FontStyle.italic : FontStyle.normal,
    );

    final jitter = element.jitterAmount.clamp(0.0, 12.0);
    final baseSeed = element.id.hashCode;
    var unitCounter = 0;

    for (var colIdx = 0; colIdx < columns.length; colIdx++) {
      final units = columns[colIdx];
      final colCenterX = startRightX - colIdx * colStep;
      final colHeight = units.isEmpty
          ? 0.0
          : (units.length - 1) * rowStep + fontSize;
      final startY = switch (element.textAlign) {
        TextAlign.left || TextAlign.start => avail.top,
        TextAlign.right || TextAlign.end => avail.bottom - colHeight,
        _ => avail.top + (avail.height - colHeight) / 2.0,
      };

      for (var rowIdx = 0; rowIdx < units.length; rowIdx++) {
        final unit = units[rowIdx];
        final ch = unit.text;
        final cellCenter = Offset(
          colCenterX,
          startY + rowIdx * rowStep + fontSize / 2.0,
        );
        final shouldRotate =
            !unit.isTateChuYoko && _verticalRotateGlyphs.contains(ch);
        final isCornerPunct =
            !unit.isTateChuYoko && _verticalCornerPunctuation.contains(ch);

        final seed = baseSeed ^ (unitCounter * 0x9E3779B1);
        final jx = jitter > 0.001 ? _jitterHash(seed, 1) * jitter * 0.72 : 0.0;
        final jy = jitter > 0.001 ? _jitterHash(seed, 2) * jitter * 0.72 : 0.0;
        final jRot = jitter > 0.001
            ? _jitterHash(seed, 3) * (jitter / 12.0) * 0.18
            : 0.0;
        unitCounter++;

        final unitStyle = unit.isTateChuYoko
            ? baseStyle.copyWith(fontSize: fontSize * 0.86, letterSpacing: -0.5)
            : baseStyle;
        final probe = TextPainter(
          text: TextSpan(text: ch, style: unitStyle),
          textDirection: TextDirection.ltr,
        )..layout();
        final probeW = probe.width;
        final probeH = probe.height;
        probe.dispose();

        canvas.save();
        canvas.translate(cellCenter.dx + jx, cellCenter.dy + jy);
        if (jRot != 0.0) {
          canvas.rotate(jRot);
        }
        if (element.slantDeg.abs() > 0.01) {
          canvas.transform(
            Matrix4.skewX(
              -element.slantDeg.clamp(-30.0, 30.0) * math.pi / 180.0,
            ).storage,
          );
        }
        if (unit.isTateChuYoko) {
          // 纵中横在单格内端正横排，超宽时轻微压宽防撞列
          final fitX = probeW > fontSize * 0.96
              ? (fontSize * 0.96) / probeW
              : 1.0;
          canvas.scale(fitX * scaleX, 1.0);
        } else {
          if ((scaleX - 1.0).abs() > 0.001) {
            canvas.scale(scaleX, 1.0);
          }
          if (shouldRotate) {
            canvas.rotate(math.pi / 2.0);
          } else if (isCornerPunct) {
            canvas.translate(fontSize * 0.28, -fontSize * 0.28);
          }
        }
        _paintStyledTextRun(
          canvas,
          text: ch,
          baseStyle: unitStyle,
          element: element,
          textAlign: TextAlign.center,
          offset: Offset(-probeW / 2.0, -probeH / 2.0),
        );
        canvas.restore();
      }
    }
  }

  static void _paintStroke(
    Canvas canvas,
    ComicStroke stroke,
    Color eraserColor,
  ) {
    if (stroke.points.isEmpty || stroke.opacity <= 0) return;
    final color = (stroke.isEraser ? eraserColor : Color(stroke.colorValue))
        .withValues(alpha: stroke.opacity.clamp(0.0, 1.0));
    if (stroke.points.length == 1) {
      canvas.drawCircle(
        stroke.points.first,
        stroke.strokeWidth / 2.0,
        Paint()
          ..color = color
          ..style = PaintingStyle.fill
          ..isAntiAlias = true,
      );
      return;
    }

    final path = Path()..moveTo(stroke.points.first.dx, stroke.points.first.dy);
    for (var i = 1; i < stroke.points.length; i++) {
      path.lineTo(stroke.points[i].dx, stroke.points[i].dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke.strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..isAntiAlias = true,
    );
  }
}
