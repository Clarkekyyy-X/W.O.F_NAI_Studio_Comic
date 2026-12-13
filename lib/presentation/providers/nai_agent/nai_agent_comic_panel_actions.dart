import 'dart:math' as math;
import 'dart:ui';

import 'package:uuid/uuid.dart';

import '../../../core/comic/comic_geometry.dart';
import '../../../core/comic/comic_resolution.dart';
import '../../../core/enums/precise_ref_type.dart';
import '../../../core/nai_agent/agent_tool.dart';
import '../../../core/utils/nai_resolution_adapter.dart';
import '../../../data/models/character/character_prompt.dart' as char_model;
import '../../../data/models/comic/comic_models.dart';
import '../../../data/models/prompt/prompt_preset_mode.dart';
import '../../../data/models/vibe/vibe_reference.dart';
import 'nai_agent_comic_binding.dart';

/// `comic_panel` 全量分镜格控制实现（几何、顶点/边、折线切割、图片构图、独立生图参数与私有参考图）。
class NaiAgentComicPanelActions {
  NaiAgentComicPanelActions(this._host);

  static const _uuid = Uuid();
  final NaiAgentComicBinding _host;

  ComicPanel _requirePanel(ComicPage page, String? panelId) {
    final id = panelId ?? _host.wsState.selectedPanelId;
    if (id == null || id.isEmpty) {
      throw const NaiAgentToolError(
        'panel_missing',
        'Provide panel_id or select a panel first',
      );
    }
    final panel = page.panels.where((p) => p.id == id).firstOrNull;
    if (panel == null) {
      throw NaiAgentToolError('panel_missing', 'Panel not found: $id');
    }
    return panel;
  }

  ComicPanelType _parsePanelType(String? raw, ComicPanelType fallback) {
    if (raw == null) return fallback;
    if (raw == 'normal') return ComicPanelType.normal;
    if (raw == 'overlay') return ComicPanelType.overlay;
    throw NaiAgentToolError(
      'invalid_comic_args',
      'panel_type must be normal or overlay (got "$raw")',
    );
  }

  ComicImageFit _parseFit(String? raw) {
    if (raw == null || raw == 'cover') return ComicImageFit.cover;
    if (raw == 'contain') return ComicImageFit.contain;
    throw NaiAgentToolError(
      'invalid_comic_args',
      'fit must be cover or contain (got "$raw")',
    );
  }

  Future<Map<String, dynamic>> execute(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    await _host.ensureReady(token);
    final action = _host.requireAction(params);
    switch (action) {
      case 'list':
        _host.assertAllowedKeys(params, {
          'action',
          'page_id',
          'include_gen_config',
        });
        final page = _host.resolveTargetPage(
          _host.optionalString(params, 'page_id'),
        );
        final includeGen =
            _host.optionalBool(params, 'include_gen_config') ?? false;
        return naiAgentTextResult({
          'ok': true,
          'page_id': page.id,
          'panel_count': page.panels.length,
          'panels': [
            for (final p in page.panels)
              _host.serializePanel(p, includeGenConfig: includeGen),
          ],
        });
      case 'read':
        _host.assertAllowedKeys(params, {'action', 'page_id', 'panel_id'});
        final page = _host.resolveTargetPage(
          _host.optionalString(params, 'page_id'),
        );
        final panel = _requirePanel(
          page,
          _host.optionalString(params, 'panel_id'),
        );
        return naiAgentTextResult({
          'ok': true,
          'page_id': page.id,
          'panel': _host.serializePanel(panel, includeGenConfig: true),
        });
      case 'recommend_resolution':
        _host.assertAllowedKeys(params, {
          'action',
          'page_id',
          'panel_id',
          'prefer_opus_free',
        });
        final page = _host.resolveTargetPage(
          _host.optionalString(params, 'page_id'),
        );
        final panel = _requirePanel(
          page,
          _host.optionalString(params, 'panel_id'),
        );
        final preferOpus =
            _host.optionalBool(params, 'prefer_opus_free') ?? true;
        final ip = panel.genConfig.imageParams;
        final rec = recommendPanelResolution(
          panelBounds(panel.points),
          model: ip.model,
          preferOpusFree: preferOpus,
          steps: ip.steps,
          smea: ip.smea,
          smeaDyn: ip.smeaDyn,
        );
        Map<String, dynamic> serOpt(ComicResolutionOption o) => {
          'tier': o.tier.name,
          'width': o.width,
          'height': o.height,
          'aspect_error': o.aspectError,
          'estimated_anlas': o.estimatedAnlas,
          'is_opus_free_eligible': o.isOpusFreeEligible,
          'label': o.label,
        };
        return naiAgentTextResult({
          'ok': true,
          'page_id': page.id,
          'panel_id': panel.id,
          'panel_aspect_ratio': rec.panelAspectRatio,
          'primary': serOpt(rec.primary),
          'options': [for (final o in rec.options) serOpt(o)],
        });
      case 'add_rect':
        return _addRect(params, token);
      case 'add_polygon':
        return _addPolygon(params, token);
      case 'update':
        return _update(params, token);
      case 'transform':
        return _transform(params, token);
      case 'set_vertex':
        return _setVertex(params, token);
      case 'offset_edge':
        return _offsetEdge(params, token);
      case 'split':
        return _split(params, token);
      case 'convert_type':
        return _convertType(params, token);
      case 'duplicate':
        return _duplicate(params, token);
      case 'reorder':
        return _reorder(params, token);
      case 'delete_panel':
        return _deletePanel(params, token);
      case 'set_image':
        return _setImage(params, token);
      case 'fit_image':
        return _fitImage(params, token);
      case 'transform_image':
        return _transformImage(params, token);
      case 'select_history_image':
        return _selectHistoryImage(params, token);
      case 'clear_image':
        return _clearImage(params, token);
      case 'update_gen_config':
        return _updateGenConfig(params, token);
      case 'set_ref_image':
        return _setRefImage(params, token);
      case 'add_vibe':
        return _addVibe(params, token);
      case 'remove_vibe':
        return _removeVibe(params, token);
      case 'add_precise_ref':
        return _addPreciseRef(params, token);
      case 'remove_precise_ref':
        return _removePreciseRef(params, token);
      case 'clear_refs':
        return _clearRefs(params, token);
      default:
        throw NaiAgentToolError(
          'invalid_comic_args',
          'Unsupported comic_panel action: $action',
        );
    }
  }

