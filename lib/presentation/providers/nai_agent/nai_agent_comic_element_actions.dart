import 'dart:ui';

import '../../../core/comic/comic_geometry.dart';
import '../../../core/nai_agent/agent_tool.dart';
import '../../../core/utils/nai_resolution_adapter.dart';
import '../../../data/models/comic/comic_models.dart';
import '../../../data/services/comic/comic_font_repository.dart';
import 'nai_agent_comic_binding.dart';

/// `comic_element` 全量元素控制实现（21 种气泡预设/贝塞尔轮廓/尾巴、专业漫画排字/拟声词、157+ 贴纸）。
class NaiAgentComicElementActions {
  NaiAgentComicElementActions(this._host);

  final NaiAgentComicBinding _host;

  static const Set<String> _validBlendModes = {
    'srcOver',
    'multiply',
    'screen',
    'overlay',
    'darken',
    'lighten',
    'colorDodge',
    'colorBurn',
    'hardLight',
    'softLight',
    'difference',
    'exclusion',
    'plus',
    'modulate',
    'hue',
    'saturation',
    'color',
    'luminosity',
  };

  static const Set<String> _commonTransformKeys = {
    'name',
    'layer_id',
    'order',
    'x',
    'y',
    'width',
    'height',
    'center_x',
    'center_y',
    'rotation_deg',
    'skew_x_deg',
    'skew_y_deg',
    'flip_x',
    'flip_y',
    'opacity',
    'feather_px',
    'crop_mask',
  };

  static const Set<String> _typographyKeys = {
    'text',
    'text_preset_id',
    'font_family',
    'font_size',
    'font_weight',
    'bold',
    'italic',
    'slant_deg',
    'letter_spacing',
    'line_height',
    'scale_x',
    'text_align',
    'writing_mode',
    'text_color',
    'text_stroke_color',
    'text_stroke_width',
    'glow_enabled',
    'glow_color',
    'glow_blur_radius',
    'glow_offset_x',
    'glow_offset_y',
    'text_bg_color',
    'jitter_amount',
    'tate_chu_yoko',
  };

  static const Set<String> _bubbleKeys = {
    'bubble_preset',
    'fill_color',
    'has_fill',
    'stroke_color',
    'stroke_width',
    'show_speed_lines',
    'tail_tip',
    'tail_root_a',
    'tail_root_b',
    'custom_contours',
  };

  static const Set<String> _stickerKeys = {
    'sticker_id',
    'image_id',
    'path',
    'blend_mode',
    'tint_color',
    'tileable',
    'tile_scale',
  };

  ComicElement _requireElement(
    ComicPage page,
    String? elementId, {
    ComicElementKind? requireKind,
    bool requireTextCapable = false,
  }) {
    final id = elementId ?? _host.wsState.selectedElementId;
    if (id == null || id.isEmpty) {
      throw const NaiAgentToolError(
        'element_missing',
        'Provide element_id or select an element first',
      );
    }
    final el = page.elements.where((e) => e.id == id).firstOrNull;
    if (el == null) {
      throw NaiAgentToolError('element_missing', 'Element not found: $id');
    }
    if (requireKind != null && el.kind != requireKind) {
      throw NaiAgentToolError(
        'element_missing',
        'Element $id is "${el.kind.name}", expected "${requireKind.name}"',
      );
    }
    if (requireTextCapable &&
        el.kind != ComicElementKind.bubble &&
        el.kind != ComicElementKind.text) {
      throw NaiAgentToolError(
        'element_missing',
        'Element $id is "${el.kind.name}", expected bubble or text',
      );
    }
    return el;
  }

  ComicSpeechBubblePreset _parseBubblePreset(String raw) {
    for (final preset in ComicSpeechBubblePreset.values) {
      if (preset.id == raw || preset.name == raw) return preset;
    }
    throw NaiAgentToolError(
      'invalid_comic_args',
      'Unknown bubble_preset: $raw',
    );
  }

  ComicWritingMode _parseWritingMode(String raw) {
    if (raw == 'horizontal-tb' || raw == 'horizontalTb') {
      return ComicWritingMode.horizontalTb;
    }
    if (raw == 'vertical-rl' || raw == 'verticalRl') {
      return ComicWritingMode.verticalRl;
    }
    throw NaiAgentToolError(
      'invalid_comic_args',
      'writing_mode must be horizontal-tb or vertical-rl (got "$raw")',
    );
  }

  TextAlign _parseTextAlign(String raw) {
    final parsed = TextAlign.values.asNameMap()[raw];
    if (parsed == null) {
      throw NaiAgentToolError('invalid_comic_args', 'Invalid text_align: $raw');
    }
    return parsed;
  }

  BlendMode _parseBlendMode(String raw) {
    if (!_validBlendModes.contains(raw)) {
      throw NaiAgentToolError('invalid_comic_args', 'Invalid blend_mode: $raw');
    }
    return BlendMode.values.asNameMap()[raw] ?? BlendMode.srcOver;
  }

  List<List<BezierNode>> _parseContours(Object? raw) {
    if (raw is! List || raw.isEmpty || raw.length > 16) {
      throw const NaiAgentToolError(
        'invalid_comic_args',
        'custom_contours must be an array of 1..16 closed contour node arrays',
      );
    }
    final contours = <List<BezierNode>>[];
    for (final rawContour in raw) {
      if (rawContour is! List || rawContour.length < 3 || rawContour.length > 256) {
        throw const NaiAgentToolError(
          'invalid_comic_args',
          'Each bubble contour must have 3..256 BezierNode objects',
        );
      }
      final nodes = <BezierNode>[];
      for (final rawNode in rawContour) {
        if (rawNode is! Map) {
          throw const NaiAgentToolError(
            'invalid_comic_args',
            'Each BezierNode must be an object with {x, y}',
          );
        }
        final x = rawNode['x'];
        final y = rawNode['y'];
        if (x is! num || !x.isFinite || y is! num || !y.isFinite) {
          throw const NaiAgentToolError(
            'invalid_comic_args',
            'BezierNode x and y must be finite numbers',
          );
        }
        nodes.add(BezierNode.fromJson(Map<String, dynamic>.from(rawNode)));
      }
      contours.add(nodes);
    }
    return contours;
  }

  ComicElement _applyPresetToElement(
    ComicElement el,
    ComicTextStylePreset preset,
  ) {
    return el.copyWith(
      fontFamily: preset.fontFamily,
      fontSize: preset.fontSize,
      fontWeightValue: preset.fontWeightValue,
      italic: preset.italic,
      slantDeg: preset.slantDeg,
      writingMode: preset.writingMode,
      letterSpacing: preset.letterSpacing,
      lineHeight: preset.lineHeight,
      scaleX: preset.scaleX,
      textColorValue: preset.textColorValue,
      textStrokeColorValue: preset.strokeColorValue,
      textStrokeWidth: preset.strokeWidth,
      glowEnabled: preset.glowEnabled,
      glowColorValue: preset.glowColorValue,
      glowBlurRadius: preset.glowBlurRadius,
      glowOffsetX: preset.glowOffsetX,
      glowOffsetY: preset.glowOffsetY,
      textBgColorValue: preset.textBgColorValue,
      clearTextBgColor: preset.textBgColorValue == null,
      jitterAmount: preset.jitterAmount,
      tateChuYoko: preset.tateChuYoko,
    );
  }

  Future<ComicTextStylePreset?> _maybeLoadTextPreset(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    final presetId = _host.optionalString(params, 'text_preset_id');
    if (presetId == null) return null;
    await _host.fontNotifier.ensureLoaded();
    _host.checkAlive(token);
    final preset = _host.fontState.findPresetById(presetId);
    if (preset == null) {
      throw NaiAgentToolError(
        'preset_missing',
        'Text style preset not found: $presetId',
      );
    }
    return preset;
  }