  Future<Map<String, dynamic>> _addRect(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      'x',
      'y',
      'width',
      'height',
      'panel_type',
      'name',
      'layer_id',
      'section',
      'border_width',
      'border_color',
    });
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final x = _host.requireDouble(params, 'x');
    final y = _host.requireDouble(params, 'y');
    final w = _host.requireDouble(params, 'width');
    final h = _host.requireDouble(params, 'height');
    if (w < 12 || h < 12) {
      throw const NaiAgentToolError(
        'invalid_geometry',
        'Panel width and height must be at least 12px',
      );
    }
    return _createPolygonPanel(
      page: page,
      points: rectPolygon(x, y, w, h),
      params: params,
      token: token,
    );
  }

  Future<Map<String, dynamic>> _addPolygon(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      'points',
      'panel_type',
      'name',
      'layer_id',
      'section',
      'border_width',
      'border_color',
    });
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final points = _host.parsePoints(
      params['points'],
      'points',
      minItems: 3,
      maxItems: 64,
    );
    return _createPolygonPanel(
      page: page,
      points: points,
      params: params,
      token: token,
    );
  }

  Future<Map<String, dynamic>> _createPolygonPanel({
    required ComicPage page,
    required List<Offset> points,
    required Map<String, dynamic> params,
    required NaiAgentCancellation token,
  }) async {
    if (!isUsablePolygon(points)) {
      throw const NaiAgentToolError(
        'invalid_geometry',
        'Polygon must have >=3 non-collinear non-self-intersecting points and >=12px size',
      );
    }
    final panelType = _parsePanelType(
      _host.optionalString(params, 'panel_type'),
      ComicPanelType.normal,
    );
    final isOverlay = panelType == ComicPanelType.overlay;
    final layerId = _host.optionalString(params, 'layer_id');
    if (layerId != null) {
      _host.requireEditableLayer(page, layerId);
    } else {
      final preferred = isOverlay
          ? ComicLayerKind.overlay
          : ComicLayerKind.panel;
      final active = page.layers
          .where((l) => l.id == _host.wsState.activeLayerId)
          .firstOrNull;
      final candidate = (active != null && active.kind == preferred)
          ? active
          : (page.layers.where((l) => l.kind == preferred).firstOrNull ??
                active ??
                page.layers.lastOrNull);
      if (candidate == null) {
        throw const NaiAgentToolError('layer_missing', 'No target layer found');
      }
      if (!candidate.visible || candidate.locked) {
        throw NaiAgentToolError(
          'layer_locked',
          'Target layer "${candidate.name}" is hidden or locked',
        );
      }
    }
    final section = _host.optionalInt(params, 'section', min: -1, max: 1);
    if (section != null && section >= 0) {
      _host.wsNotifier.setActiveSection(section);
    }
    final name = _host.optionalString(params, 'name', maxLength: 120);
    final borderWidth = _host.optionalDouble(
      params,
      'border_width',
      min: 0,
      max: 20,
    );
    final borderColor = params.containsKey('border_color')
        ? _host.parseColor(params['border_color'])
        : null;
    final created = _host.wsNotifier.addPolygonPanel(
      points,
      isOverlay: isOverlay,
      name: name,
      layerId: layerId,
      borderWidth: borderWidth,
      borderColorValue: borderColor,
    );
    if (created == null) {
      throw const NaiAgentToolError(
        'invalid_geometry',
        'Failed to create panel with provided geometry/layer',
      );
    }
    await _host.commitSaveIfNeeded(token);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'panel': _host.serializePanel(created),
    });
  }

  Future<Map<String, dynamic>> _update(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      'panel_id',
      'name',
      'points',
      'panel_type',
      'layer_id',
      'section',
      'order',
      'border_width',
      'border_color',
    });
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final panel = _requirePanel(page, _host.optionalString(params, 'panel_id'));
    final points = params.containsKey('points')
        ? _host.parsePoints(params['points'], 'points', minItems: 3, maxItems: 64)
        : null;
    if (points != null && !isUsablePolygon(points)) {
      throw const NaiAgentToolError(
        'invalid_geometry',
        'Updated polygon is invalid or self-intersecting',
      );
    }
    final layerId = _host.optionalString(params, 'layer_id');
    if (layerId != null) {
      _host.requireEditableLayer(page, layerId);
    }
    final name = _host.optionalString(
      params,
      'name',
      maxLength: 120,
      allowEmpty: true,
    );
    final panelTypeRaw = _host.optionalString(params, 'panel_type');
    final panelType = panelTypeRaw == null
        ? null
        : _parsePanelType(panelTypeRaw, panel.type);
    final section = _host.optionalInt(params, 'section', min: -1, max: 1);
    final order = _host.optionalDouble(params, 'order');
    final borderWidth = _host.optionalDouble(
      params,
      'border_width',
      min: 0,
      max: 20,
    );
    final borderColor = params.containsKey('border_color')
        ? _host.parseColor(params['border_color'])
        : null;

    final updated = _host.wsNotifier.updatePanel(
      panel.id,
      (cur) => cur.copyWith(
        name: name ?? cur.name,
        type: panelType ?? cur.type,
        layerId: layerId ?? cur.layerId,
        section: section ?? cur.section,
        order: order ?? cur.order,
        points: points ?? cur.points,
        clearInitialPoints: points != null,
        borderWidth: borderWidth ?? cur.borderWidth,
        borderColorValue: borderColor ?? cur.borderColorValue,
      ),
    );
    if (updated == null) {
      throw NaiAgentToolError('panel_missing', 'Panel not found: ${panel.id}');
    }
    await _host.commitSaveIfNeeded(token);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'panel': _host.serializePanel(updated),
    });
  }

  Future<Map<String, dynamic>> _transform(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      'panel_id',
      'dx',
      'dy',
      'rotation_deg',
    });
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final panel = _requirePanel(page, _host.optionalString(params, 'panel_id'));
    final dx = _host.optionalDouble(params, 'dx') ?? 0.0;
    final dy = _host.optionalDouble(params, 'dy') ?? 0.0;
    final rotDeg = _host.optionalDouble(params, 'rotation_deg') ?? 0.0;
    final bounds = sectionBounds(
      page,
      panel.type == ComicPanelType.overlay ? -1 : panel.section,
    );
    ComicPanel next;
    if (rotDeg != 0.0) {
      final rotated = rotatePanel(
        panel,
        rotDeg * math.pi / 180.0,
        Offset(dx, dy),
        bounds,
      );
      if (rotated == null) {
        throw const NaiAgentToolError(
          'invalid_geometry',
          'Rotated panel exceeds section bounds',
        );
      }
      next = rotated;
    } else {
      next = movePanel(panel, Offset(dx, dy), bounds);
    }
    final updated = _host.wsNotifier.updatePanel(panel.id, (_) => next)!;
    await _host.commitSaveIfNeeded(token);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'panel': _host.serializePanel(updated),
    });
  }

  Future<Map<String, dynamic>> _setVertex(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      'panel_id',
      'vertex_index',
      'target_x',
      'target_y',
    });
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final panel = _requirePanel(page, _host.optionalString(params, 'panel_id'));
    final idx = _host.optionalInt(
      params,
      'vertex_index',
      min: 0,
      max: panel.points.length - 1,
    );
    if (idx == null) {
      throw const NaiAgentToolError(
        'invalid_comic_args',
        'Missing required vertex_index',
      );
    }
    final tx = _host.requireDouble(params, 'target_x');
    final ty = _host.requireDouble(params, 'target_y');
    final bounds = sectionBounds(
      page,
      panel.type == ComicPanelType.overlay ? -1 : panel.section,
    );
    final moved = movePanelVertex(panel, idx, Offset(tx, ty), bounds);
    final clampedTarget = Offset(
      tx.clamp(bounds.left, bounds.right),
      ty.clamp(bounds.top, bounds.bottom),
    );
    if (moved.points[idx] != clampedTarget &&
        panel.points[idx] != clampedTarget) {
      throw NaiAgentToolError(
        'invalid_geometry',
        'Moving vertex to ($tx, $ty) produces an invalid/self-intersecting polygon',
      );
    }
    final updated = _host.wsNotifier.updatePanel(panel.id, (_) => moved)!;
    await _host.commitSaveIfNeeded(token);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'panel': _host.serializePanel(updated),
    });
  }

  Future<Map<String, dynamic>> _offsetEdge(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      'panel_id',
      'edge_index',
      'dx',
      'dy',
    });
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final panel = _requirePanel(page, _host.optionalString(params, 'panel_id'));
    final idx = _host.optionalInt(
      params,
      'edge_index',
      min: 0,
      max: panel.points.length - 1,
    );
    if (idx == null) {
      throw const NaiAgentToolError(
        'invalid_comic_args',
        'Missing required edge_index',
      );
    }
    final dx = _host.requireDouble(params, 'dx');
    final dy = _host.requireDouble(params, 'dy');
    final bounds = sectionBounds(
      page,
      panel.type == ComicPanelType.overlay ? -1 : panel.section,
    );
    final moved = movePanelEdge(panel, idx, Offset(dx, dy), bounds);
    final updated = _host.wsNotifier.updatePanel(panel.id, (_) => moved)!;
    await _host.commitSaveIfNeeded(token);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'panel': _host.serializePanel(updated),
    });
  }

  Future<Map<String, dynamic>> _split(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      'panel_id',
      'cut_path',
      'gutter',
    });
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final panel = _requirePanel(page, _host.optionalString(params, 'panel_id'));
    final cutPath = _host.parsePoints(
      params['cut_path'],
      'cut_path',
      minItems: 2,
      maxItems: 32,
    );
    final gutter = _host.optionalDouble(params, 'gutter', min: 0, max: 48);
    final prevGutter = _host.wsState.cutGutter;
    final prevIds = page.panels.map((p) => p.id).toSet();
    if (gutter != null) {
      _host.wsNotifier.setCutGutter(gutter);
    }
    final ok = _host.wsNotifier.splitPanel(panel.id, cutPath);
    if (gutter != null) {
      _host.wsNotifier.setCutGutter(prevGutter);
    }
    if (!ok) {
      throw const NaiAgentToolError(
        'invalid_geometry',
        'Split cut_path is invalid or produces panels smaller than minimum size',
      );
    }
    await _host.commitSaveIfNeeded(token);
    final updatedPage = _host.resolveTargetPage(page.id);
    final newPanels = updatedPage.panels
        .where((p) => !prevIds.contains(p.id))
        .toList();
    return naiAgentTextResult({
      'ok': true,
      'page_id': updatedPage.id,
      'split_panel_id': panel.id,
      'panels': [for (final p in newPanels) _host.serializePanel(p)],
    });
  }

  Future<Map<String, dynamic>> _convertType(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      'panel_id',
      'panel_type',
    });
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final panel = _requirePanel(page, _host.optionalString(params, 'panel_id'));
    final nextType = _parsePanelType(
      _host.requireString(params, 'panel_type'),
      panel.type,
    );
    if (nextType != panel.type) {
      _host.wsNotifier.convertPanelType(panel.id, nextType);
      final after = _host
          .resolveTargetPage(page.id)
          .panels
          .where((p) => p.id == panel.id)
          .firstOrNull;
      if (after == null || after.type != nextType) {
        throw const NaiAgentToolError(
          'invalid_geometry',
          'Panel geometry does not fit within section bounds for normal type',
        );
      }
      await _host.commitSaveIfNeeded(token);
    }
    final updated = _requirePanel(_host.resolveTargetPage(page.id), panel.id);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'panel': _host.serializePanel(updated),
    });
  }

  Future<Map<String, dynamic>> _duplicate(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      'panel_id',
      'dx',
      'dy',
    });
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final panel = _requirePanel(page, _host.optionalString(params, 'panel_id'));
    final dx = _host.optionalDouble(params, 'dx') ?? 20.0;
    final dy = _host.optionalDouble(params, 'dy') ?? 20.0;
    final copy = _host.wsNotifier.duplicatePanelById(
      panel.id,
      delta: Offset(dx, dy),
    );
    if (copy == null) {
      throw NaiAgentToolError('panel_missing', 'Panel not found: ${panel.id}');
    }
    await _host.commitSaveIfNeeded(token);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'panel': _host.serializePanel(copy),
    });
  }

  Future<Map<String, dynamic>> _reorder(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      'panel_id',
      'order',
      'delta',
    });
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final panel = _requirePanel(page, _host.optionalString(params, 'panel_id'));
    final order = _host.optionalDouble(params, 'order');
    final delta = _host.optionalInt(params, 'delta');
    if (order == null && delta == null) {
      throw const NaiAgentToolError(
        'invalid_comic_args',
        'Provide order or delta for panel reorder',
      );
    }
    _host.wsNotifier.setItemOrderInLayer(
      kind: 'panel',
      id: panel.id,
      order: order,
      delta: delta,
    );
    await _host.commitSaveIfNeeded(token);
    final updated = _requirePanel(_host.resolveTargetPage(page.id), panel.id);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'panel': _host.serializePanel(updated),
    });
  }

  Future<Map<String, dynamic>> _deletePanel(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {'action', 'page_id', 'panel_id'});
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final panel = _requirePanel(page, _host.optionalString(params, 'panel_id'));
    if (!_host.wsNotifier.deletePanel(panel.id)) {
      throw NaiAgentToolError('panel_missing', 'Panel not found: ${panel.id}');
    }
    await _host.commitSaveIfNeeded(token);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'deleted_panel_id': panel.id,
    });
  }

  Future<Map<String, dynamic>> _setImage(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      'panel_id',
      'image_id',
      'path',
      'fit',
      'image_offset_x',
      'image_offset_y',
      'image_scale',
      'image_rotation_deg',
    });
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final panel = _requirePanel(page, _host.optionalString(params, 'panel_id'));
    final fit = _parseFit(_host.optionalString(params, 'fit'));
    final img = await _host.loadImage({
      if (params.containsKey('image_id')) 'image_id': params['image_id'],
      if (params.containsKey('path')) 'path': params['path'],
    }, token);
    _host.checkAlive(token);
    final dims = NaiResolutionAdapter.readImageSize(img.bytes);
    if (dims == null || dims.$1 <= 0 || dims.$2 <= 0) {
      throw const NaiAgentToolError(
        'invalid_comic_args',
        'Loaded image bytes could not be decoded for dimensions',
      );
    }
    final ext = _host.detectImageExtension(img.bytes);
    final ok = await _host.wsNotifier.importImageToPanel(
      panel.id,
      img.bytes,
      naturalWidth: dims.$1,
      naturalHeight: dims.$2,
      extension: ext,
      fit: fit,
    );
    _host.checkAlive(token);
    if (!ok) {
      throw NaiAgentToolError(
        'panel_missing',
        'Failed to bind image to panel: ${panel.id}',
      );
    }
    final ox = _host.optionalDouble(params, 'image_offset_x');
    final oy = _host.optionalDouble(params, 'image_offset_y');
    final scale = _host.optionalDouble(params, 'image_scale', min: 0.05, max: 20);
    final rot = _host.optionalDouble(
      params,
      'image_rotation_deg',
      min: -360,
      max: 360,
    );
    if (ox != null || oy != null || scale != null || rot != null) {
      final cur = _requirePanel(_host.resolveTargetPage(page.id), panel.id);
      _host.wsNotifier.updatePanelImageTransform(
        panel.id,
        offset: (ox != null || oy != null)
            ? Offset(ox ?? cur.imageOffset.dx, oy ?? cur.imageOffset.dy)
            : null,
        scale: scale,
        rotationDeg: rot,
      );
      await _host.commitSaveIfNeeded(token);
    }
    final updated = _requirePanel(_host.resolveTargetPage(page.id), panel.id);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'panel': _host.serializePanel(updated),
    });
  }

  Future<Map<String, dynamic>> _fitImage(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {'action', 'page_id', 'panel_id', 'fit'});
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final panel = _requirePanel(page, _host.optionalString(params, 'panel_id'));
    final natSize = panel.imageNaturalSize;
    if (!panel.hasImage || natSize == null) {
      throw const NaiAgentToolError(
        'invalid_comic_args',
        'Panel does not have a bound image to fit',
      );
    }
    final fit = _parseFit(_host.optionalString(params, 'fit'));
    final placement = fitPanelImage(panel.points, natSize, fit: fit);
    _host.wsNotifier.updatePanelImageTransform(
      panel.id,
      offset: placement.offset,
      scale: placement.scale,
      rotationDeg: 0.0,
    );
    await _host.commitSaveIfNeeded(token);
    final updated = _requirePanel(_host.resolveTargetPage(page.id), panel.id);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'panel': _host.serializePanel(updated),
    });
  }

  Future<Map<String, dynamic>> _transformImage(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      'panel_id',
      'image_offset_x',
      'image_offset_y',
      'image_scale',
      'image_rotation_deg',
    });
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final panel = _requirePanel(page, _host.optionalString(params, 'panel_id'));
    if (!panel.hasImage) {
      throw const NaiAgentToolError(
        'invalid_comic_args',
        'Panel does not have a bound image',
      );
    }
    final ox = _host.optionalDouble(params, 'image_offset_x');
    final oy = _host.optionalDouble(params, 'image_offset_y');
    final scale = _host.optionalDouble(params, 'image_scale', min: 0.05, max: 20);
    final rot = _host.optionalDouble(
      params,
      'image_rotation_deg',
      min: -360,
      max: 360,
    );
    if (ox == null && oy == null && scale == null && rot == null) {
      throw const NaiAgentToolError(
        'invalid_comic_args',
        'Provide image_offset_x/y, image_scale, or image_rotation_deg',
      );
    }
    _host.wsNotifier.updatePanelImageTransform(
      panel.id,
      offset: (ox != null || oy != null)
          ? Offset(ox ?? panel.imageOffset.dx, oy ?? panel.imageOffset.dy)
          : null,
      scale: scale,
      rotationDeg: rot,
    );
    await _host.commitSaveIfNeeded(token);
    final updated = _requirePanel(_host.resolveTargetPage(page.id), panel.id);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'panel': _host.serializePanel(updated),
    });
  }

  Future<Map<String, dynamic>> _selectHistoryImage(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      'panel_id',
      'history_path',
      'fit',
    });
    _host.ensureNotDragging();
    final project = _host.requireProject();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final panel = _requirePanel(page, _host.optionalString(params, 'panel_id'));
    final historyPath = _host.requireString(params, 'history_path');
    if (!panel.imageHistoryPaths.contains(historyPath)) {
      throw NaiAgentToolError(
        'invalid_comic_args',
        'history_path "$historyPath" is not in panel image history',
      );
    }
    final bytes = await _host.projectRepo.readAssetBytes(
      project.id,
      historyPath,
    );
    _host.checkAlive(token);
    if (bytes == null || bytes.isEmpty) {
      throw NaiAgentToolError(
        'invalid_comic_args',
        'History image asset is missing on disk: $historyPath',
      );
    }
    final dims = NaiResolutionAdapter.readImageSize(bytes);
    if (dims == null) {
      throw const NaiAgentToolError(
        'invalid_comic_args',
        'History image dimensions could not be decoded',
      );
    }
    _host.wsNotifier.selectPanelHistoryImage(
      panel.id,
      historyPath,
      naturalWidth: dims.$1,
      naturalHeight: dims.$2,
      fit: _parseFit(_host.optionalString(params, 'fit')),
    );
    await _host.commitSaveIfNeeded(token);
    final updated = _requirePanel(_host.resolveTargetPage(page.id), panel.id);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'panel': _host.serializePanel(updated),
    });
  }

  Future<Map<String, dynamic>> _clearImage(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {'action', 'page_id', 'panel_id'});
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final panel = _requirePanel(page, _host.optionalString(params, 'panel_id'));
    _host.wsNotifier.clearPanelImage(panel.id);
    await _host.commitSaveIfNeeded(token);
    final updated = _requirePanel(_host.resolveTargetPage(page.id), panel.id);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'panel': _host.serializePanel(updated),
    });
  }

  Future<Map<String, dynamic>> _updateGenConfig(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      'panel_id',
      'gen_config',
    });
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final panel = _requirePanel(page, _host.optionalString(params, 'panel_id'));
    final rawCfg = params['gen_config'];
    if (rawCfg is! Map) {
      throw const NaiAgentToolError(
        'invalid_comic_args',
        'gen_config must be an object',
      );
    }
    final cfgMap = Map<String, dynamic>.from(rawCfg);
    const allowedGenKeys = {
      'prompt',
      'negative_prompt',
      'model',
      'width',
      'height',
      'steps',
      'cfg_scale',
      'sampler',
      'noise_schedule',
      'cfg_rescale',
      'seed',
      'smea',
      'smea_auto',
      'smea_dyn',
      'variety_plus',
      'uc_preset',
      'quality_toggle',
      'strength',
      'noise',
      'quality_preset_mode',
      'uc_preset_mode',
      'img2img_enabled',
      'batch_count',
      'global_ai_choice',
      'characters',
    };
    for (final k in cfgMap.keys) {
      if (!allowedGenKeys.contains(k)) {
        throw NaiAgentToolError(
          'invalid_comic_args',
          'Unsupported gen_config field: $k',
        );
      }
    }

    PromptPresetMode? parsePresetMode(String key) {
      final raw = _host.optionalString(cfgMap, key);
      if (raw == null) return null;
      final parsed = PromptPresetMode.values.asNameMap()[raw];
      if (parsed == null) {
        throw NaiAgentToolError('invalid_comic_args', 'Invalid $key: $raw');
      }
      return parsed;
    }

    final prompt = _host.optionalString(cfgMap, 'prompt', allowEmpty: true);
    final negPrompt = _host.optionalString(
      cfgMap,
      'negative_prompt',
      allowEmpty: true,
    );
    final model = _host.optionalString(cfgMap, 'model');
    final width = _host.optionalInt(cfgMap, 'width', min: 64, max: 4096);
    final height = _host.optionalInt(cfgMap, 'height', min: 64, max: 4096);
    final steps = _host.optionalInt(cfgMap, 'steps', min: 1, max: 50);
    final cfgScale = _host.optionalDouble(cfgMap, 'cfg_scale', min: 0, max: 20);
    final sampler = _host.optionalString(cfgMap, 'sampler');
    final noiseSchedule = _host.optionalString(cfgMap, 'noise_schedule');
    final cfgRescale = _host.optionalDouble(
      cfgMap,
      'cfg_rescale',
      min: 0,
      max: 1,
    );
    final seed = _host.optionalInt(cfgMap, 'seed', min: -1, max: 4294967295);
    final smea = _host.optionalBool(cfgMap, 'smea');
    final smeaAuto = _host.optionalBool(cfgMap, 'smea_auto');
    final smeaDyn = _host.optionalBool(cfgMap, 'smea_dyn');
    final varietyPlus = _host.optionalBool(cfgMap, 'variety_plus');
    final ucPreset = _host.optionalInt(cfgMap, 'uc_preset', min: 0, max: 10);
    final qualityToggle = _host.optionalBool(cfgMap, 'quality_toggle');
    final strength = _host.optionalDouble(cfgMap, 'strength', min: 0, max: 1);
    final noise = _host.optionalDouble(cfgMap, 'noise', min: 0, max: 1);
    final qualityMode = parsePresetMode('quality_preset_mode');
    final ucMode = parsePresetMode('uc_preset_mode');
    final img2imgEnabled = _host.optionalBool(cfgMap, 'img2img_enabled');
    final batchCount = _host.optionalInt(cfgMap, 'batch_count', min: 1, max: 8);
    final globalAiChoice = _host.optionalBool(cfgMap, 'global_ai_choice');

    List<char_model.CharacterPrompt>? parsedChars;
    if (cfgMap.containsKey('characters')) {
      final rawChars = cfgMap['characters'];
      if (rawChars is! List || rawChars.length > 6) {
        throw const NaiAgentToolError(
          'invalid_comic_args',
          'characters must be an array of at most 6 character objects',
        );
      }
      parsedChars = <char_model.CharacterPrompt>[];
      for (final item in rawChars) {
        if (item is! Map) {
          throw const NaiAgentToolError(
            'invalid_comic_args',
            'Each character entry must be an object',
          );
        }
        final cm = Map<String, dynamic>.from(item);
        final cid = _host.optionalString(cm, 'id') ?? _uuid.v4();
        final cname =
            _host.optionalString(cm, 'name', allowEmpty: true) ?? '';
        final genderRaw = _host.optionalString(cm, 'gender') ?? 'female';
        final gender =
            char_model.CharacterGender.values.asNameMap()[genderRaw];
        if (gender == null) {
          throw NaiAgentToolError(
            'invalid_comic_args',
            'Invalid character gender: $genderRaw',
          );
        }
        final cPrompt =
            _host.optionalString(cm, 'prompt', allowEmpty: true) ?? '';
        final cNeg =
            _host.optionalString(cm, 'negative_prompt', allowEmpty: true) ?? '';
        final cEnabled = _host.optionalBool(cm, 'enabled') ?? true;
        final posModeRaw =
            _host.optionalString(cm, 'position_mode') ?? 'aiChoice';
        final posMode =
            char_model.CharacterPositionMode.values.asNameMap()[posModeRaw];
        if (posMode == null) {
          throw NaiAgentToolError(
            'invalid_comic_args',
            'Invalid position_mode: $posModeRaw',
          );
        }
        final cx = _host.optionalDouble(cm, 'x', min: 0, max: 1);
        final cy = _host.optionalDouble(cm, 'y', min: 0, max: 1);
        final customPos = (cx != null || cy != null)
            ? char_model.CharacterPosition(
                mode: char_model.CharacterPositionMode.custom,
                column: cx ?? 0.5,
                row: cy ?? 0.5,
              )
            : null;
        parsedChars.add(
          char_model.CharacterPrompt(
            id: cid,
            name: cname,
            nameIsCustom: cname.trim().isNotEmpty,
            gender: gender,
            prompt: cPrompt,
            negativePrompt: cNeg,
            enabled: cEnabled,
            positionMode: customPos != null
                ? char_model.CharacterPositionMode.custom
                : posMode,
            customPosition: customPos,
          ),
        );
      }
    }

    _host.wsNotifier.updatePanelGenConfig(panel.id, (cur) {
      final nextIp = cur.imageParams.copyWith(
        prompt: prompt ?? cur.imageParams.prompt,
        negativePrompt: negPrompt ?? cur.imageParams.negativePrompt,
        model: model ?? cur.imageParams.model,
        width: width ?? cur.imageParams.width,
        height: height ?? cur.imageParams.height,
        steps: steps ?? cur.imageParams.steps,
        scale: cfgScale ?? cur.imageParams.scale,
        sampler: sampler ?? cur.imageParams.sampler,
        noiseSchedule: noiseSchedule ?? cur.imageParams.noiseSchedule,
        cfgRescale: cfgRescale ?? cur.imageParams.cfgRescale,
        seed: seed ?? cur.imageParams.seed,
        smea: smea ?? cur.imageParams.smea,
        smeaAuto: smeaAuto ?? cur.imageParams.smeaAuto,
        smeaDyn: smeaDyn ?? cur.imageParams.smeaDyn,
        varietyPlus: varietyPlus ?? cur.imageParams.varietyPlus,
        ucPreset: ucPreset ?? cur.imageParams.ucPreset,
        qualityToggle: qualityToggle ?? cur.imageParams.qualityToggle,
        strength: strength ?? cur.imageParams.strength,
        noise: noise ?? cur.imageParams.noise,
      );
      final nextCharCfg = cur.characterConfig.copyWith(
        globalAiChoice: globalAiChoice ?? cur.characterConfig.globalAiChoice,
        characters: parsedChars ?? cur.characterConfig.characters,
      );
      return cur.copyWith(
        imageParams: nextIp,
        characterConfig: nextCharCfg,
        qualityPresetMode: qualityMode ?? cur.qualityPresetMode,
        ucPresetMode: ucMode ?? cur.ucPresetMode,
        img2imgEnabled: img2imgEnabled ?? cur.img2imgEnabled,
        batchCount: batchCount ?? cur.batchCount,
        clearPromptPillJson: prompt != null,
        clearNegativePillJson: negPrompt != null,
      );
    }, pageId: page.id);
    await _host.commitSaveIfNeeded(token);
    final updated = _requirePanel(_host.resolveTargetPage(page.id), panel.id);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'panel': _host.serializePanel(updated, includeGenConfig: true),
    });
  }

  Future<Map<String, dynamic>> _setRefImage(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      'panel_id',
      'ref_slot',
      'image_id',
      'path',
      'clear',
    });
    _host.ensureNotDragging();
    final project = _host.requireProject();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final panel = _requirePanel(page, _host.optionalString(params, 'panel_id'));
    final slot = _host.requireString(params, 'ref_slot');
    if (slot != 'source' && slot != 'mask') {
      throw const NaiAgentToolError(
        'invalid_comic_args',
        'ref_slot must be source or mask',
      );
    }
    if (_host.optionalBool(params, 'clear') == true) {
      _host.wsNotifier.updatePanelGenConfig(
        panel.id,
        (cur) => slot == 'source'
            ? cur.copyWith(clearSourceImagePath: true, img2imgEnabled: false)
            : cur.copyWith(clearMaskImagePath: true),
        pageId: page.id,
      );
    } else {
      final img = await _host.loadImage({
        if (params.containsKey('image_id')) 'image_id': params['image_id'],
        if (params.containsKey('path')) 'path': params['path'],
      }, token);
      _host.checkAlive(token);
      final rel = await _host.projectRepo.saveRefImageBytes(
        project.id,
        img.bytes,
        extension: _host.detectImageExtension(img.bytes),
        prefix: slot,
      );
      _host.checkAlive(token);
      _host.wsNotifier.updatePanelGenConfig(
        panel.id,
        (cur) => slot == 'source'
            ? cur.copyWith(sourceImagePath: rel, img2imgEnabled: true)
            : cur.copyWith(maskImagePath: rel),
        pageId: page.id,
      );
    }
    await _host.commitSaveIfNeeded(token);
    final updated = _requirePanel(_host.resolveTargetPage(page.id), panel.id);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'panel': _host.serializePanel(updated, includeGenConfig: true),
    });
  }

  Future<Map<String, dynamic>> _addVibe(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      'panel_id',
      'image_id',
      'path',
      'vibe_encoding',
      'strength',
      'info_extracted',
      'enabled',
      'display_name',
    });
    _host.ensureNotDragging();
    final project = _host.requireProject();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final panel = _requirePanel(page, _host.optionalString(params, 'panel_id'));
    final encoding = _host.optionalString(params, 'vibe_encoding') ?? '';
    String? rawImagePath;
    if (params.containsKey('image_id') || params.containsKey('path')) {
      final img = await _host.loadImage({
        if (params.containsKey('image_id')) 'image_id': params['image_id'],
        if (params.containsKey('path')) 'path': params['path'],
      }, token);
      _host.checkAlive(token);
      rawImagePath = await _host.projectRepo.saveRefImageBytes(
        project.id,
        img.bytes,
        extension: _host.detectImageExtension(img.bytes),
        prefix: 'vibe',
      );
      _host.checkAlive(token);
    } else if (encoding.isEmpty) {
      throw const NaiAgentToolError(
        'invalid_comic_args',
        'Provide image_id/path or vibe_encoding for add_vibe',
      );
    }
    final strength =
        _host.optionalDouble(params, 'strength', min: 0, max: 10) ?? 0.6;
    final infoExtracted =
        _host.optionalDouble(params, 'info_extracted', min: 0.01, max: 1.0) ??
        0.7;
    final enabled = _host.optionalBool(params, 'enabled') ?? true;
    final displayName =
        _host.optionalString(params, 'display_name') ?? 'Vibe Reference';
    final entry = ComicVibeRefEntry(
      reference: VibeReference(
        displayName: displayName,
        vibeEncoding: encoding,
        strength: strength,
        infoExtracted: infoExtracted,
        enabled: enabled,
        sourceType: encoding.isNotEmpty
            ? VibeSourceType.naiv4vibe
            : VibeSourceType.rawImage,
      ),
      rawImagePath: rawImagePath,
    );
    _host.wsNotifier.updatePanelGenConfig(
      panel.id,
      (cur) => cur.copyWith(vibeReferences: [...cur.vibeReferences, entry]),
      pageId: page.id,
    );
    await _host.commitSaveIfNeeded(token);
    final updated = _requirePanel(_host.resolveTargetPage(page.id), panel.id);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'panel': _host.serializePanel(updated, includeGenConfig: true),
    });
  }

  Future<Map<String, dynamic>> _removeVibe(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      'panel_id',
      'ref_index',
    });
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final panel = _requirePanel(page, _host.optionalString(params, 'panel_id'));
    final list = panel.genConfig.vibeReferences;
    final idx = _host.optionalInt(
      params,
      'ref_index',
      min: 0,
      max: list.isEmpty ? 0 : list.length - 1,
    );
    if (idx == null || list.isEmpty) {
      throw const NaiAgentToolError(
        'invalid_comic_args',
        'Invalid or out-of-range ref_index for remove_vibe',
      );
    }
    final next = [...list]..removeAt(idx);
    _host.wsNotifier.updatePanelGenConfig(
      panel.id,
      (cur) => cur.copyWith(vibeReferences: next),
      pageId: page.id,
    );
    await _host.commitSaveIfNeeded(token);
    final updated = _requirePanel(_host.resolveTargetPage(page.id), panel.id);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'panel': _host.serializePanel(updated, includeGenConfig: true),
    });
  }

  Future<Map<String, dynamic>> _addPreciseRef(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      'panel_id',
      'image_id',
      'path',
      'ref_type',
      'prefer_same_outfit',
      'strength',
      'fidelity',
      'enabled',
      'display_name',
    });
    _host.ensureNotDragging();
    final project = _host.requireProject();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final panel = _requirePanel(page, _host.optionalString(params, 'panel_id'));
    final img = await _host.loadImage({
      if (params.containsKey('image_id')) 'image_id': params['image_id'],
      if (params.containsKey('path')) 'path': params['path'],
    }, token);
    _host.checkAlive(token);
    final rel = await _host.projectRepo.saveRefImageBytes(
      project.id,
      img.bytes,
      extension: _host.detectImageExtension(img.bytes),
      prefix: 'pr',
    );
    _host.checkAlive(token);
    final refTypeRaw =
        _host.optionalString(params, 'ref_type') ?? 'characterAndStyle';
    final refType = PreciseRefType.values.asNameMap()[refTypeRaw];
    if (refType == null) {
      throw NaiAgentToolError(
        'invalid_comic_args',
        'Invalid ref_type: $refTypeRaw',
      );
    }
    final entry = ComicPreciseRefEntry(
      id: _uuid.v4(),
      imagePath: rel,
      type: refType,
      preferSameOutfit: _host.optionalBool(params, 'prefer_same_outfit'),
      strength: _host.optionalDouble(params, 'strength', min: 0, max: 10) ?? 1.0,
      fidelity: _host.optionalDouble(params, 'fidelity', min: 0, max: 10) ?? 1.0,
      enabled: _host.optionalBool(params, 'enabled') ?? true,
      displayName: _host.optionalString(params, 'display_name') ?? '',
    );
    _host.wsNotifier.updatePanelGenConfig(
      panel.id,
      (cur) => cur.copyWith(
        preciseReferences: [...cur.preciseReferences, entry],
      ),
      pageId: page.id,
    );
    await _host.commitSaveIfNeeded(token);
    final updated = _requirePanel(_host.resolveTargetPage(page.id), panel.id);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'ref_id': entry.id,
      'panel': _host.serializePanel(updated, includeGenConfig: true),
    });
  }

  Future<Map<String, dynamic>> _removePreciseRef(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      'panel_id',
      'ref_id',
      'ref_index',
    });
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final panel = _requirePanel(page, _host.optionalString(params, 'panel_id'));
    final list = panel.genConfig.preciseReferences;
    final refId = _host.optionalString(params, 'ref_id');
    final refIdx = _host.optionalInt(params, 'ref_index', min: 0);
    if (refId == null && refIdx == null) {
      throw const NaiAgentToolError(
        'invalid_comic_args',
        'Provide ref_id or ref_index for remove_precise_ref',
      );
    }
    final next = [...list];
    if (refId != null) {
      final before = next.length;
      next.removeWhere((e) => e.id == refId);
      if (next.length == before) {
        throw NaiAgentToolError(
          'invalid_comic_args',
          'Precise reference not found: $refId',
        );
      }
    } else if (refIdx! >= next.length) {
      throw NaiAgentToolError(
        'invalid_comic_args',
        'ref_index out of range: $refIdx',
      );
    } else {
      next.removeAt(refIdx);
    }
    _host.wsNotifier.updatePanelGenConfig(
      panel.id,
      (cur) => cur.copyWith(preciseReferences: next),
      pageId: page.id,
    );
    await _host.commitSaveIfNeeded(token);
    final updated = _requirePanel(_host.resolveTargetPage(page.id), panel.id);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'panel': _host.serializePanel(updated, includeGenConfig: true),
    });
  }

  Future<Map<String, dynamic>> _clearRefs(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'page_id',
      'panel_id',
      'ref_kind',
    });
    _host.ensureNotDragging();
    final page = _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final panel = _requirePanel(page, _host.optionalString(params, 'panel_id'));
    final kind = _host.optionalString(params, 'ref_kind') ?? 'all';
    if (!const {'all', 'source', 'mask', 'vibe', 'precise'}.contains(kind)) {
      throw NaiAgentToolError(
        'invalid_comic_args',
        'Invalid ref_kind: $kind',
      );
    }
    _host.wsNotifier.updatePanelGenConfig(
      panel.id,
      (cur) => cur.copyWith(
        clearSourceImagePath: kind == 'all' || kind == 'source',
        img2imgEnabled: (kind == 'all' || kind == 'source')
            ? false
            : cur.img2imgEnabled,
        clearMaskImagePath: kind == 'all' || kind == 'mask',
        vibeReferences: (kind == 'all' || kind == 'vibe')
            ? const []
            : cur.vibeReferences,
        preciseReferences: (kind == 'all' || kind == 'precise')
            ? const []
            : cur.preciseReferences,
      ),
      pageId: page.id,
    );
    await _host.commitSaveIfNeeded(token);
    final updated = _requirePanel(_host.resolveTargetPage(page.id), panel.id);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'panel': _host.serializePanel(updated, includeGenConfig: true),
    });
  }
}