  ComicElement _applyElementPatches(
    ComicElement cur,
    Map<String, dynamic> params, {
    ComicTextStylePreset? textPreset,
    ComicPage? page,
  }) {
    var next = textPreset != null ? _applyPresetToElement(cur, textPreset) : cur;

    final name = _host.optionalString(
      params,
      'name',
      maxLength: 120,
      allowEmpty: true,
    );
    final layerId = _host.optionalString(params, 'layer_id');
    if (layerId != null && page != null) {
      _host.requireEditableLayer(page, layerId);
    }
    final order = _host.optionalDouble(params, 'order');
    final w = _host.optionalDouble(params, 'width', min: 8, max: 16384);
    final h = _host.optionalDouble(params, 'height', min: 8, max: 16384);
    final effW = w ?? next.width;
    final effH = h ?? next.height;
    final cx = _host.optionalDouble(params, 'center_x');
    final cy = _host.optionalDouble(params, 'center_y');
    final x = _host.optionalDouble(params, 'x') ??
        (cx != null ? cx - effW / 2.0 : null);
    final y = _host.optionalDouble(params, 'y') ??
        (cy != null ? cy - effH / 2.0 : null);

    final rotDeg = _host.optionalDouble(params, 'rotation_deg');
    final skewX = _host.optionalDouble(params, 'skew_x_deg', min: -60, max: 60);
    final skewY = _host.optionalDouble(params, 'skew_y_deg', min: -60, max: 60);
    final flipX = _host.optionalBool(params, 'flip_x');
    final flipY = _host.optionalBool(params, 'flip_y');
    final opacity = _host.optionalDouble(params, 'opacity', min: 0, max: 1);
    final featherPx = _host.optionalDouble(params, 'feather_px', min: 0, max: 64);
    List<Offset>? cropMask;
    if (params.containsKey('crop_mask')) {
      final rawMask = params['crop_mask'];
      if (rawMask == null) {
        cropMask = ComicElement.fullMask;
      } else {
        final parsed = _host.parsePoints(
          rawMask,
          'crop_mask',
          minItems: 3,
          maxItems: 32,
        );
        for (final pt in parsed) {
          if (pt.dx < 0.0 || pt.dx > 1.0 || pt.dy < 0.0 || pt.dy > 1.0) {
            throw const NaiAgentToolError(
              'invalid_comic_args',
              'crop_mask coordinates must be within 0..1',
            );
          }
        }
        cropMask = parsed;
      }
    }

    // 气泡专属
    SpeechBubbleSpec? bubble = next.bubble;
    if (next.kind == ComicElementKind.bubble &&
        params.keys.any(_bubbleKeys.contains)) {
      var spec = bubble ?? const SpeechBubbleSpec();
      final presetRaw = _host.optionalString(params, 'bubble_preset');
      if (presetRaw != null) {
        spec = spec.copyWith(preset: _parseBubblePreset(presetRaw));
      }
      if (params.containsKey('fill_color')) {
        spec = spec.copyWith(
          fillColorValue: _host.parseColor(params['fill_color'])!,
        );
      }
      final hasFill = _host.optionalBool(params, 'has_fill');
      if (hasFill != null) spec = spec.copyWith(hasFill: hasFill);
      if (params.containsKey('stroke_color')) {
        spec = spec.copyWith(
          strokeColorValue: _host.parseColor(params['stroke_color'])!,
        );
      }
      final strokeW = _host.optionalDouble(
        params,
        'stroke_width',
        min: 0,
        max: 32,
      );
      if (strokeW != null) spec = spec.copyWith(strokeWidth: strokeW);
      if (params.containsKey('show_speed_lines')) {
        final rawSpeed = params['show_speed_lines'];
        if (rawSpeed == null) {
          spec = spec.copyWith(clearShowSpeedLines: true);
        } else if (rawSpeed is bool) {
          spec = spec.copyWith(showSpeedLines: rawSpeed);
        } else {
          throw const NaiAgentToolError(
            'invalid_comic_args',
            'show_speed_lines must be boolean or null',
          );
        }
      }
      if (params.containsKey('tail_tip')) {
        final pt = _host.parseOptionalPoint(params['tail_tip'], 'tail_tip');
        spec = spec.copyWith(tailTip: pt, clearTailTip: pt == null);
      }
      if (params.containsKey('tail_root_a')) {
        final pt = _host.parseOptionalPoint(
          params['tail_root_a'],
          'tail_root_a',
        );
        spec = spec.copyWith(tailRootA: pt, clearTailRootA: pt == null);
      }
      if (params.containsKey('tail_root_b')) {
        final pt = _host.parseOptionalPoint(
          params['tail_root_b'],
          'tail_root_b',
        );
        spec = spec.copyWith(tailRootB: pt, clearTailRootB: pt == null);
      }
      if (params.containsKey('custom_contours')) {
        final rawContours = params['custom_contours'];
        if (rawContours == null) {
          spec = spec.copyWith(clearCustomContours: true);
        } else {
          spec = spec.copyWith(customContours: _parseContours(rawContours));
        }
      }
      bubble = spec;
    }

    // 排字专属
    final text = _host.optionalString(
      params,
      'text',
      maxLength: 4000,
      allowEmpty: true,
    );
    final fontFamily = _host.optionalString(params, 'font_family');
    final fontSize = _host.optionalDouble(
      params,
      'font_size',
      min: 6,
      max: 400,
    );
    final fontWeight = _host.optionalInt(
      params,
      'font_weight',
      min: 100,
      max: 900,
    );
    final bold = _host.optionalBool(params, 'bold');
    final italic = _host.optionalBool(params, 'italic');
    final slantDeg = _host.optionalDouble(
      params,
      'slant_deg',
      min: -30,
      max: 30,
    );
    final letterSpacing = _host.optionalDouble(
      params,
      'letter_spacing',
      min: -20,
      max: 60,
    );
    final lineHeight = _host.optionalDouble(
      params,
      'line_height',
      min: 0.8,
      max: 3.0,
    );
    final scaleX = _host.optionalDouble(params, 'scale_x', min: 0.5, max: 1.6);
    final alignRaw = _host.optionalString(params, 'text_align');
    final textAlign = alignRaw == null ? null : _parseTextAlign(alignRaw);
    final wmRaw = _host.optionalString(params, 'writing_mode');
    final writingMode = wmRaw == null ? null : _parseWritingMode(wmRaw);
    final textColor = params.containsKey('text_color')
        ? _host.parseColor(params['text_color'])
        : null;
    final textStrokeColor = params.containsKey('text_stroke_color')
        ? _host.parseColor(params['text_stroke_color'])
        : null;
    final textStrokeWidth = _host.optionalDouble(
      params,
      'text_stroke_width',
      min: 0,
      max: 40,
    );
    final glowEnabled = _host.optionalBool(params, 'glow_enabled');
    final glowColor = params.containsKey('glow_color')
        ? _host.parseColor(params['glow_color'])
        : null;
    final glowBlur = _host.optionalDouble(
      params,
      'glow_blur_radius',
      min: 0,
      max: 64,
    );
    final glowOx = _host.optionalDouble(
      params,
      'glow_offset_x',
      min: -64,
      max: 64,
    );
    final glowOy = _host.optionalDouble(
      params,
      'glow_offset_y',
      min: -64,
      max: 64,
    );
    final hasTextBgKey = params.containsKey('text_bg_color');
    final textBgColor = hasTextBgKey
        ? _host.parseColor(params['text_bg_color'], allowNull: true)
        : null;
    final jitterAmount = _host.optionalDouble(
      params,
      'jitter_amount',
      min: 0,
      max: 12,
    );
    final tateChuYoko = _host.optionalBool(params, 'tate_chu_yoko');

    // 贴纸专属
    final blendRaw = _host.optionalString(params, 'blend_mode');
    final blendMode = blendRaw == null ? null : _parseBlendMode(blendRaw);
    final hasTintKey = params.containsKey('tint_color');
    final tintColor = hasTintKey
        ? _host.parseColor(params['tint_color'], allowNull: true)
        : null;
    final tileable = _host.optionalBool(params, 'tileable');
    final tileScale = _host.optionalDouble(
      params,
      'tile_scale',
      min: 0.1,
      max: 8.0,
    );

    next = next.copyWith(
      name: name ?? next.name,
      layerId: layerId ?? next.layerId,
      order: order ?? next.order,
      x: x ?? next.x,
      y: y ?? next.y,
      width: w ?? next.width,
      height: h ?? next.height,
      rotationDeg: rotDeg ?? next.rotationDeg,
      skewXDeg: skewX ?? next.skewXDeg,
      skewYDeg: skewY ?? next.skewYDeg,
      flipX: flipX ?? next.flipX,
      flipY: flipY ?? next.flipY,
      opacity: opacity ?? next.opacity,
      featherPx: featherPx ?? next.featherPx,
      cropMask: cropMask ?? next.cropMask,
      bubble: bubble,
      text: text ?? next.text,
      fontFamily: fontFamily ?? next.fontFamily,
      fontSize: fontSize ?? next.fontSize,
      fontWeightValue: fontWeight,
      bold: bold,
      italic: italic ?? next.italic,
      slantDeg: slantDeg ?? next.slantDeg,
      letterSpacing: letterSpacing ?? next.letterSpacing,
      lineHeight: lineHeight ?? next.lineHeight,
      scaleX: scaleX ?? next.scaleX,
      textAlign: textAlign ?? next.textAlign,
      writingMode: writingMode ?? next.writingMode,
      textColorValue: textColor ?? next.textColorValue,
      textStrokeColorValue: textStrokeColor ?? next.textStrokeColorValue,
      textStrokeWidth: textStrokeWidth ?? next.textStrokeWidth,
      glowEnabled: glowEnabled ?? next.glowEnabled,
      glowColorValue: glowColor ?? next.glowColorValue,
      glowBlurRadius: glowBlur ?? next.glowBlurRadius,
      glowOffsetX: glowOx ?? next.glowOffsetX,
      glowOffsetY: glowOy ?? next.glowOffsetY,
      textBgColorValue: textBgColor,
      clearTextBgColor: hasTextBgKey && textBgColor == null,
      jitterAmount: jitterAmount ?? next.jitterAmount,
      tateChuYoko: tateChuYoko ?? next.tateChuYoko,
      blendMode: blendMode ?? next.blendMode,
      tintColorValue: tintColor,
      clearTintColor: hasTintKey && tintColor == null,
      tileable: tileable ?? next.tileable,
      tileScale: tileScale ?? next.tileScale,
    );
    return next;
  }

  Future<Map<String, dynamic>> execute(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    await _host.ensureReady(token);
    final action = _host.requireAction(params);
    switch (action) {
      case 'list':
        _host.assertAllowedKeys(params, {'action', 'page_id', 'kind_filter'});
        final page = _host.resolveTargetPage(
          _host.optionalString(params, 'page_id'),
        );
        final kindRaw = _host.optionalString(params, 'kind_filter');
        ComicElementKind? filter;
        if (kindRaw != null) {
          filter = ComicElementKind.values.asNameMap()[kindRaw];
          if (filter == null) {
            throw NaiAgentToolError(
              'invalid_comic_args',
              'Invalid kind_filter: $kindRaw',
            );
          }
        }
        final items = filter == null
            ? page.elements
            : page.elements.where((e) => e.kind == filter).toList();
        return naiAgentTextResult({
          'ok': true,
          'page_id': page.id,
          'element_count': items.length,
          'elements': [for (final e in items) _host.serializeElement(e)],
        });
      case 'read':
        _host.assertAllowedKeys(params, {'action', 'page_id', 'element_id'});
        final page = _host.resolveTargetPage(
          _host.optionalString(params, 'page_id'),
        );
        final el = _requireElement(
          page,
          _host.optionalString(params, 'element_id'),
        );
        return naiAgentTextResult({
          'ok': true,
          'page_id': page.id,
          'element': _host.serializeElement(el),
        });
      case 'add_bubble':
        return _addBubble(params, token);
      case 'add_text':
        return _addText(params, token);
      case 'add_sticker':
        return _addSticker(params, token);
      case 'update':
        return _updateElement(params, token);
      case 'update_bubble_tail':
        return _updateBubbleTail(params, token);
      case 'update_bubble_contours':
        return _updateBubbleContours(params, token);
      case 'split_bubble_curve':
        return _splitBubbleCurve(params, token);
      case 'set_bubble_node':
        return _setBubbleNode(params, token);
      case 'reset_bubble_contours':
        return _resetBubbleContours(params, token);
      case 'apply_text_preset':
        return _applyTextPreset(params, token);
      case 'duplicate':
        return _duplicate(params, token);
      case 'reorder':
        return _reorder(params, token);
      case 'set_layer':
        return _setLayer(params, token);
      case 'delete_element':
        return _deleteElement(params, token);
      default:
        throw NaiAgentToolError(
          'invalid_comic_args',
          'Unsupported comic_element action: $action',
        );
    }
  }

  Future<Map<String, dynamic>> _addBubble(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      ..._commonTransformKeys,
      ..._bubbleKeys,
      ..._typographyKeys,
    });
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final layerId = _host.optionalString(params, 'layer_id');
    if (layerId != null) {
      _host.requireEditableLayer(page, layerId);
    }
    final presetRaw = _host.optionalString(params, 'bubble_preset') ?? 'speech';
    final preset = _parseBubblePreset(presetRaw);
    final textPreset = await _maybeLoadTextPreset(params, token);
    final cx = _host.optionalDouble(params, 'center_x');
    final cy = _host.optionalDouble(params, 'center_y');
    final text = _host.optionalString(
      params,
      'text',
      maxLength: 4000,
      allowEmpty: true,
    ) ?? '';
    final created = _host.wsNotifier.addSpeechBubble(
      preset,
      center: (cx != null && cy != null) ? Offset(cx, cy) : null,
      text: text,
      layerId: layerId,
    );
    if (created == null) {
      throw const NaiAgentToolError(
        'layer_locked',
        'Target dialogue layer is hidden or locked',
      );
    }
    _host.wsNotifier.updateElement(
      created.id,
      (cur) => _applyElementPatches(
        cur,
        params,
        textPreset: textPreset,
        page: page,
      ),
      coalesceUndo: true,
    );
    await _host.commitSaveIfNeeded(token);
    final updated = _requireElement(
      _host.resolveTargetPage(page.id),
      created.id,
    );
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'element': _host.serializeElement(updated),
    });
  }

  Future<Map<String, dynamic>> _addText(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      ..._commonTransformKeys,
      ..._typographyKeys,
    });
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final layerId = _host.optionalString(params, 'layer_id');
    if (layerId != null) {
      _host.requireEditableLayer(page, layerId);
    }
    final textPreset = await _maybeLoadTextPreset(params, token);
    final w = _host.optionalDouble(params, 'width', min: 24, max: 16384) ?? 240.0;
    final h = _host.optionalDouble(params, 'height', min: 24, max: 16384) ?? 120.0;
    final cx = _host.optionalDouble(params, 'center_x');
    final cy = _host.optionalDouble(params, 'center_y');
    final x = _host.optionalDouble(params, 'x') ??
        (cx != null ? cx - w / 2.0 : (page.width - w) / 2.0);
    final y = _host.optionalDouble(params, 'y') ??
        (cy != null ? cy - h / 2.0 : (page.height - h) / 2.0);
    final text = _host.optionalString(
      params,
      'text',
      maxLength: 4000,
      allowEmpty: true,
    ) ?? '输入文字';
    final wmRaw = _host.optionalString(params, 'writing_mode');
    final created = _host.wsNotifier.addTextElement(
      Rect.fromLTWH(x, y, w, h),
      text: text,
      writingMode: wmRaw == null ? null : _parseWritingMode(wmRaw),
      layerId: layerId,
    );
    if (created == null) {
      throw const NaiAgentToolError(
        'layer_locked',
        'Target dialogue layer is hidden or locked',
      );
    }
    _host.wsNotifier.updateElement(
      created.id,
      (cur) => _applyElementPatches(
        cur,
        params,
        textPreset: textPreset,
        page: page,
      ),
      coalesceUndo: true,
    );
    await _host.commitSaveIfNeeded(token);
    final updated = _requireElement(
      _host.resolveTargetPage(page.id),
      created.id,
    );
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'element': _host.serializeElement(updated),
    });
  }

  Future<Map<String, dynamic>> _addSticker(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      ..._commonTransformKeys,
      ..._stickerKeys,
    });
    _host.ensureNotDragging();
    final project = _host.requireProject();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final layerId = _host.optionalString(params, 'layer_id');
    if (layerId != null) {
      _host.requireEditableLayer(page, layerId);
    }

    final stickerId = _host.optionalString(params, 'sticker_id');
    final hasImageSource =
        params.containsKey('image_id') || params.containsKey('path');
    if ((stickerId == null) == !hasImageSource) {
      throw const NaiAgentToolError(
        'invalid_comic_args',
        'Provide either sticker_id OR image_id/path for add_sticker',
      );
    }

    String assetPath;
    bool isBuiltin;
    Size naturalSize;
    String defaultName;
    BlendMode defaultBlend = BlendMode.srcOver;
    bool defaultTileable = false;

    if (stickerId != null) {
      await _host.stickerNotifier.ensureLoaded();
      _host.checkAlive(token);
      final entry = _host.stickerState.findById(stickerId);
      if (entry == null) {
        throw NaiAgentToolError(
          'sticker_missing',
          'Sticker not found: $stickerId',
        );
      }
      assetPath = entry.assetPath;
      isBuiltin = entry.isBuiltin;
      naturalSize = Size(entry.width.toDouble(), entry.height.toDouble());
      defaultName = entry.nameZh.isNotEmpty ? entry.nameZh : entry.id;
      defaultBlend = entry.blendMode;
      defaultTileable = entry.tileable;
      await _host.stickerNotifier.recordRecentUse(entry.id);
      _host.checkAlive(token);
    } else {
      final img = await _host.loadImage({
        if (params.containsKey('image_id')) 'image_id': params['image_id'],
        if (params.containsKey('path')) 'path': params['path'],
      }, token);
      _host.checkAlive(token);
      final dims = NaiResolutionAdapter.readImageSize(img.bytes);
      final ext = _host.detectImageExtension(img.bytes);
      assetPath = await _host.projectRepo.saveProjectStickerBytes(
        project.id,
        img.bytes,
        extension: ext,
      );
      _host.checkAlive(token);
      _host.wsNotifier.bumpAssetRevision();
      isBuiltin = false;
      naturalSize = dims != null
          ? Size(dims.$1.toDouble(), dims.$2.toDouble())
          : const Size(256, 256);
      defaultName = '贴纸';
    }

    final cx = _host.optionalDouble(params, 'center_x');
    final cy = _host.optionalDouble(params, 'center_y');
    final blendRaw = _host.optionalString(params, 'blend_mode');
    final tintVal = params.containsKey('tint_color')
        ? _host.parseColor(params['tint_color'], allowNull: true)
        : null;
    final tileable = _host.optionalBool(params, 'tileable') ?? defaultTileable;

    final created = _host.wsNotifier.addStickerElement(
      assetPath: assetPath,
      isBuiltin: isBuiltin,
      naturalSize: naturalSize,
      stickerId: stickerId,
      name: _host.optionalString(params, 'name', maxLength: 120) ?? defaultName,
      center: (cx != null && cy != null) ? Offset(cx, cy) : null,
      blendMode: blendRaw == null ? defaultBlend : _parseBlendMode(blendRaw),
      tintColorValue: tintVal,
      tileable: tileable,
      layerId: layerId,
    );
    if (created == null) {
      throw const NaiAgentToolError(
        'layer_locked',
        'Target dialogue layer is hidden or locked',
      );
    }
    _host.wsNotifier.updateElement(
      created.id,
      (cur) => _applyElementPatches(cur, params, page: page),
      coalesceUndo: true,
    );
    await _host.commitSaveIfNeeded(token);
    final updated = _requireElement(
      _host.resolveTargetPage(page.id),
      created.id,
    );
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'element': _host.serializeElement(updated),
    });
  }

  Future<Map<String, dynamic>> _updateElement(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      'element_id',
      ..._commonTransformKeys,
      ..._bubbleKeys,
      ..._typographyKeys,
      ..._stickerKeys,
    });
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final el = _requireElement(page, _host.optionalString(params, 'element_id'));
    final textPreset = await _maybeLoadTextPreset(params, token);

    String? nextStickerId;
    String? nextStickerPath;
    bool? nextStickerBuiltin;
    final stickerId = _host.optionalString(params, 'sticker_id');
    if (stickerId != null) {
      await _host.stickerNotifier.ensureLoaded();
      _host.checkAlive(token);
      final entry = _host.stickerState.findById(stickerId);
      if (entry == null) {
        throw NaiAgentToolError(
          'sticker_missing',
          'Sticker not found: $stickerId',
        );
      }
      nextStickerId = entry.id;
      nextStickerPath = entry.assetPath;
      nextStickerBuiltin = entry.isBuiltin;
    }

    _host.wsNotifier.updateElement(
      el.id,
      (cur) {
        var next = _applyElementPatches(
          cur,
          params,
          textPreset: textPreset,
          page: page,
        );
        if (nextStickerPath != null) {
          next = next.copyWith(
            stickerId: nextStickerId,
            stickerAssetPath: nextStickerPath,
            stickerIsBuiltin: nextStickerBuiltin,
          );
        }
        return next;
      },
      coalesceUndo: false,
    );
    await _host.commitSaveIfNeeded(token);
    final updated = _requireElement(_host.resolveTargetPage(page.id), el.id);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'element': _host.serializeElement(updated),
    });
  }

  Future<Map<String, dynamic>> _updateBubbleTail(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      'element_id',
      'tail_tip',
      'tail_root_a',
      'tail_root_b',
    });
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final el = _requireElement(
      page,
      _host.optionalString(params, 'element_id'),
      requireKind: ComicElementKind.bubble,
    );
    final hasTip = params.containsKey('tail_tip');
    final hasRootA = params.containsKey('tail_root_a');
    final hasRootB = params.containsKey('tail_root_b');
    if (!hasTip && !hasRootA && !hasRootB) {
      throw const NaiAgentToolError(
        'invalid_comic_args',
        'Provide at least one of tail_tip, tail_root_a, or tail_root_b',
      );
    }
    final tip = hasTip
        ? _host.parseOptionalPoint(params['tail_tip'], 'tail_tip')
        : null;
    final rootA = hasRootA
        ? _host.parseOptionalPoint(params['tail_root_a'], 'tail_root_a')
        : null;
    final rootB = hasRootB
        ? _host.parseOptionalPoint(params['tail_root_b'], 'tail_root_b')
        : null;

    _host.wsNotifier.updateElement(el.id, (cur) {
      final spec = cur.bubble ?? const SpeechBubbleSpec();
      return cur.copyWith(
        bubble: spec.copyWith(
          tailTip: hasTip ? tip : spec.tailTip,
          clearTailTip: hasTip && tip == null,
          tailRootA: hasRootA ? rootA : spec.tailRootA,
          clearTailRootA: hasRootA && rootA == null,
          tailRootB: hasRootB ? rootB : spec.tailRootB,
          clearTailRootB: hasRootB && rootB == null,
        ),
      );
    }, coalesceUndo: false);
    await _host.commitSaveIfNeeded(token);
    final updated = _requireElement(_host.resolveTargetPage(page.id), el.id);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'element': _host.serializeElement(updated),
    });
  }

  Future<Map<String, dynamic>> _updateBubbleContours(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      'element_id',
      'custom_contours',
    });
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final el = _requireElement(
      page,
      _host.optionalString(params, 'element_id'),
      requireKind: ComicElementKind.bubble,
    );
    final contours = _parseContours(params['custom_contours']);
    _host.wsNotifier.updateElement(el.id, (cur) {
      final spec = cur.bubble ?? const SpeechBubbleSpec();
      return cur.copyWith(bubble: spec.copyWith(customContours: contours));
    }, coalesceUndo: false);
    await _host.commitSaveIfNeeded(token);
    final updated = _requireElement(_host.resolveTargetPage(page.id), el.id);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'element': _host.serializeElement(updated),
    });
  }

  Future<Map<String, dynamic>> _splitBubbleCurve(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      'element_id',
      'contour_index',
      'node_index',
    });
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final el = _requireElement(
      page,
      _host.optionalString(params, 'element_id'),
      requireKind: ComicElementKind.bubble,
    );
    final spec = el.bubble ?? const SpeechBubbleSpec();
    final contours = (spec.customContours ?? comicBalloonContours(spec.preset))
        .map((c) => List<BezierNode>.from(c))
        .toList();
    final ci = _host.optionalInt(
      params,
      'contour_index',
      min: 0,
      max: contours.length - 1,
    ) ?? 0;
    final ni = _host.optionalInt(
      params,
      'node_index',
      min: 0,
      max: contours[ci].length - 1,
    );
    if (ni == null) {
      throw const NaiAgentToolError(
        'invalid_comic_args',
        'Missing required node_index for split_bubble_curve',
      );
    }
    contours[ci] = splitComicBalloonCurve(contours[ci], ni);
    _host.wsNotifier.updateElement(
      el.id,
      (cur) => cur.copyWith(
        bubble: (cur.bubble ?? const SpeechBubbleSpec()).copyWith(
          customContours: contours,
        ),
      ),
      coalesceUndo: false,
    );
    await _host.commitSaveIfNeeded(token);
    final updated = _requireElement(_host.resolveTargetPage(page.id), el.id);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'element': _host.serializeElement(updated),
    });
  }

  Future<Map<String, dynamic>> _setBubbleNode(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      'element_id',
      'contour_index',
      'node_index',
      'handle',
      'x',
      'y',
      'target_x',
      'target_y',
      'separate',
    });
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final el = _requireElement(
      page,
      _host.optionalString(params, 'element_id'),
      requireKind: ComicElementKind.bubble,
    );
    final spec = el.bubble ?? const SpeechBubbleSpec();
    final contours = spec.customContours ?? comicBalloonContours(spec.preset);
    final ci = _host.optionalInt(
      params,
      'contour_index',
      min: 0,
      max: contours.length - 1,
    ) ?? 0;
    final ni = _host.optionalInt(
      params,
      'node_index',
      min: 0,
      max: contours[ci].length - 1,
    );
    if (ni == null) {
      throw const NaiAgentToolError(
        'invalid_comic_args',
        'Missing required node_index for set_bubble_node',
      );
    }
    final handle = _host.optionalString(params, 'handle') ?? 'anchor';
    if (!const {'anchor', 'in', 'out'}.contains(handle)) {
      throw NaiAgentToolError(
        'invalid_comic_args',
        'handle must be anchor, in, or out (got "$handle")',
      );
    }
    final x =
        _host.optionalDouble(params, 'x') ??
        _host.optionalDouble(params, 'target_x');
    final y =
        _host.optionalDouble(params, 'y') ??
        _host.optionalDouble(params, 'target_y');
    if (x == null || y == null) {
      throw const NaiAgentToolError(
        'invalid_comic_args',
        'Provide x/y (or target_x/target_y) for set_bubble_node',
      );
    }
    final separate = _host.optionalBool(params, 'separate') ?? false;
    final nextContours = moveComicBalloonPoint(
      contours,
      contourIndex: ci,
      nodeIndex: ni,
      handle: handle,
      position: Offset(x, y),
      separate: separate,
    );
    _host.wsNotifier.updateElement(
      el.id,
      (cur) => cur.copyWith(
        bubble: (cur.bubble ?? const SpeechBubbleSpec()).copyWith(
          customContours: nextContours,
        ),
      ),
      coalesceUndo: false,
    );
    await _host.commitSaveIfNeeded(token);
    final updated = _requireElement(_host.resolveTargetPage(page.id), el.id);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'element': _host.serializeElement(updated),
    });
  }

  Future<Map<String, dynamic>> _resetBubbleContours(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {'action', 'page_id', 'element_id'});
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final el = _requireElement(
      page,
      _host.optionalString(params, 'element_id'),
      requireKind: ComicElementKind.bubble,
    );
    _host.wsNotifier.updateElement(
      el.id,
      (cur) => cur.copyWith(
        bubble: (cur.bubble ?? const SpeechBubbleSpec()).copyWith(
          clearCustomContours: true,
          clearTailTip: true,
          clearTailRootA: true,
          clearTailRootB: true,
        ),
      ),
      coalesceUndo: false,
    );
    await _host.commitSaveIfNeeded(token);
    final updated = _requireElement(_host.resolveTargetPage(page.id), el.id);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'element': _host.serializeElement(updated),
    });
  }

  Future<Map<String, dynamic>> _applyTextPreset(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      'element_id',
      ..._typographyKeys,
    });
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final el = _requireElement(
      page,
      _host.optionalString(params, 'element_id'),
      requireTextCapable: true,
    );
    final presetId = _host.requireString(params, 'text_preset_id');
    await _host.fontNotifier.ensureLoaded();
    _host.checkAlive(token);
    final preset = _host.fontState.findPresetById(presetId);
    if (preset == null) {
      throw NaiAgentToolError(
        'preset_missing',
        'Text style preset not found: $presetId',
      );
    }
    _host.wsNotifier.updateElement(
      el.id,
      (cur) => _applyElementPatches(cur, params, textPreset: preset),
      coalesceUndo: false,
    );
    await _host.commitSaveIfNeeded(token);
    final updated = _requireElement(_host.resolveTargetPage(page.id), el.id);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'preset_id': preset.id,
      'element': _host.serializeElement(updated),
    });
  }

  Future<Map<String, dynamic>> _duplicate(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      'element_id',
      'dx',
      'dy',
    });
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final el = _requireElement(page, _host.optionalString(params, 'element_id'));
    final dx = _host.optionalDouble(params, 'dx') ?? 20.0;
    final dy = _host.optionalDouble(params, 'dy') ?? 20.0;
    final copy = _host.wsNotifier.duplicateElementById(
      el.id,
      delta: Offset(dx, dy),
    );
    if (copy == null) {
      throw NaiAgentToolError('element_missing', 'Element not found: ${el.id}');
    }
    await _host.commitSaveIfNeeded(token);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'element': _host.serializeElement(copy),
    });
  }

  Future<Map<String, dynamic>> _reorder(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      'element_id',
      'order',
      'delta',
    });
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final el = _requireElement(page, _host.optionalString(params, 'element_id'));
    final order = _host.optionalDouble(params, 'order');
    final delta = _host.optionalInt(params, 'delta');
    if (order == null && delta == null) {
      throw const NaiAgentToolError(
        'invalid_comic_args',
        'Provide order or delta for element reorder',
      );
    }
    _host.wsNotifier.setItemOrderInLayer(
      kind: 'element',
      id: el.id,
      order: order,
      delta: delta,
    );
    await _host.commitSaveIfNeeded(token);
    final updated = _requireElement(_host.resolveTargetPage(page.id), el.id);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'element': _host.serializeElement(updated),
    });
  }

  Future<Map<String, dynamic>> _setLayer(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      'element_id',
      'layer_id',
    });
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final el = _requireElement(page, _host.optionalString(params, 'element_id'));
    final layerId = _host.requireString(params, 'layer_id');
    _host.requireEditableLayer(page, layerId);
    _host.wsNotifier.moveItemToLayer(
      kind: 'element',
      id: el.id,
      targetLayerId: layerId,
    );
    await _host.commitSaveIfNeeded(token);
    final updated = _requireElement(_host.resolveTargetPage(page.id), el.id);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'element': _host.serializeElement(updated),
    });
  }

  Future<Map<String, dynamic>> _deleteElement(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {'action', 'page_id', 'element_id'});
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final el = _requireElement(page, _host.optionalString(params, 'element_id'));
    if (!_host.wsNotifier.deleteElement(el.id)) {
      throw NaiAgentToolError('element_missing', 'Element not found: ${el.id}');
    }
    await _host.commitSaveIfNeeded(token);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'deleted_element_id': el.id,
    });
  }
}
