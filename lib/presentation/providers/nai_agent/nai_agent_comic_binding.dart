import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/comic/comic_geometry.dart';
import '../../../core/comic/comic_overview_layout.dart';
import '../../../core/comic/comic_templates.dart';
import '../../../core/constants/storage_keys.dart';
import '../../../core/nai_agent/agent_tool.dart';
import '../../../core/nai_agent/studio_tools.dart';
import '../../../core/storage/local_storage_service.dart';
import '../../../core/utils/nai_resolution_adapter.dart';
import '../../../data/models/comic/comic_models.dart';
import '../../../data/services/comic/comic_export_service.dart';
import '../../../data/services/comic/comic_project_repository.dart';
import '../../../data/services/nai_agent/agent_workspace_files.dart';
import '../../prompt_assistant/services/provider_adapters/prompt_assistant_adapter.dart';
import '../../ui/comic/comic_color_picker.dart';
import '../comic/comic_font_provider.dart';
import '../comic/comic_generation_orchestrator.dart';
import '../comic/comic_sticker_provider.dart';
import '../comic/comic_workspace_provider.dart';
import 'nai_agent_comic_asset_actions.dart';
import 'nai_agent_comic_element_actions.dart';
import 'nai_agent_comic_panel_actions.dart';

typedef NaiAgentComicImageLoader =
    Future<NaiAgentImage> Function(
      Map<String, dynamic> params,
      NaiAgentCancellation token,
    );

/// 漫画工作台 2.0 外部 Agent 与内置 Pi Agent 统一业务工具绑定层。
///
/// 所有写操作严格经由全局 Riverpod Notifier（[comicWorkspaceProvider] /
/// [comicFontProvider] / [comicStickerProvider]）执行并原子落盘，同时支持后台冷启动与实时热刷新。
class NaiAgentComicBinding {
  NaiAgentComicBinding(
    this.ref,
    this.workspace,
    this.loadImage,
    this.isAlive, {
    required this.allowsImages,
    AgentWorkspaceFiles? workspaceFiles,
  }) : files = workspaceFiles ?? AgentWorkspaceFiles(workspace) {
    _panelActions = NaiAgentComicPanelActions(this);
    _elementActions = NaiAgentComicElementActions(this);
    _assetActions = NaiAgentComicAssetActions(this);
  }

  static const int maxRecentColors = 24;
  static final RegExp _batchDestructiveActionPattern = RegExp(
    r'(?:^|_)(?:delete|delete_empty|move|move_file|remove)(?:$|_)',
  );
  static final RegExp _batchAliasPattern = RegExp(r'^[A-Za-z0-9_-]{1,32}$');
  static final RegExp _batchRefPattern = RegExp(
    r'^\$ref:([A-Za-z0-9_-]+)\.([A-Za-z0-9_.\[\]]+)$',
  );
  static final RegExp _refSegmentPattern = RegExp(
    r'^([A-Za-z0-9_]+)(?:\[(\d+)\])?$',
  );

  final Ref ref;
  final Directory workspace;
  final NaiAgentComicImageLoader loadImage;
  final bool Function() isAlive;
  final bool allowsImages;
  final AgentWorkspaceFiles files;

  late final NaiAgentComicPanelActions _panelActions;
  late final NaiAgentComicElementActions _elementActions;
  late final NaiAgentComicAssetActions _assetActions;

  /// 当 Hive 未打开（如离线单测）时兜底保存最近使用色。
  List<int> _recentColorsFallback = const [];
  bool _inBatch = false;

  ComicWorkspaceNotifier get wsNotifier =>
      ref.read(comicWorkspaceProvider.notifier);
  ComicWorkspaceState get wsState => ref.read(comicWorkspaceProvider);
  ComicProjectRepository get projectRepo =>
      ref.read(comicProjectRepositoryProvider);
  ComicExportService get exportService => ref.read(comicExportServiceProvider);
  ComicFontNotifier get fontNotifier => ref.read(comicFontProvider.notifier);
  ComicFontLibraryState get fontState => ref.read(comicFontProvider);
  ComicStickerNotifier get stickerNotifier =>
      ref.read(comicStickerProvider.notifier);
  ComicStickerLibraryState get stickerState => ref.read(comicStickerProvider);

  Map<
    String,
    Future<Map<String, dynamic>> Function(
      Map<String, dynamic>,
      NaiAgentCancellation,
    )
  >
  get tools => {
    'comic_state': executeState,
    'comic_project': executeProject,
    'comic_layer': executeLayer,
    'comic_panel': _panelActions.execute,
    'comic_element': _elementActions.execute,
    'comic_color': executeColor,
    'comic_assets': _assetActions.execute,
    'comic_export': executeExport,
    'comic_batch': executeBatch,
  };

  void checkAlive(NaiAgentCancellation token) {
    token.check();
    if (!isAlive()) {
      throw const NaiAgentToolError('closed', 'Studio binding closed');
    }
  }

  Future<void> ensureReady(NaiAgentCancellation token) async {
    checkAlive(token);
    await wsNotifier.ensureInitialized();
    checkAlive(token);
  }

  void ensureNotDragging() {
    if (wsState.ephemeralPage != null) {
      throw const NaiAgentToolError(
        'busy',
        'Comic canvas drag is currently in progress; retry once released',
      );
    }
  }

  Future<void> commitSaveIfNeeded(NaiAgentCancellation token) async {
    checkAlive(token);
    if (!_inBatch) {
      await wsNotifier.saveNow();
      checkAlive(token);
    }
  }

  Future<void> persistLastProjectId(String? projectId) async {
    if (projectId == null || projectId.isEmpty) return;
    try {
      await ref
          .read(localStorageServiceProvider)
          .setSetting<String>(StorageKeys.comicWorkspaceLastProjectId, projectId);
    } catch (_) {
      // 离线单测未打开 Hive settingsBox 时忽略持久化。
    }
  }

  ComicProject requireProject() {
    final project = wsState.project;
    if (project == null) {
      throw const NaiAgentToolError(
        'project_missing',
        'No active Comic Workbench project is loaded',
      );
    }
    return project;
  }

  ComicPage resolveTargetPage(
    String? pageId, {
    bool activateForEdit = false,
  }) {
    final project = requireProject();
    if (pageId == null || pageId.isEmpty) {
      final active = project.activePage;
      if (active == null) {
        throw const NaiAgentToolError(
          'page_missing',
          'Active comic project has no pages',
        );
      }
      return active;
    }
    final page = project.pages.where((p) => p.id == pageId).firstOrNull;
    if (page == null) {
      throw NaiAgentToolError(
        'page_missing',
        'Comic page not found: $pageId',
      );
    }
    if (activateForEdit && project.activePageId != page.id) {
      wsNotifier.selectPage(page.id);
    }
    return wsState.project?.pages.where((p) => p.id == page.id).firstOrNull ??
        page;
  }

  ComicLayer requireEditableLayer(ComicPage page, String layerId) {
    final layer = page.layers.where((l) => l.id == layerId).firstOrNull;
    if (layer == null) {
      throw NaiAgentToolError('layer_missing', 'Comic layer not found: $layerId');
    }
    if (!layer.visible || layer.locked) {
      throw NaiAgentToolError(
        'layer_locked',
        'Target layer "${layer.name}" is hidden or locked',
      );
    }
    return layer;
  }

  // ==========================================================================
  // 参数校验与颜色 / 几何辅助
  // ==========================================================================

  void assertAllowedKeys(Map<String, dynamic> params, Set<String> allowed) {
    for (final key in params.keys) {
      if (!allowed.contains(key)) {
        throw NaiAgentToolError(
          'invalid_comic_args',
          'Unsupported parameter "$key" for action "${params['action']}"',
        );
      }
    }
  }

  String requireAction(Map<String, dynamic> params) {
    final action = params['action'];
    if (action is! String || action.trim().isEmpty) {
      throw const NaiAgentToolError(
        'invalid_comic_args',
        'Missing required string field: action',
      );
    }
    return action;
  }

  String? optionalString(
    Map<String, dynamic> params,
    String key, {
    int? maxLength,
    bool allowEmpty = false,
  }) {
    final raw = params[key];
    if (raw == null) return null;
    if (raw is! String) {
      throw NaiAgentToolError('invalid_comic_args', '$key must be a string');
    }
    if (!allowEmpty && raw.trim().isEmpty) {
      throw NaiAgentToolError(
        'invalid_comic_args',
        '$key must be a non-empty string',
      );
    }
    if (maxLength != null && raw.length > maxLength) {
      throw NaiAgentToolError(
        'invalid_comic_args',
        '$key exceeds maximum length of $maxLength',
      );
    }
    return raw;
  }

  String requireString(
    Map<String, dynamic> params,
    String key, {
    int? maxLength,
    bool allowEmpty = false,
  }) {
    final value = optionalString(
      params,
      key,
      maxLength: maxLength,
      allowEmpty: allowEmpty,
    );
    if (value == null) {
      throw NaiAgentToolError(
        'invalid_comic_args',
        'Missing required field: $key',
      );
    }
    return value;
  }

  bool? optionalBool(Map<String, dynamic> params, String key) {
    final raw = params[key];
    if (raw == null) return null;
    if (raw is! bool) {
      throw NaiAgentToolError('invalid_comic_args', '$key must be a boolean');
    }
    return raw;
  }

  int? optionalInt(
    Map<String, dynamic> params,
    String key, {
    int? min,
    int? max,
  }) {
    final raw = params[key];
    if (raw == null) return null;
    if (raw is! int) {
      if (raw is num && raw.isFinite && raw.roundToDouble() == raw.toDouble()) {
        final v = raw.toInt();
        if ((min != null && v < min) || (max != null && v > max)) {
          throw NaiAgentToolError(
            'invalid_comic_args',
            '$key out of range ($min..$max)',
          );
        }
        return v;
      }
      throw NaiAgentToolError('invalid_comic_args', '$key must be an integer');
    }
    if ((min != null && raw < min) || (max != null && raw > max)) {
      throw NaiAgentToolError(
        'invalid_comic_args',
        '$key out of range ($min..$max)',
      );
    }
    return raw;
  }

  double? optionalDouble(
    Map<String, dynamic> params,
    String key, {
    double? min,
    double? max,
  }) {
    final raw = params[key];
    if (raw == null) return null;
    if (raw is! num || !raw.isFinite) {
      throw NaiAgentToolError(
        'invalid_comic_args',
        '$key must be a finite number',
      );
    }
    final v = raw.toDouble();
    if ((min != null && v < min) || (max != null && v > max)) {
      throw NaiAgentToolError(
        'invalid_comic_args',
        '$key out of range ($min..$max)',
      );
    }
    return v;
  }

  double requireDouble(
    Map<String, dynamic> params,
    String key, {
    double? min,
    double? max,
  }) {
    final v = optionalDouble(params, key, min: min, max: max);
    if (v == null) {
      throw NaiAgentToolError(
        'invalid_comic_args',
        'Missing required number: $key',
      );
    }
    return v;
  }

  List<Offset> parsePoints(
    Object? raw,
    String key, {
    required int minItems,
    required int maxItems,
  }) {
    if (raw is! List || raw.length < minItems || raw.length > maxItems) {
      throw NaiAgentToolError(
        'invalid_comic_args',
        '$key must be an array of $minItems..$maxItems {x, y} points',
      );
    }
    final result = <Offset>[];
    for (final item in raw) {
      if (item is! Map) {
        throw NaiAgentToolError(
          'invalid_comic_args',
          'Every item in $key must be an {x, y} object',
        );
      }
      final x = item['x'];
      final y = item['y'];
      if (x is! num || !x.isFinite || y is! num || !y.isFinite) {
        throw NaiAgentToolError(
          'invalid_comic_args',
          'Point coordinates in $key must be finite numbers',
        );
      }
      result.add(Offset(x.toDouble(), y.toDouble()));
    }
    return result;
  }

  Offset? parseOptionalPoint(Object? raw, String key) {
    if (raw == null) return null;
    if (raw is! Map) {
      throw NaiAgentToolError('invalid_comic_args', '$key must be {x, y}');
    }
    final x = raw['x'];
    final y = raw['y'];
    if (x is! num || !x.isFinite || y is! num || !y.isFinite) {
      throw NaiAgentToolError(
        'invalid_comic_args',
        '$key coordinates must be finite numbers',
      );
    }
    return Offset(x.toDouble(), y.toDouble());
  }

  int? parseColor(Object? raw, {bool allowNull = false}) {
    if (raw == null) {
      if (allowNull) return null;
      throw const NaiAgentToolError(
        'invalid_color',
        'Color value is required (#RRGGBB, #RRGGBBAA, or 32-bit ARGB int)',
      );
    }
    if (raw is int) {
      if (raw < 0 || raw > 0xFFFFFFFF) {
        throw NaiAgentToolError(
          'invalid_color',
          'ARGB integer out of 32-bit range: $raw',
        );
      }
      return raw;
    }
    if (raw is String) {
      final parsed = ComicColorPresets.tryParseHex(raw);
      if (parsed == null) {
        throw NaiAgentToolError(
          'invalid_color',
          'Invalid hex color "$raw" (expected #RRGGBB or #RRGGBBAA)',
        );
      }
      return parsed.toARGB32();
    }
    throw const NaiAgentToolError(
      'invalid_color',
      'Color must be #RRGGBB / #RRGGBBAA string or 32-bit ARGB integer',
    );
  }

  String formatColorHex(int argb) {
    final a = (argb >> 24) & 0xFF;
    final r = (argb >> 16) & 0xFF;
    final g = (argb >> 8) & 0xFF;
    final b = argb & 0xFF;
    String h(int v) => v.toRadixString(16).padLeft(2, '0').toUpperCase();
    return a == 255
        ? '#${h(r)}${h(g)}${h(b)}'
        : '#${h(r)}${h(g)}${h(b)}${h(a)}';
  }

  List<int> readRecentColors() {
    try {
      final saved = ref
          .read(localStorageServiceProvider)
          .getSetting<List<dynamic>>(StorageKeys.comicWorkspaceRecentColors);
      if (saved != null && saved.isNotEmpty) {
        final parsed = <int>[];
        for (final raw in saved) {
          final v = raw is int ? raw : (raw is num ? raw.toInt() : null);
          if (v != null && !parsed.contains(v)) {
            parsed.add(v);
            if (parsed.length >= maxRecentColors) break;
          }
        }
        _recentColorsFallback = parsed;
        return parsed;
      }
    } catch (_) {
      // Hive box 未打开时使用内存兜底。
    }
    return _recentColorsFallback;
  }

  Future<List<int>> recordRecentColor(int argb) async {
    final current = readRecentColors();
    final next = <int>[argb, ...current.where((c) => c != argb)];
    if (next.length > maxRecentColors) {
      next.removeRange(maxRecentColors, next.length);
    }
    _recentColorsFallback = next;
    try {
      await ref
          .read(localStorageServiceProvider)
          .setSetting<List<int>>(StorageKeys.comicWorkspaceRecentColors, next);
    } catch (_) {
      // 忽略无 Hive 环境。
    }
    return next;
  }

  String detectImageExtension(Uint8List bytes) {
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'webp';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'jpg';
    }
    return 'png';
  }

  String sanitizeExportName(String raw, String fallback, String requiredExt) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return fallback;
    final cleaned = trimmed
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_')
        .replaceAll('..', '_');
    if (cleaned.isEmpty || cleaned == '.' || cleaned == '_') {
      return fallback;
    }
    return cleaned.toLowerCase().endsWith(requiredExt.toLowerCase())
        ? cleaned
        : '$cleaned$requiredExt';
  }

  Future<Map<String, dynamic>> buildImagePreviewResult(
    Map<String, dynamic> details,
    Uint8List pngBytes, {
    required bool includeImage,
    required NaiAgentCancellation token,
  }) async {
    if (!includeImage || !allowsImages) {
      return naiAgentTextResult({...details, 'image_included': false});
    }
    final optimized = await optimizePromptAssistantImagePartForUpload(
      PromptAssistantImagePart(bytes: pngBytes, mimeType: 'image/png'),
    );
    checkAlive(token);
    if (optimized.bytes.length > promptAssistantImageUploadMaxBytes) {
      return naiAgentTextResult({...details, 'image_included': false});
    }
    final finalDetails = {...details, 'image_included': true};
    return {
      'content': [
        {'type': 'text', 'text': jsonEncode(finalDetails)},
        {
          'type': 'image',
          'mimeType': optimized.mimeType,
          'data': base64Encode(optimized.bytes),
        },
      ],
      'details': finalDetails,
    };
  }

  // ==========================================================================
  // 序列化辅助
  // ==========================================================================

  Map<String, dynamic> serializeRect(Rect r) => {
    'x': r.left,
    'y': r.top,
    'width': r.width,
    'height': r.height,
  };

  Map<String, dynamic> serializeProjectSummary(ComicProjectSummary s) => {
    'id': s.id,
    'title': s.title,
    'page_count': s.pageCount,
    'reading_direction': s.readingDirection.name,
    'created_at': s.createdAt.toIso8601String(),
    'updated_at': s.updatedAt.toIso8601String(),
    if (s.coverThumbnailPath != null)
      'cover_thumbnail_path': s.coverThumbnailPath,
  };

  Map<String, dynamic> serializeLayer(ComicLayer layer, ComicPage page) => {
    'id': layer.id,
    'name': layer.name,
    'kind': layer.kind.name,
    'visible': layer.visible,
    'locked': layer.locked,
    'opacity': layer.opacity,
    'order': layer.order,
    'panel_count': page.panels.where((p) => p.layerId == layer.id).length,
    'element_count': page.elements.where((e) => e.layerId == layer.id).length,
    'stroke_count': page.strokes.where((s) => s.layerId == layer.id).length,
  };

  Map<String, dynamic> serializeStroke(ComicStroke s) => {
    'id': s.id,
    'layer_id': s.layerId,
    'order': s.order,
    'points': [
      for (final pt in s.points) {'x': pt.dx, 'y': pt.dy},
    ],
    'is_eraser': s.isEraser,
    'color': formatColorHex(s.colorValue),
    'color_argb': s.colorValue,
    'stroke_width': s.strokeWidth,
    'opacity': s.opacity,
  };

  Map<String, dynamic> serializePanel(
    ComicPanel panel, {
    bool includeGenConfig = false,
  }) {
    final bounds = panelBounds(panel.points);
    return {
      'id': panel.id,
      'name': panel.name,
      'panel_type': panel.type.name,
      'layer_id': panel.layerId,
      'order': panel.order,
      'section': panel.section,
      'points': [
        for (final pt in panel.points) {'x': pt.dx, 'y': pt.dy},
      ],
      'bounds': serializeRect(bounds),
      'border_width': panel.borderWidth,
      'border_color': formatColorHex(panel.borderColorValue),
      'border_color_argb': panel.borderColorValue,
      'has_image': panel.hasImage,
      if (panel.imagePath != null) 'image_path': panel.imagePath,
      if (panel.imageNaturalSize != null)
        'image_natural_size': {
          'width': panel.imageNaturalWidth,
          'height': panel.imageNaturalHeight,
        },
      'image_offset': {'x': panel.imageOffset.dx, 'y': panel.imageOffset.dy},
      'image_scale': panel.imageScale,
      'image_rotation_deg': panel.imageRotationDeg,
      'image_history_paths': panel.imageHistoryPaths,
      'has_configured_task': panel.genConfig.hasConfiguredTask,
      if (panel.sourceTemplateId != null)
        'source_template_id': panel.sourceTemplateId,
      if (includeGenConfig) 'gen_config': serializeGenConfig(panel.genConfig),
    };
  }

  Map<String, dynamic> serializeGenConfig(ComicPanelGenConfig cfg) {
    final ip = cfg.imageParams;
    return {
      'prompt': ip.prompt,
      'negative_prompt': ip.negativePrompt,
      'model': ip.model,
      'width': ip.width,
      'height': ip.height,
      'steps': ip.steps,
      'cfg_scale': ip.scale,
      'sampler': ip.sampler,
      'noise_schedule': ip.noiseSchedule,
      'cfg_rescale': ip.cfgRescale,
      'seed': ip.seed,
      'smea': ip.smea,
      'smea_auto': ip.smeaAuto,
      'smea_dyn': ip.smeaDyn,
      'variety_plus': ip.varietyPlus,
      'uc_preset': ip.ucPreset,
      'quality_toggle': ip.qualityToggle,
      'strength': ip.strength,
      'noise': ip.noise,
      'quality_preset_mode': cfg.qualityPresetMode.name,
      'uc_preset_mode': cfg.ucPresetMode.name,
      'img2img_enabled': cfg.img2imgEnabled,
      if (cfg.sourceImagePath != null) 'source_image_path': cfg.sourceImagePath,
      if (cfg.maskImagePath != null) 'mask_image_path': cfg.maskImagePath,
      'batch_count': cfg.batchCount,
      if (cfg.lastGeneratedSeed != null)
        'last_generated_seed': cfg.lastGeneratedSeed,
      'global_ai_choice': cfg.characterConfig.globalAiChoice,
      'characters': [
        for (final c in cfg.characterConfig.characters)
          {
            'id': c.id,
            'name': c.name,
            'gender': c.gender.name,
            'prompt': c.prompt,
            'negative_prompt': c.negativePrompt,
            'enabled': c.enabled,
            'position_mode': c.positionMode.name,
            if (c.customPosition != null) ...{
              'x': c.customPosition!.column,
              'y': c.customPosition!.row,
            },
          },
      ],
      'vibe_references': [
        for (var i = 0; i < cfg.vibeReferences.length; i++)
          {
            'index': i,
            'display_name': cfg.vibeReferences[i].reference.displayName,
            'strength': cfg.vibeReferences[i].reference.strength,
            'info_extracted': cfg.vibeReferences[i].reference.infoExtracted,
            'enabled': cfg.vibeReferences[i].reference.enabled,
            'has_encoding': cfg.vibeReferences[i].reference.hasVibeEncoding,
            if (cfg.vibeReferences[i].rawImagePath != null)
              'raw_image_path': cfg.vibeReferences[i].rawImagePath,
          },
      ],
      'precise_references': [
        for (var i = 0; i < cfg.preciseReferences.length; i++)
          {
            'index': i,
            'id': cfg.preciseReferences[i].id,
            'image_path': cfg.preciseReferences[i].imagePath,
            'ref_type': cfg.preciseReferences[i].type.name,
            if (cfg.preciseReferences[i].preferSameOutfit != null)
              'prefer_same_outfit': cfg.preciseReferences[i].preferSameOutfit,
            'strength': cfg.preciseReferences[i].strength,
            'fidelity': cfg.preciseReferences[i].fidelity,
            'enabled': cfg.preciseReferences[i].enabled,
            'display_name': cfg.preciseReferences[i].displayName,
          },
      ],
    };
  }

  Map<String, dynamic> serializeElement(ComicElement el) {
    final bubble = el.bubble;
    return {
      'id': el.id,
      'kind': el.kind.name,
      'name': el.name,
      'layer_id': el.layerId,
      'order': el.order,
      'x': el.x,
      'y': el.y,
      'width': el.width,
      'height': el.height,
      'rotation_deg': el.rotationDeg,
      'skew_x_deg': el.skewXDeg,
      'skew_y_deg': el.skewYDeg,
      'flip_x': el.flipX,
      'flip_y': el.flipY,
      'opacity': el.opacity,
      'feather_px': el.featherPx,
      'crop_mask': [
        for (final pt in el.cropMask) {'x': pt.dx, 'y': pt.dy},
      ],
      if (bubble != null)
        'bubble': {
          'preset': bubble.preset.id,
          'fill_color': formatColorHex(bubble.fillColorValue),
          'fill_color_argb': bubble.fillColorValue,
          'has_fill': bubble.hasFill,
          'stroke_color': formatColorHex(bubble.strokeColorValue),
          'stroke_color_argb': bubble.strokeColorValue,
          'stroke_width': bubble.strokeWidth,
          'show_speed_lines': bubble.showSpeedLines,
          'effective_speed_lines': bubble.effectiveSpeedLines,
          if (bubble.tailTip != null)
            'tail_tip': {'x': bubble.tailTip!.dx, 'y': bubble.tailTip!.dy},
          if (bubble.tailRootA != null)
            'tail_root_a': {
              'x': bubble.tailRootA!.dx,
              'y': bubble.tailRootA!.dy,
            },
          if (bubble.tailRootB != null)
            'tail_root_b': {
              'x': bubble.tailRootB!.dx,
              'y': bubble.tailRootB!.dy,
            },
          'has_custom_contours': bubble.customContours != null,
          if (bubble.customContours != null)
            'custom_contours': [
              for (final contour in bubble.customContours!)
                [for (final n in contour) n.toJson()],
            ],
        },
      if (el.kind != ComicElementKind.sticker || el.text.isNotEmpty) ...{
        'text': el.text,
        'font_family': el.fontFamily,
        'font_size': el.fontSize,
        'font_weight': el.fontWeightValue,
        'bold': el.bold,
        'italic': el.italic,
        'slant_deg': el.slantDeg,
        'letter_spacing': el.letterSpacing,
        'line_height': el.lineHeight,
        'scale_x': el.scaleX,
        'text_align': el.textAlign.name,
        'writing_mode': el.writingMode.cssValue,
        'text_color': formatColorHex(el.textColorValue),
        'text_color_argb': el.textColorValue,
        'text_stroke_color': formatColorHex(el.textStrokeColorValue),
        'text_stroke_color_argb': el.textStrokeColorValue,
        'text_stroke_width': el.textStrokeWidth,
        'glow_enabled': el.glowEnabled,
        'glow_color': formatColorHex(el.glowColorValue),
        'glow_color_argb': el.glowColorValue,
        'glow_blur_radius': el.glowBlurRadius,
        'glow_offset_x': el.glowOffsetX,
        'glow_offset_y': el.glowOffsetY,
        'text_bg_color': el.textBgColorValue == null
            ? null
            : formatColorHex(el.textBgColorValue!),
        'jitter_amount': el.jitterAmount,
        'tate_chu_yoko': el.tateChuYoko,
      },
      if (el.kind == ComicElementKind.sticker ||
          el.stickerAssetPath != null) ...{
        if (el.stickerId != null) 'sticker_id': el.stickerId,
        if (el.stickerAssetPath != null)
          'sticker_asset_path': el.stickerAssetPath,
        'sticker_is_builtin': el.stickerIsBuiltin,
        'blend_mode': el.blendMode.name,
        'tint_color': el.tintColorValue == null
            ? null
            : formatColorHex(el.tintColorValue!),
        'tileable': el.tileable,
        'tile_scale': el.tileScale,
      },
    };
  }

  Map<String, dynamic> serializePage(
    ComicPage page, {
    bool includeGenConfig = false,
  }) => {
    'id': page.id,
    'title': page.title,
    'layout': page.layout.name,
    'width': page.width,
    'height': page.height,
    'order': page.order,
    'reading_direction': page.readingDirection.name,
    'split_spread_on_export': page.splitSpreadOnExport,
    'background_color': formatColorHex(page.backgroundColorValue),
    'background_color_argb': page.backgroundColorValue,
    'canvas_position': page.canvasPosition == null
        ? null
        : {'x': page.canvasPosition!.dx, 'y': page.canvasPosition!.dy},
    'layers': [for (final l in page.layers) serializeLayer(l, page)],
    'panels': [
      for (final p in page.panels)
        serializePanel(p, includeGenConfig: includeGenConfig),
    ],
    'elements': [for (final e in page.elements) serializeElement(e)],
    'strokes': [for (final s in page.strokes) serializeStroke(s)],
    'created_at': page.createdAt.toIso8601String(),
    'updated_at': page.updatedAt.toIso8601String(),
  };

  Map<String, dynamic> serializeProject(
    ComicProject project, {
    bool includeGenConfig = false,
  }) => {
    'id': project.id,
    'title': project.title,
    'reading_direction': project.readingDirection.name,
    'default_single_page_size': {
      'width': project.defaultSinglePageWidth,
      'height': project.defaultSinglePageHeight,
    },
    'active_page_id': project.activePageId,
    'page_count': project.pages.length,
    'pages': [
      for (final p in project.pages)
        serializePage(p, includeGenConfig: includeGenConfig),
    ],
    'created_at': project.createdAt.toIso8601String(),
    'updated_at': project.updatedAt.toIso8601String(),
  };

  Map<String, dynamic> buildStateSummary() {
    final ws = wsState;
    final project = ws.project;
    return {
      'initialized': ws.isInitialized,
      'project_id': project?.id,
      'project_title': project?.title,
      'reading_direction': project?.readingDirection.name,
      if (project != null)
        'default_single_page_size': {
          'width': project.defaultSinglePageWidth,
          'height': project.defaultSinglePageHeight,
        },
      'page_count': project?.pages.length ?? 0,
      'active_page_id': project?.activePageId,
      'view_mode': ws.viewMode.name,
      'overview_columns': ws.overviewColumns,
      'active_section': ws.activeSection,
      'active_layer_id': ws.activeLayerId,
      'active_tool': ws.activeTool.name,
      'selected_panel_id': ws.selectedPanelId,
      'selected_element_id': ws.selectedElementId,
      'selected_stroke_id': ws.selectedStrokeId,
      'cut_gutter': ws.cutGutter,
      'brush_width': ws.brushWidth,
      'brush_color': formatColorHex(ws.brushColorValue),
      'mirror_template_for_rtl': ws.mirrorTemplateForRtl,
      'can_undo': ws.canUndo,
      'can_redo': ws.canRedo,
      'undo_depth': wsNotifier.undoHistoryLength,
      'redo_depth': wsNotifier.redoHistoryLength,
      'is_dirty': ws.isDirty,
      'asset_revision': ws.assetRevision,
      'pages': [
        if (project != null)
          for (final p in project.pages)
            {
              'id': p.id,
              'title': p.title,
              'order': p.order,
              'layout': p.layout.name,
              'width': p.width,
              'height': p.height,
              'panel_count': p.panels.length,
              'element_count': p.elements.length,
              'stroke_count': p.strokes.length,
              'layer_count': p.layers.length,
            },
      ],
    };
  }

  // ==========================================================================
  // 工具 1：comic_state
  // ==========================================================================

  Future<Map<String, dynamic>> executeState(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    await ensureReady(token);
    final action = requireAction(params);
    switch (action) {
      case 'summary':
        assertAllowedKeys(params, {'action'});
        return naiAgentTextResult({'ok': true, ...buildStateSummary()});
      case 'list_projects':
        assertAllowedKeys(params, {'action'});
        final summaries = await projectRepo.listProjects();
        checkAlive(token);
        return naiAgentTextResult({
          'ok': true,
          'active_project_id': wsState.project?.id,
          'projects': [for (final s in summaries) serializeProjectSummary(s)],
        });
      case 'read_project':
        assertAllowedKeys(params, {'action', 'project_id', 'include_gen_config'});
        final projectId = optionalString(params, 'project_id');
        final includeGen = optionalBool(params, 'include_gen_config') ?? false;
        final active = wsState.project;
        final ComicProject? target;
        if (projectId == null || projectId == active?.id) {
          target = active;
        } else {
          target = await projectRepo.loadProject(projectId);
          checkAlive(token);
        }
        if (target == null) {
          throw NaiAgentToolError(
            'project_missing',
            'Comic project not found: ${projectId ?? 'active'}',
          );
        }
        return naiAgentTextResult({
          'ok': true,
          'project': serializeProject(target, includeGenConfig: includeGen),
        });
      case 'read_page':
        assertAllowedKeys(params, {'action', 'page_id', 'include_gen_config'});
        final page = resolveTargetPage(optionalString(params, 'page_id'));
        final includeGen = optionalBool(params, 'include_gen_config') ?? false;
        return naiAgentTextResult({
          'ok': true,
          'page': serializePage(page, includeGenConfig: includeGen),
        });
      case 'read_panel':
        assertAllowedKeys(params, {'action', 'page_id', 'panel_id'});
        final page = resolveTargetPage(optionalString(params, 'page_id'));
        final panelId =
            optionalString(params, 'panel_id') ?? wsState.selectedPanelId;
        if (panelId == null) {
          throw const NaiAgentToolError(
            'panel_missing',
            'Provide panel_id or select a panel first',
          );
        }
        final panel = page.panels.where((p) => p.id == panelId).firstOrNull;
        if (panel == null) {
          throw NaiAgentToolError('panel_missing', 'Panel not found: $panelId');
        }
        return naiAgentTextResult({
          'ok': true,
          'page_id': page.id,
          'panel': serializePanel(panel, includeGenConfig: true),
        });
      case 'read_element':
        assertAllowedKeys(params, {'action', 'page_id', 'element_id'});
        final page = resolveTargetPage(optionalString(params, 'page_id'));
        final elementId =
            optionalString(params, 'element_id') ?? wsState.selectedElementId;
        if (elementId == null) {
          throw const NaiAgentToolError(
            'element_missing',
            'Provide element_id or select an element first',
          );
        }
        final element = page.elements
            .where((e) => e.id == elementId)
            .firstOrNull;
        if (element == null) {
          throw NaiAgentToolError(
            'element_missing',
            'Element not found: $elementId',
          );
        }
        return naiAgentTextResult({
          'ok': true,
          'page_id': page.id,
          'element': serializeElement(element),
        });
      case 'read_overview':
        assertAllowedKeys(params, {'action'});
        final project = requireProject();
        final layout = computeComicOverviewLayout(
          project.pages,
          columnsPerRow: wsState.overviewColumns,
        );
        return naiAgentTextResult({
          'ok': true,
          'project_id': project.id,
          'columns_per_row': layout.columnsPerRow,
          'row_count': layout.rowCount,
          'content_bounds': serializeRect(layout.contentBounds),
          'add_card_rect': serializeRect(layout.addCardRect),
          'slots': [
            for (final slot in layout.slots)
              {
                'page_id': slot.pageId,
                'page_index': slot.pageIndex,
                'rect': serializeRect(slot.rect),
                'grid_rect': serializeRect(slot.gridRect),
                'is_custom_positioned': slot.isCustomPositioned,
                'row': slot.row,
                'col': slot.col,
              },
          ],
        });
      case 'generation_status':
        assertAllowedKeys(params, {'action'});
        final gen = ref.read(comicGenerationOrchestratorProvider);
        final task = gen.activeTask;
        return naiAgentTextResult({
          'ok': true,
          'status': gen.status.name,
          'is_running': gen.isRunning,
          'queue_index': gen.queueIndex,
          'queue_total': gen.queueTotal,
          'completed_count': gen.completedCount,
          'cooldown_remaining_seconds': gen.cooldownRemainingSeconds,
          'save_copy_to_main_gallery': gen.saveCopyToMainGallery,
          'last_error': gen.lastError,
          'active_task': task == null
              ? null
              : {
                  'project_id': task.projectId,
                  'page_id': task.pageId,
                  'panel_id': task.panelId,
                  'panel_number': task.panelNumber,
                  'current_sample': task.currentSample,
                  'total_samples': task.totalSamples,
                  'progress': task.progress,
                },
        });
      case 'set_view':
        assertAllowedKeys(params, {
          'action',
          'page_id',
          'view_mode',
          'overview_columns',
          'active_tool',
          'active_section',
          'cut_gutter',
          'mirror_template_for_rtl',
        });
        ensureNotDragging();
        final pageId = optionalString(params, 'page_id');
        if (pageId != null) {
          resolveTargetPage(pageId, activateForEdit: true);
        }
        final viewModeRaw = optionalString(params, 'view_mode');
        if (viewModeRaw != null) {
          if (viewModeRaw == 'overview') {
            wsNotifier.exitToOverviewMode();
          } else if (viewModeRaw == 'pageEdit') {
            final page = resolveTargetPage(pageId);
            wsNotifier.enterPageEditMode(page.id);
          } else {
            throw const NaiAgentToolError(
              'invalid_comic_args',
              'view_mode must be overview or pageEdit',
            );
          }
        }
        final cols = optionalInt(
          params,
          'overview_columns',
          min: comicOverviewMinColumns,
          max: comicOverviewMaxColumns,
        );
        if (cols != null) wsNotifier.setOverviewColumns(cols);
        final toolRaw = optionalString(params, 'active_tool');
        if (toolRaw != null) {
          final tool = ComicTool.values.asNameMap()[toolRaw];
          if (tool == null) {
            throw NaiAgentToolError(
              'invalid_comic_args',
              'Unknown active_tool: $toolRaw',
            );
          }
          wsNotifier.setActiveTool(tool);
        }
        final section = optionalInt(params, 'active_section', min: 0, max: 1);
        if (section != null) wsNotifier.setActiveSection(section);
        final gutter = optionalDouble(params, 'cut_gutter', min: 0, max: 48);
        if (gutter != null) wsNotifier.setCutGutter(gutter);
        final mirror = optionalBool(params, 'mirror_template_for_rtl');
        if (mirror != null) wsNotifier.setMirrorTemplateForRtl(mirror);
        return naiAgentTextResult({'ok': true, ...buildStateSummary()});
      case 'select':
        assertAllowedKeys(params, {
          'action',
          'page_id',
          'layer_id',
          'panel_id',
          'element_id',
          'stroke_id',
          'clear_selection',
        });
        ensureNotDragging();
        final page = resolveTargetPage(
          optionalString(params, 'page_id'),
          activateForEdit: true,
        );
        if (optionalBool(params, 'clear_selection') == true) {
          wsNotifier.clearSelection();
        }
        final layerId = optionalString(params, 'layer_id');
        if (layerId != null) {
          if (!page.layers.any((l) => l.id == layerId)) {
            throw NaiAgentToolError(
              'layer_missing',
              'Layer not found: $layerId',
            );
          }
          wsNotifier.selectLayer(layerId);
        }
        final panelId = optionalString(params, 'panel_id');
        if (panelId != null) {
          if (!page.panels.any((p) => p.id == panelId)) {
            throw NaiAgentToolError(
              'panel_missing',
              'Panel not found: $panelId',
            );
          }
          wsNotifier.selectPanel(panelId);
        }
        final elementId = optionalString(params, 'element_id');
        if (elementId != null) {
          if (!page.elements.any((e) => e.id == elementId)) {
            throw NaiAgentToolError(
              'element_missing',
              'Element not found: $elementId',
            );
          }
          wsNotifier.selectElement(elementId);
        }
        final strokeId = optionalString(params, 'stroke_id');
        if (strokeId != null) {
          if (!page.strokes.any((s) => s.id == strokeId)) {
            throw NaiAgentToolError(
              'stroke_missing',
              'Stroke not found: $strokeId',
            );
          }
          wsNotifier.selectStroke(strokeId);
        }
        return naiAgentTextResult({
          'ok': true,
          'active_page_id': wsState.project?.activePageId,
          'active_layer_id': wsState.activeLayerId,
          'selected_panel_id': wsState.selectedPanelId,
          'selected_element_id': wsState.selectedElementId,
          'selected_stroke_id': wsState.selectedStrokeId,
        });
      case 'undo':
        assertAllowedKeys(params, {'action', 'steps'});
        ensureNotDragging();
        final steps = optionalInt(params, 'steps', min: 1, max: 50) ?? 1;
        var count = 0;
        while (count < steps && wsState.canUndo) {
          wsNotifier.undo();
          count++;
        }
        if (count > 0) await commitSaveIfNeeded(token);
        return naiAgentTextResult({
          'ok': true,
          'undone_steps': count,
          'can_undo': wsState.canUndo,
          'can_redo': wsState.canRedo,
          'undo_depth': wsNotifier.undoHistoryLength,
          'redo_depth': wsNotifier.redoHistoryLength,
          'active_page_id': wsState.project?.activePageId,
        });
      case 'redo':
        assertAllowedKeys(params, {'action', 'steps'});
        ensureNotDragging();
        final steps = optionalInt(params, 'steps', min: 1, max: 50) ?? 1;
        var count = 0;
        while (count < steps && wsState.canRedo) {
          wsNotifier.redo();
          count++;
        }
        if (count > 0) await commitSaveIfNeeded(token);
        return naiAgentTextResult({
          'ok': true,
          'redone_steps': count,
          'can_undo': wsState.canUndo,
          'can_redo': wsState.canRedo,
          'undo_depth': wsNotifier.undoHistoryLength,
          'redo_depth': wsNotifier.redoHistoryLength,
          'active_page_id': wsState.project?.activePageId,
        });
      case 'save':
        assertAllowedKeys(params, {'action'});
        await wsNotifier.saveNow();
        checkAlive(token);
        return naiAgentTextResult({
          'ok': true,
          'project_id': wsState.project?.id,
          'saved_at': wsState.lastSavedAt?.toIso8601String(),
        });
      default:
        throw NaiAgentToolError(
          'invalid_comic_args',
          'Unsupported comic_state action: $action',
        );
    }
  }

  // ==========================================================================
  // 工具 2：comic_project
  // ==========================================================================

  ComicLayoutType _parseLayout(String? raw, ComicLayoutType fallback) {
    if (raw == null) return fallback;
    final parsed = ComicLayoutType.values.asNameMap()[raw];
    if (parsed == null) {
      throw NaiAgentToolError('invalid_comic_args', 'Invalid layout: $raw');
    }
    return parsed;
  }

  ComicReadingDirection _parseReadingDirection(
    String? raw,
    ComicReadingDirection fallback,
  ) {
    if (raw == null) return fallback;
    final parsed = ComicReadingDirection.values.asNameMap()[raw];
    if (parsed == null) {
      throw NaiAgentToolError(
        'invalid_comic_args',
        'Invalid reading_direction: $raw',
      );
    }
    return parsed;
  }

  ComicTemplate _requireTemplate(String templateId) {
    final tpl = wsState.allTemplates
        .where((t) => t.id == templateId)
        .firstOrNull;
    if (tpl == null) {
      throw NaiAgentToolError(
        'template_missing',
        'Comic template not found: $templateId',
      );
    }
    return tpl;
  }

  Future<Map<String, dynamic>> executeProject(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    await ensureReady(token);
    final action = requireAction(params);
    switch (action) {
      case 'list':
        assertAllowedKeys(params, {'action'});
        final summaries = await projectRepo.listProjects();
        checkAlive(token);
        return naiAgentTextResult({
          'ok': true,
          'active_project_id': wsState.project?.id,
          'projects': [for (final s in summaries) serializeProjectSummary(s)],
        });
      case 'read':
        assertAllowedKeys(params, {'action', 'project_id', 'include_gen_config'});
        final projectId = optionalString(params, 'project_id');
        final includeGen = optionalBool(params, 'include_gen_config') ?? false;
        final active = wsState.project;
        final target = (projectId == null || projectId == active?.id)
            ? active
            : await projectRepo.loadProject(projectId);
        checkAlive(token);
        if (target == null) {
          throw NaiAgentToolError(
            'project_missing',
            'Comic project not found: ${projectId ?? 'active'}',
          );
        }
        return naiAgentTextResult({
          'ok': true,
          'project': serializeProject(target, includeGenConfig: includeGen),
        });
      case 'create':
        assertAllowedKeys(params, {
          'action',
          'title',
          'layout',
          'template_id',
          'reading_direction',
          'width',
          'height',
          'background_color',
        });
        ensureNotDragging();
        final title =
            optionalString(params, 'title', maxLength: 200) ?? '未命名漫画';
        final layout = _parseLayout(
          optionalString(params, 'layout'),
          ComicLayoutType.portrait,
        );
        final dir = _parseReadingDirection(
          optionalString(params, 'reading_direction'),
          ComicReadingDirection.rtl,
        );
        final tplId = optionalString(params, 'template_id') ?? 'hero-top';
        ComicTemplate? customTpl;
        if (tplId != 'blank' && findComicTemplateById(tplId) == null) {
          customTpl = _requireTemplate(tplId);
        }
        await wsNotifier.createProject(
          title: title,
          layout: layout,
          templateId: customTpl == null ? tplId : 'blank',
          readingDirection: dir,
        );
        checkAlive(token);
        if (customTpl != null) {
          wsNotifier.applyTemplate(customTpl);
        }
        final w = optionalInt(params, 'width', min: 64, max: 16384);
        final h = optionalInt(params, 'height', min: 64, max: 16384);
        if (w != null || h != null) {
          final activePage = wsState.activePage;
          if (activePage != null) {
            wsNotifier.resizeActivePage(
              w ?? activePage.width,
              h ?? activePage.height,
            );
          }
        }
        if (params.containsKey('background_color')) {
          final bg = parseColor(params['background_color'])!;
          final activePage = wsState.activePage;
          if (activePage != null) {
            wsNotifier.updatePageProperties(
              activePage.id,
              backgroundColorValue: bg,
            );
          }
        }
        await commitSaveIfNeeded(token);
        final created = requireProject();
        await persistLastProjectId(created.id);
        return naiAgentTextResult({
          'ok': true,
          'project_summary': serializeProjectSummary(created.toSummary()),
          'project': serializeProject(created),
        });
      case 'open':
        assertAllowedKeys(params, {'action', 'project_id'});
        ensureNotDragging();
        final projectId = requireString(params, 'project_id');
        final existing = await projectRepo.loadProject(projectId);
        checkAlive(token);
        if (existing == null) {
          throw NaiAgentToolError(
            'project_missing',
            'Comic project not found: $projectId',
          );
        }
        await wsNotifier.openProject(projectId);
        checkAlive(token);
        final opened = requireProject();
        await persistLastProjectId(opened.id);
        return naiAgentTextResult({
          'ok': true,
          'project_summary': serializeProjectSummary(opened.toSummary()),
          'project': serializeProject(opened),
        });
      case 'update':
        assertAllowedKeys(params, {
          'action',
          'title',
          'reading_direction',
          'width',
          'height',
        });
        ensureNotDragging();
        requireProject();
        final title = optionalString(params, 'title', maxLength: 200);
        final dirRaw = optionalString(params, 'reading_direction');
        final dir = dirRaw == null
            ? null
            : _parseReadingDirection(dirRaw, ComicReadingDirection.rtl);
        final w = optionalInt(params, 'width', min: 64, max: 16384);
        final h = optionalInt(params, 'height', min: 64, max: 16384);
        await wsNotifier.updateProjectSettings(
          title: title,
          readingDirection: dir,
          defaultSinglePageWidth: w,
          defaultSinglePageHeight: h,
        );
        checkAlive(token);
        final updated = requireProject();
        return naiAgentTextResult({
          'ok': true,
          'project_summary': serializeProjectSummary(updated.toSummary()),
          'project': serializeProject(updated),
        });
      case 'delete_project':
        assertAllowedKeys(params, {'action', 'project_id'});
        ensureNotDragging();
        final projectId = requireString(params, 'project_id');
        final summaries = await projectRepo.listProjects();
        checkAlive(token);
        if (!summaries.any((s) => s.id == projectId)) {
          throw NaiAgentToolError(
            'project_missing',
            'Comic project not found: $projectId',
          );
        }
        await wsNotifier.deleteProject(projectId);
        checkAlive(token);
        final nextActive = wsState.project;
        await persistLastProjectId(nextActive?.id);
        return naiAgentTextResult({
          'ok': true,
          'deleted_project_id': projectId,
          'active_project_id': nextActive?.id,
          'project_count': wsState.projects.length,
        });
      case 'import_zip':
        assertAllowedKeys(params, {'action', 'path'});
        ensureNotDragging();
        final relPath = requireString(params, 'path');
        final bytes = await files.read(relPath);
        checkAlive(token);
        try {
          await wsNotifier.importEditableProjectZip(bytes);
        } on FormatException catch (e) {
          throw NaiAgentToolError('invalid_comic_args', e.message);
        }
        checkAlive(token);
        final imported = requireProject();
        await persistLastProjectId(imported.id);
        return naiAgentTextResult({
          'ok': true,
          'project_summary': serializeProjectSummary(imported.toSummary()),
          'project': serializeProject(imported),
        });
      case 'add_page':
        assertAllowedKeys(params, {
          'action',
          'layout',
          'template_id',
          'title',
          'insert_index',
          'width',
          'height',
          'background_color',
          'x',
          'y',
          'mirror_for_rtl',
        });
        ensureNotDragging();
        requireProject();
        final layoutRaw = optionalString(params, 'layout');
        final tplId = optionalString(params, 'template_id');
        final title = optionalString(params, 'title', maxLength: 200);
        final insertIdx = optionalInt(params, 'insert_index', min: 0);
        final posX = optionalDouble(params, 'x');
        final posY = optionalDouble(params, 'y');
        if ((posX == null) != (posY == null)) {
          throw const NaiAgentToolError(
            'invalid_comic_args',
            'Provide both x and y when specifying canvas position',
          );
        }
        final pos = posX != null ? Offset(posX, posY!) : null;
        final mirror = optionalBool(params, 'mirror_for_rtl');

        if (tplId != null && tplId != 'blank') {
          final tpl = _requireTemplate(tplId);
          wsNotifier.addPageFromTemplate(
            tpl,
            mirrorForRtl: mirror,
            worldPosition: pos,
            insertIndex: insertIdx,
            title: title,
          );
          if (layoutRaw != null) {
            final requestedLayout = _parseLayout(
              layoutRaw,
              ComicLayoutType.portrait,
            );
            wsNotifier.changeActivePageLayout(requestedLayout);
          }
        } else {
          final requestedLayout = layoutRaw == null
              ? null
              : _parseLayout(layoutRaw, ComicLayoutType.portrait);
          wsNotifier.addPage(
            layout: requestedLayout,
            templateId: 'blank',
            title: title,
            canvasPosition: pos,
          );
          final created = wsState.activePage;
          if (created != null && insertIdx != null) {
            wsNotifier.reorderPageFromOverview(created.id, insertIdx);
            if (pos != null) {
              wsNotifier.movePageOnOverviewCanvas(created.id, pos);
            }
          }
        }
        final w = optionalInt(params, 'width', min: 64, max: 16384);
        final h = optionalInt(params, 'height', min: 64, max: 16384);
        if (w != null || h != null) {
          final active = wsState.activePage;
          if (active != null) {
            wsNotifier.resizeActivePage(w ?? active.width, h ?? active.height);
          }
        }
        if (params.containsKey('background_color')) {
          final bg = parseColor(params['background_color'])!;
          final active = wsState.activePage;
          if (active != null) {
            wsNotifier.updatePageProperties(active.id, backgroundColorValue: bg);
          }
        }
        await commitSaveIfNeeded(token);
        final page = resolveTargetPage(null);
        return naiAgentTextResult({
          'ok': true,
          'page': serializePage(page),
          'page_count': wsState.project?.pages.length ?? 0,
        });
      case 'duplicate_page':
        assertAllowedKeys(params, {'action', 'page_id'});
        ensureNotDragging();
        final src = resolveTargetPage(optionalString(params, 'page_id'));
        wsNotifier.duplicatePage(src.id);
        await commitSaveIfNeeded(token);
        final copy = resolveTargetPage(null);
        return naiAgentTextResult({
          'ok': true,
          'page': serializePage(copy),
          'page_count': wsState.project?.pages.length ?? 0,
        });
      case 'update_page':
        assertAllowedKeys(params, {
          'action',
          'page_id',
          'title',
          'layout',
          'width',
          'height',
          'background_color',
          'reading_direction',
          'split_spread_on_export',
          'x',
          'y',
          'clear_position',
        });
        ensureNotDragging();
        final target = resolveTargetPage(
          optionalString(params, 'page_id'),
          activateForEdit: true,
        );
        final layoutRaw = optionalString(params, 'layout');
        if (layoutRaw != null) {
          wsNotifier.changeActivePageLayout(
            _parseLayout(layoutRaw, target.layout),
          );
        }
        final w = optionalInt(params, 'width', min: 64, max: 16384);
        final h = optionalInt(params, 'height', min: 64, max: 16384);
        if (w != null || h != null) {
          final cur = resolveTargetPage(target.id);
          wsNotifier.resizeActivePage(w ?? cur.width, h ?? cur.height);
        }
        final title = optionalString(params, 'title', maxLength: 200);
        final bgColor = params.containsKey('background_color')
            ? parseColor(params['background_color'])
            : null;
        final splitSpread = optionalBool(params, 'split_spread_on_export');
        final dirRaw = optionalString(params, 'reading_direction');
        final dir = dirRaw == null
            ? null
            : _parseReadingDirection(dirRaw, target.readingDirection);
        final clearPos = optionalBool(params, 'clear_position') ?? false;
        final posX = optionalDouble(params, 'x');
        final posY = optionalDouble(params, 'y');
        if ((posX == null) != (posY == null)) {
          throw const NaiAgentToolError(
            'invalid_comic_args',
            'Provide both x and y when updating page canvas position',
          );
        }
        final pos = posX != null ? Offset(posX, posY!) : null;
        if (title != null ||
            bgColor != null ||
            splitSpread != null ||
            dir != null ||
            pos != null ||
            clearPos) {
          wsNotifier.updatePageProperties(
            target.id,
            title: title,
            backgroundColorValue: bgColor,
            splitSpreadOnExport: splitSpread,
            readingDirection: dir,
            canvasPosition: pos,
            clearCanvasPosition: clearPos,
          );
        }
        await commitSaveIfNeeded(token);
        final updated = resolveTargetPage(target.id);
        return naiAgentTextResult({
          'ok': true,
          'page': serializePage(updated),
        });
      case 'select_page':
        assertAllowedKeys(params, {'action', 'page_id'});
        ensureNotDragging();
        final pageId = requireString(params, 'page_id');
        final page = resolveTargetPage(pageId, activateForEdit: true);
        await commitSaveIfNeeded(token);
        return naiAgentTextResult({
          'ok': true,
          'active_page_id': page.id,
          'page': serializePage(page),
        });
      case 'reorder_page':
        assertAllowedKeys(params, {'action', 'page_id', 'insert_index', 'delta'});
        ensureNotDragging();
        final target = resolveTargetPage(optionalString(params, 'page_id'));
        final insertIdx = optionalInt(params, 'insert_index', min: 0);
        final delta = optionalInt(params, 'delta');
        if (insertIdx == null && delta == null) {
          throw const NaiAgentToolError(
            'invalid_comic_args',
            'Provide insert_index or delta for reorder_page',
          );
        }
        if (insertIdx != null) {
          wsNotifier.reorderPageFromOverview(target.id, insertIdx);
        } else {
          wsNotifier.reorderPage(target.id, delta!);
        }
        await commitSaveIfNeeded(token);
        final project = requireProject();
        return naiAgentTextResult({
          'ok': true,
          'page_order': [
            for (final p in project.pages)
              {'id': p.id, 'title': p.title, 'order': p.order},
          ],
        });
      case 'set_page_position':
        assertAllowedKeys(params, {
          'action',
          'page_id',
          'x',
          'y',
          'clear_position',
        });
        ensureNotDragging();
        final target = resolveTargetPage(optionalString(params, 'page_id'));
        if (optionalBool(params, 'clear_position') == true) {
          wsNotifier.updatePageProperties(target.id, clearCanvasPosition: true);
        } else {
          final x = requireDouble(params, 'x');
          final y = requireDouble(params, 'y');
          wsNotifier.movePageOnOverviewCanvas(target.id, Offset(x, y));
        }
        await commitSaveIfNeeded(token);
        final updated = resolveTargetPage(target.id);
        return naiAgentTextResult({
          'ok': true,
          'page_id': updated.id,
          'canvas_position': updated.canvasPosition == null
              ? null
              : {
                  'x': updated.canvasPosition!.dx,
                  'y': updated.canvasPosition!.dy,
                },
        });
      case 'reset_overview_positions':
        assertAllowedKeys(params, {'action'});
        ensureNotDragging();
        wsNotifier.resetAllPageOverviewPositions();
        await commitSaveIfNeeded(token);
        return naiAgentTextResult({'ok': true, ...buildStateSummary()});
      case 'delete_page':
        assertAllowedKeys(params, {'action', 'page_id'});
        ensureNotDragging();
        final project = requireProject();
        final target = resolveTargetPage(optionalString(params, 'page_id'));
        if (project.pages.length <= 1) {
          throw const NaiAgentToolError(
            'page_missing',
            'Cannot delete the last remaining page in a project',
          );
        }
        wsNotifier.deletePage(target.id);
        await commitSaveIfNeeded(token);
        return naiAgentTextResult({
          'ok': true,
          'deleted_page_id': target.id,
          'active_page_id': wsState.project?.activePageId,
          'page_count': wsState.project?.pages.length ?? 0,
        });
      case 'apply_template':
        assertAllowedKeys(params, {
          'action',
          'page_id',
          'template_id',
          'section',
          'gutter',
          'mirror_for_rtl',
        });
        ensureNotDragging();
        final page = resolveTargetPage(
          optionalString(params, 'page_id'),
          activateForEdit: true,
        );
        final tpl = _requireTemplate(requireString(params, 'template_id'));
        final section = optionalInt(params, 'section', min: -1, max: 1);
        final gutter = optionalDouble(params, 'gutter', min: 0, max: 48);
        final mirror = optionalBool(params, 'mirror_for_rtl');
        if (section != null && section >= 0) {
          wsNotifier.setActiveSection(section);
        }
        wsNotifier.applyTemplate(
          tpl,
          gutterOverride: gutter,
          mirrorForRtl: mirror,
          sectionOverride: section,
        );
        await commitSaveIfNeeded(token);
        final updated = resolveTargetPage(page.id);
        return naiAgentTextResult({
          'ok': true,
          'template_id': tpl.id,
          'page': serializePage(updated),
        });
      case 'replace_with_template':
        assertAllowedKeys(params, {
          'action',
          'page_id',
          'template_id',
          'mirror_for_rtl',
        });
        ensureNotDragging();
        final page = resolveTargetPage(
          optionalString(params, 'page_id'),
          activateForEdit: true,
        );
        final tpl = _requireTemplate(requireString(params, 'template_id'));
        final mirror = optionalBool(params, 'mirror_for_rtl');
        final result = wsNotifier.replacePageWithTemplate(
          page.id,
          tpl,
          mirrorForRtl: mirror,
        );
        if (result == null) {
          throw const NaiAgentToolError(
            'page_missing',
            'Failed to replace page with template',
          );
        }
        await commitSaveIfNeeded(token);
        final updated = resolveTargetPage(page.id);
        return naiAgentTextResult({
          'ok': true,
          'replace_result': {
            'page_id': result.pageId,
            'migrated_count': result.migratedCount,
            'overflow_overlay_count': result.overflowOverlayCount,
            'new_panel_count': result.newPanelCount,
          },
          'page': serializePage(updated),
        });
      case 'add_template_overlay':
        assertAllowedKeys(params, {
          'action',
          'page_id',
          'template_id',
          'mirror_for_rtl',
        });
        ensureNotDragging();
        final page = resolveTargetPage(
          optionalString(params, 'page_id'),
          activateForEdit: true,
        );
        final tpl = _requireTemplate(requireString(params, 'template_id'));
        final mirror = optionalBool(params, 'mirror_for_rtl');
        final layer = wsNotifier.addTemplateAsOverlayLayer(
          page.id,
          tpl,
          mirrorForRtl: mirror,
        );
        if (layer == null) {
          throw const NaiAgentToolError(
            'template_missing',
            'Template has no panels to add as overlay',
          );
        }
        await commitSaveIfNeeded(token);
        final updated = resolveTargetPage(page.id);
        final addedPanelIds = updated.panels
            .where((p) => p.layerId == layer.id)
            .map((p) => p.id)
            .toList();
        return naiAgentTextResult({
          'ok': true,
          'overlay_layer': {
            ...serializeLayer(layer, updated),
            'panel_ids': addedPanelIds,
          },
          'page': serializePage(updated),
        });
      default:
        throw NaiAgentToolError(
          'invalid_comic_args',
          'Unsupported comic_project action: $action',
        );
    }
  }

  // ==========================================================================
  // 工具 3：comic_layer
  // ==========================================================================

  ComicLayerKind _parseLayerKind(String? raw, ComicLayerKind fallback) {
    if (raw == null) return fallback;
    final parsed = ComicLayerKind.values.asNameMap()[raw];
    if (parsed == null) {
      throw NaiAgentToolError('invalid_comic_args', 'Invalid layer kind: $raw');
    }
    return parsed;
  }

  Future<Map<String, dynamic>> executeLayer(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    await ensureReady(token);
    final action = requireAction(params);
    switch (action) {
      case 'list':
        assertAllowedKeys(params, {'action', 'page_id'});
        final page = resolveTargetPage(optionalString(params, 'page_id'));
        return naiAgentTextResult({
          'ok': true,
          'page_id': page.id,
          'active_layer_id': wsState.activeLayerId,
          'layers': [for (final l in page.layers) serializeLayer(l, page)],
          'strokes': [for (final s in page.strokes) serializeStroke(s)],
        });
      case 'create':
        assertAllowedKeys(params, {
          'action',
          'page_id',
          'name',
          'kind',
          'visible',
          'locked',
          'opacity',
        });
        ensureNotDragging();
        final page = resolveTargetPage(
          optionalString(params, 'page_id'),
          activateForEdit: true,
        );
        final name = optionalString(params, 'name', maxLength: 120) ?? '';
        final kind = _parseLayerKind(
          optionalString(params, 'kind'),
          ComicLayerKind.drawing,
        );
        final layer = wsNotifier.addLayerReturning(name, kind: kind);
        if (layer == null) {
          throw const NaiAgentToolError('page_missing', 'No active comic page');
        }
        final visible = optionalBool(params, 'visible');
        final locked = optionalBool(params, 'locked');
        final opacity = optionalDouble(params, 'opacity', min: 0, max: 1);
        if (visible != null || locked != null || opacity != null) {
          wsNotifier.updateLayer(
            layer.id,
            visible: visible,
            locked: locked,
            opacity: opacity,
          );
        }
        await commitSaveIfNeeded(token);
        final updatedPage = resolveTargetPage(page.id);
        final finalLayer = updatedPage.layers.firstWhere(
          (l) => l.id == layer.id,
        );
        return naiAgentTextResult({
          'ok': true,
          'page_id': updatedPage.id,
          'layer': serializeLayer(finalLayer, updatedPage),
        });
      case 'update':
        assertAllowedKeys(params, {
          'action',
          'page_id',
          'layer_id',
          'name',
          'kind',
          'visible',
          'locked',
          'opacity',
        });
        ensureNotDragging();
        final page = resolveTargetPage(
          optionalString(params, 'page_id'),
          activateForEdit: true,
        );
        final layerId = requireString(params, 'layer_id');
        if (!page.layers.any((l) => l.id == layerId)) {
          throw NaiAgentToolError('layer_missing', 'Layer not found: $layerId');
        }
        final name = optionalString(params, 'name', maxLength: 120);
        final kindRaw = optionalString(params, 'kind');
        final kind = kindRaw == null
            ? null
            : _parseLayerKind(kindRaw, ComicLayerKind.drawing);
        final visible = optionalBool(params, 'visible');
        final locked = optionalBool(params, 'locked');
        final opacity = optionalDouble(params, 'opacity', min: 0, max: 1);
        wsNotifier.updateLayer(
          layerId,
          name: name,
          kind: kind,
          visible: visible,
          locked: locked,
          opacity: opacity,
        );
        await commitSaveIfNeeded(token);
        final updatedPage = resolveTargetPage(page.id);
        final updatedLayer = updatedPage.layers.firstWhere(
          (l) => l.id == layerId,
        );
        return naiAgentTextResult({
          'ok': true,
          'page_id': updatedPage.id,
          'layer': serializeLayer(updatedLayer, updatedPage),
        });
      case 'select':
        assertAllowedKeys(params, {'action', 'page_id', 'layer_id'});
        ensureNotDragging();
        final page = resolveTargetPage(
          optionalString(params, 'page_id'),
          activateForEdit: true,
        );
        final layerId = requireString(params, 'layer_id');
        if (!page.layers.any((l) => l.id == layerId)) {
          throw NaiAgentToolError('layer_missing', 'Layer not found: $layerId');
        }
        wsNotifier.selectLayer(layerId);
        return naiAgentTextResult({
          'ok': true,
          'page_id': page.id,
          'active_layer_id': wsState.activeLayerId,
        });
      case 'reorder':
        assertAllowedKeys(params, {
          'action',
          'page_id',
          'layer_id',
          'target_index',
          'direction',
        });
        ensureNotDragging();
        final page = resolveTargetPage(
          optionalString(params, 'page_id'),
          activateForEdit: true,
        );
        final layerId = requireString(params, 'layer_id');
        if (!page.layers.any((l) => l.id == layerId)) {
          throw NaiAgentToolError('layer_missing', 'Layer not found: $layerId');
        }
        final targetIndex = optionalInt(params, 'target_index', min: 0);
        final direction = optionalInt(params, 'direction');
        if (targetIndex == null && direction == null) {
          throw const NaiAgentToolError(
            'invalid_comic_args',
            'Provide target_index or direction for layer reorder',
          );
        }
        if (targetIndex != null) {
          wsNotifier.reorderLayerTo(layerId, targetIndex);
        } else {
          wsNotifier.reorderLayer(layerId, direction!);
        }
        await commitSaveIfNeeded(token);
        final updatedPage = resolveTargetPage(page.id);
        return naiAgentTextResult({
          'ok': true,
          'page_id': updatedPage.id,
          'layers': [
            for (final l in updatedPage.layers) serializeLayer(l, updatedPage),
          ],
        });
      case 'merge_down':
        assertAllowedKeys(params, {'action', 'page_id', 'layer_id'});
        ensureNotDragging();
        final page = resolveTargetPage(
          optionalString(params, 'page_id'),
          activateForEdit: true,
        );
        final layerId = requireString(params, 'layer_id');
        final idx = page.layers.indexWhere((l) => l.id == layerId);
        if (idx < 0) {
          throw NaiAgentToolError('layer_missing', 'Layer not found: $layerId');
        }
        if (idx == 0) {
          throw const NaiAgentToolError(
            'invalid_comic_args',
            'Cannot merge down the bottommost layer',
          );
        }
        final src = page.layers[idx];
        final dst = page.layers[idx - 1];
        if (src.locked || dst.locked) {
          throw const NaiAgentToolError(
            'layer_locked',
            'Cannot merge locked layers',
          );
        }
        if (src.visible != dst.visible) {
          throw const NaiAgentToolError(
            'layer_locked',
            'Source and target layers must share the same visibility to merge',
          );
        }
        wsNotifier.mergeLayerDown(layerId);
        await commitSaveIfNeeded(token);
        final updatedPage = resolveTargetPage(page.id);
        return naiAgentTextResult({
          'ok': true,
          'page_id': updatedPage.id,
          'merged_into_layer_id': dst.id,
          'layers': [
            for (final l in updatedPage.layers) serializeLayer(l, updatedPage),
          ],
        });
      case 'delete_layer':
        assertAllowedKeys(params, {'action', 'page_id', 'layer_id', 'force'});
        ensureNotDragging();
        final page = resolveTargetPage(
          optionalString(params, 'page_id'),
          activateForEdit: true,
        );
        final layerId = requireString(params, 'layer_id');
        if (!page.layers.any((l) => l.id == layerId)) {
          throw NaiAgentToolError('layer_missing', 'Layer not found: $layerId');
        }
        if (page.layers.length <= 1) {
          throw const NaiAgentToolError(
            'layer_not_empty',
            'Cannot delete the only layer on a page',
          );
        }
        final force = optionalBool(params, 'force') ?? false;
        final deleted = wsNotifier.deleteLayer(layerId, force: force);
        if (!deleted) {
          throw const NaiAgentToolError(
            'layer_not_empty',
            'Layer is not empty; pass force: true to delete layer with its contents',
          );
        }
        await commitSaveIfNeeded(token);
        final updatedPage = resolveTargetPage(page.id);
        return naiAgentTextResult({
          'ok': true,
          'page_id': updatedPage.id,
          'deleted_layer_id': layerId,
          'layers': [
            for (final l in updatedPage.layers) serializeLayer(l, updatedPage),
          ],
        });
      case 'add_stroke':
        assertAllowedKeys(params, {
          'action',
          'page_id',
          'layer_id',
          'points',
          'is_eraser',
          'color',
          'stroke_width',
          'opacity',
        });
        ensureNotDragging();
        final page = resolveTargetPage(
          optionalString(params, 'page_id'),
          activateForEdit: true,
        );
        final points = parsePoints(
          params['points'],
          'points',
          minItems: 1,
          maxItems: 2000,
        );
        final layerId = optionalString(params, 'layer_id');
        if (layerId != null) {
          requireEditableLayer(page, layerId);
        } else {
          final fallback =
              page.layers
                  .where((l) => l.id == wsState.activeLayerId)
                  .firstOrNull ??
              page.layers.lastOrNull;
          if (fallback == null) {
            throw const NaiAgentToolError(
              'layer_missing',
              'No available layer on page',
            );
          }
          if (!fallback.visible || fallback.locked) {
            throw NaiAgentToolError(
              'layer_locked',
              'Active layer "${fallback.name}" is hidden or locked',
            );
          }
        }
        final isEraser = optionalBool(params, 'is_eraser') ?? false;
        final colorVal = params.containsKey('color')
            ? parseColor(params['color'])
            : null;
        final width = optionalDouble(params, 'stroke_width', min: 1, max: 128);
        final opacity =
            optionalDouble(params, 'opacity', min: 0, max: 1) ?? 1.0;
        final stroke = wsNotifier.addCustomStroke(
          points: points,
          layerId: layerId,
          isEraser: isEraser,
          colorValue: colorVal,
          strokeWidth: width,
          opacity: opacity,
        );
        if (stroke == null) {
          throw const NaiAgentToolError(
            'layer_locked',
            'Unable to add stroke to target layer',
          );
        }
        await commitSaveIfNeeded(token);
        return naiAgentTextResult({
          'ok': true,
          'page_id': page.id,
          'stroke': serializeStroke(stroke),
        });
      case 'update_stroke':
        assertAllowedKeys(params, {
          'action',
          'page_id',
          'stroke_id',
          'layer_id',
          'points',
          'is_eraser',
          'color',
          'stroke_width',
          'opacity',
          'order',
        });
        ensureNotDragging();
        final page = resolveTargetPage(
          optionalString(params, 'page_id'),
          activateForEdit: true,
        );
        final strokeId = requireString(params, 'stroke_id');
        if (!page.strokes.any((s) => s.id == strokeId)) {
          throw NaiAgentToolError(
            'stroke_missing',
            'Stroke not found: $strokeId',
          );
        }
        final layerId = optionalString(params, 'layer_id');
        if (layerId != null) {
          requireEditableLayer(page, layerId);
        }
        final points = params.containsKey('points')
            ? parsePoints(
                params['points'],
                'points',
                minItems: 1,
                maxItems: 2000,
              )
            : null;
        final isEraser = optionalBool(params, 'is_eraser');
        final colorVal = params.containsKey('color')
            ? parseColor(params['color'])
            : null;
        final width = optionalDouble(params, 'stroke_width', min: 1, max: 128);
        final opacity = optionalDouble(params, 'opacity', min: 0, max: 1);
        final order = optionalDouble(params, 'order');
        final updated = wsNotifier.updateStroke(
          strokeId,
          (cur) => cur.copyWith(
            layerId: layerId ?? cur.layerId,
            points: points ?? cur.points,
            isEraser: isEraser ?? cur.isEraser,
            colorValue: colorVal ?? cur.colorValue,
            strokeWidth: width ?? cur.strokeWidth,
            opacity: opacity ?? cur.opacity,
            order: order ?? cur.order,
          ),
        );
        if (updated == null) {
          throw NaiAgentToolError(
            'stroke_missing',
            'Stroke not found: $strokeId',
          );
        }
        await commitSaveIfNeeded(token);
        return naiAgentTextResult({
          'ok': true,
          'page_id': page.id,
          'stroke': serializeStroke(updated),
        });
      case 'delete_stroke':
        assertAllowedKeys(params, {'action', 'page_id', 'stroke_id'});
        ensureNotDragging();
        final page = resolveTargetPage(
          optionalString(params, 'page_id'),
          activateForEdit: true,
        );
        final strokeId = requireString(params, 'stroke_id');
        if (!wsNotifier.deleteStroke(strokeId)) {
          throw NaiAgentToolError(
            'stroke_missing',
            'Stroke not found: $strokeId',
          );
        }
        await commitSaveIfNeeded(token);
        return naiAgentTextResult({
          'ok': true,
          'page_id': page.id,
          'deleted_stroke_id': strokeId,
        });
      default:
        throw NaiAgentToolError(
          'invalid_comic_args',
          'Unsupported comic_layer action: $action',
        );
    }
  }

  // ==========================================================================
  // 工具 6：comic_color
  // ==========================================================================

  static const Set<String> _validColorTargets = {
    'page_background',
    'panel_border',
    'bubble_fill',
    'bubble_stroke',
    'text',
    'text_stroke',
    'text_glow',
    'text_bg',
    'sticker_tint',
    'stroke',
  };

  Future<Map<String, dynamic>> executeColor(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    await ensureReady(token);
    final action = requireAction(params);
    switch (action) {
      case 'palette':
        assertAllowedKeys(params, {'action'});
        final recent = readRecentColors();
        return naiAgentTextResult({
          'ok': true,
          'manga_palette': [
            for (final item in ComicColorPresets.mangaPalette)
              {
                'name': item.name,
                'hex': formatColorHex(item.value),
                'argb': item.value,
              },
          ],
          'recent_colors': [
            for (final v in recent) {'hex': formatColorHex(v), 'argb': v},
          ],
          'brush': {
            'color': formatColorHex(wsState.brushColorValue),
            'argb': wsState.brushColorValue,
            'width': wsState.brushWidth,
          },
        });
      case 'sample_pixel':
        assertAllowedKeys(params, {'action', 'page_id', 'points', 'x', 'y'});
        final project = requireProject();
        final page = resolveTargetPage(optionalString(params, 'page_id'));
        final List<Offset> pts;
        if (params.containsKey('points')) {
          pts = parsePoints(
            params['points'],
            'points',
            minItems: 1,
            maxItems: 64,
          );
        } else {
          final x = requireDouble(params, 'x');
          final y = requireDouble(params, 'y');
          pts = [Offset(x, y)];
        }
        await fontNotifier.ensureLoaded();
        checkAlive(token);
        try {
          final sampled = await exportService.samplePagePixels(
            project.id,
            page,
            pts,
          );
          checkAlive(token);
          return naiAgentTextResult({
            'ok': true,
            'page_id': page.id,
            'width': page.width,
            'height': page.height,
            'samples': [
              for (final s in sampled)
                {
                  'x': s.x,
                  'y': s.y,
                  'hex': formatColorHex(s.argb),
                  'argb': s.argb,
                  'r': s.r,
                  'g': s.g,
                  'b': s.b,
                  'a': s.a,
                },
            ],
          });
        } catch (e) {
          if (e is NaiAgentToolError) rethrow;
          throw NaiAgentToolError('export_failed', 'Pixel sampling failed: $e');
        }
      case 'record_recent':
        assertAllowedKeys(params, {'action', 'color'});
        final colorVal = parseColor(params['color'])!;
        final recent = await recordRecentColor(colorVal);
        return naiAgentTextResult({
          'ok': true,
          'recorded': {'hex': formatColorHex(colorVal), 'argb': colorVal},
          'recent_colors': [
            for (final v in recent) {'hex': formatColorHex(v), 'argb': v},
          ],
        });
      case 'set_brush':
        assertAllowedKeys(params, {
          'action',
          'color',
          'brush_width',
          'record_recent',
        });
        ensureNotDragging();
        final colorVal = params.containsKey('color')
            ? parseColor(params['color'])
            : null;
        final width = optionalDouble(params, 'brush_width', min: 1, max: 64);
        if (colorVal == null && width == null) {
          throw const NaiAgentToolError(
            'invalid_comic_args',
            'Provide color and/or brush_width for set_brush',
          );
        }
        if (colorVal != null) {
          wsNotifier.setBrushColor(colorVal);
          if (optionalBool(params, 'record_recent') ?? true) {
            await recordRecentColor(colorVal);
          }
        }
        if (width != null) {
          wsNotifier.setBrushWidth(width);
        }
        return naiAgentTextResult({
          'ok': true,
          'brush': {
            'color': formatColorHex(wsState.brushColorValue),
            'argb': wsState.brushColorValue,
            'width': wsState.brushWidth,
          },
        });
      case 'apply':
        return _applyColor(params, token, isBatch: false);
      case 'batch_recolor':
        return _applyColor(params, token, isBatch: true);
      default:
        throw NaiAgentToolError(
          'invalid_comic_args',
          'Unsupported comic_color action: $action',
        );
    }
  }

  Future<Map<String, dynamic>> _applyColor(
    Map<String, dynamic> params,
    NaiAgentCancellation token, {
    required bool isBatch,
  }) async {
    assertAllowedKeys(params, {
      'action',
      'page_id',
      'target_type',
      if (!isBatch) 'target_id',
      if (isBatch) 'target_ids',
      'color',
      'has_fill',
      'glow_enabled',
      'stroke_width',
      'record_recent',
    });
    ensureNotDragging();
    final page = resolveTargetPage(
      optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final targetType = requireString(params, 'target_type');
    if (!_validColorTargets.contains(targetType)) {
      throw NaiAgentToolError(
        'invalid_comic_args',
        'Invalid target_type: $targetType',
      );
    }
    final allowClear =
        targetType == 'sticker_tint' || targetType == 'text_bg';
    final hasColor = params.containsKey('color');
    final int? colorVal = hasColor
        ? parseColor(params['color'], allowNull: allowClear)
        : null;
    final hasFill = optionalBool(params, 'has_fill');
    final glowEnabled = optionalBool(params, 'glow_enabled');
    final strokeWidth = optionalDouble(
      params,
      'stroke_width',
      min: 0,
      max: 128,
    );
    if (!hasColor &&
        hasFill == null &&
        glowEnabled == null &&
        strokeWidth == null) {
      throw const NaiAgentToolError(
        'invalid_comic_args',
        'Provide color, has_fill, glow_enabled, or stroke_width',
      );
    }

    final updatedIds = <String>[];
    if (targetType == 'page_background') {
      if (colorVal == null) {
        throw const NaiAgentToolError(
          'invalid_color',
          'page_background requires a non-null color',
        );
      }
      wsNotifier.updatePageProperties(page.id, backgroundColorValue: colorVal);
      updatedIds.add(page.id);
    } else {
      final Set<String>? explicitIds;
      if (!isBatch) {
        explicitIds = {requireString(params, 'target_id')};
      } else if (params['target_ids'] != null) {
        final rawIds = params['target_ids'];
        if (rawIds is! List || rawIds.length > 200) {
          throw const NaiAgentToolError(
            'invalid_comic_args',
            'target_ids must be an array of at most 200 string IDs',
          );
        }
        explicitIds = {
          for (final item in rawIds)
            if (item is String && item.isNotEmpty)
              item
            else
              throw const NaiAgentToolError(
                'invalid_comic_args',
                'target_ids must contain non-empty strings',
              ),
        };
      } else {
        explicitIds = null;
      }

      if (targetType == 'panel_border') {
        final targets = explicitIds == null
            ? page.panels
            : page.panels.where((p) => explicitIds!.contains(p.id)).toList();
        if (!isBatch && targets.isEmpty) {
          throw NaiAgentToolError(
            'panel_missing',
            'Panel not found: ${explicitIds!.first}',
          );
        }
        for (final p in targets) {
          wsNotifier.updatePanel(
            p.id,
            (cur) => cur.copyWith(
              borderColorValue: colorVal ?? cur.borderColorValue,
              borderWidth: strokeWidth?.clamp(0.0, 20.0) ?? cur.borderWidth,
            ),
            coalesceUndo: isBatch,
          );
          updatedIds.add(p.id);
        }
      } else if (targetType == 'stroke') {
        final targets = explicitIds == null
            ? page.strokes
            : page.strokes.where((s) => explicitIds!.contains(s.id)).toList();
        if (!isBatch && targets.isEmpty) {
          throw NaiAgentToolError(
            'stroke_missing',
            'Stroke not found: ${explicitIds!.first}',
          );
        }
        for (final s in targets) {
          wsNotifier.updateStroke(
            s.id,
            (cur) => cur.copyWith(
              colorValue: colorVal ?? cur.colorValue,
              strokeWidth: strokeWidth?.clamp(1.0, 128.0) ?? cur.strokeWidth,
            ),
          );
          updatedIds.add(s.id);
        }
      } else {
        bool matchesElement(ComicElement e) => switch (targetType) {
          'bubble_fill' || 'bubble_stroke' => e.kind == ComicElementKind.bubble,
          'sticker_tint' => e.kind == ComicElementKind.sticker,
          'text' || 'text_stroke' || 'text_glow' || 'text_bg' =>
            e.kind == ComicElementKind.bubble ||
                e.kind == ComicElementKind.text,
          _ => false,
        };
        final candidates = explicitIds == null
            ? page.elements.where(matchesElement).toList()
            : page.elements
                  .where((e) => explicitIds!.contains(e.id) && matchesElement(e))
                  .toList();
        if (!isBatch && candidates.isEmpty) {
          throw NaiAgentToolError(
            'element_missing',
            'Matching element not found for $targetType: ${explicitIds!.first}',
          );
        }
        for (final el in candidates) {
          wsNotifier.updateElement(
            el.id,
            (cur) {
              switch (targetType) {
                case 'bubble_fill':
                  final spec = cur.bubble ?? const SpeechBubbleSpec();
                  return cur.copyWith(
                    bubble: spec.copyWith(
                      fillColorValue: colorVal ?? spec.fillColorValue,
                      hasFill: hasFill ?? spec.hasFill,
                    ),
                  );
                case 'bubble_stroke':
                  final spec = cur.bubble ?? const SpeechBubbleSpec();
                  return cur.copyWith(
                    bubble: spec.copyWith(
                      strokeColorValue: colorVal ?? spec.strokeColorValue,
                      strokeWidth:
                          strokeWidth?.clamp(0.0, 32.0) ?? spec.strokeWidth,
                    ),
                  );
                case 'text':
                  return cur.copyWith(
                    textColorValue: colorVal ?? cur.textColorValue,
                  );
                case 'text_stroke':
                  return cur.copyWith(
                    textStrokeColorValue: colorVal ?? cur.textStrokeColorValue,
                    textStrokeWidth:
                        strokeWidth?.clamp(0.0, 40.0) ?? cur.textStrokeWidth,
                  );
                case 'text_glow':
                  return cur.copyWith(
                    glowColorValue: colorVal ?? cur.glowColorValue,
                    glowEnabled: glowEnabled ?? (colorVal != null ? true : cur.glowEnabled),
                  );
                case 'text_bg':
                  return cur.copyWith(
                    textBgColorValue: colorVal,
                    clearTextBgColor: hasColor && colorVal == null,
                  );
                case 'sticker_tint':
                  return cur.copyWith(
                    tintColorValue: colorVal,
                    clearTintColor: hasColor && colorVal == null,
                  );
                default:
                  return cur;
              }
            },
            coalesceUndo: isBatch,
          );
          updatedIds.add(el.id);
        }
      }
    }

    if (colorVal != null && (optionalBool(params, 'record_recent') ?? true)) {
      await recordRecentColor(colorVal);
    }
    await commitSaveIfNeeded(token);
    return naiAgentTextResult({
      'ok': true,
      'page_id': page.id,
      'target_type': targetType,
      'color': colorVal == null ? null : formatColorHex(colorVal),
      'updated_count': updatedIds.length,
      'updated_ids': updatedIds,
    });
  }

  // ==========================================================================
  // 工具 8：comic_export
  // ==========================================================================

  Future<Map<String, dynamic>> executeExport(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    await ensureReady(token);
    final action = requireAction(params);
    switch (action) {
      case 'preview_page':
        assertAllowedKeys(params, {
          'action',
          'project_id',
          'page_id',
          'scale',
          'split_spread',
          'include_image',
        });
        final target = await _resolveExportProjectAndPage(params, token);
        final scale =
            optionalDouble(params, 'scale', min: 0.25, max: 4.0) ?? 0.5;
        final includeImage = optionalBool(params, 'include_image') ?? true;
        await fontNotifier.ensureLoaded();
        checkAlive(token);
        try {
          final png = await exportService.exportPagePng(
            target.project.id,
            target.page,
            scale: scale,
          );
          checkAlive(token);
          final dims = NaiResolutionAdapter.readImageSize(png);
          return await buildImagePreviewResult(
            {
              'ok': true,
              'project_id': target.project.id,
              'page_id': target.page.id,
              'width': dims?.$1 ?? (target.page.width * scale).round(),
              'height': dims?.$2 ?? (target.page.height * scale).round(),
              'scale': scale,
              'png_bytes': png.length,
            },
            png,
            includeImage: includeImage,
            token: token,
          );
        } catch (e) {
          if (e is NaiAgentToolError) rethrow;
          throw NaiAgentToolError('export_failed', 'Preview render failed: $e');
        }
      case 'export_page_png':
        assertAllowedKeys(params, {
          'action',
          'project_id',
          'page_id',
          'scale',
          'split_spread',
          'include_image',
          'file_name',
        });
        final target = await _resolveExportProjectAndPage(params, token);
        final scale =
            optionalDouble(params, 'scale', min: 0.25, max: 4.0) ?? 1.0;
        final splitSpread =
            optionalBool(params, 'split_spread') ??
            target.page.splitSpreadOnExport;
        final includeImage = optionalBool(params, 'include_image') ?? false;
        final baseName = optionalString(params, 'file_name', maxLength: 160);
        await fontNotifier.ensureLoaded();
        checkAlive(token);
        try {
          final effectivePage = target.page.copyWith(
            splitSpreadOnExport: splitSpread,
          );
          final pngs = await exportService.exportPageSplitPngs(
            target.project.id,
            effectivePage,
            scale: scale,
          );
          checkAlive(token);
          final root = await workspace.resolveSymbolicLinks();
          final exportedFiles = <Map<String, dynamic>>[];
          for (var i = 0; i < pngs.length; i++) {
            final bytes = pngs[i];
            final defaultName = pngs.length == 1
                ? 'page_${target.page.order + 1}.png'
                : 'page_${target.page.order + 1}_${i + 1}.png';
            final fileName = baseName == null
                ? defaultName
                : (pngs.length == 1
                      ? sanitizeExportName(baseName, defaultName, '.png')
                      : sanitizeExportName(
                          '${p.basenameWithoutExtension(baseName)}_${i + 1}',
                          defaultName,
                          '.png',
                        ));
            final rel = await files.export(
              fileName,
              bytes,
              () => checkAlive(token),
            );
            final dims = NaiResolutionAdapter.readImageSize(bytes);
            exportedFiles.add({
              'path': rel.replaceAll('\\', '/'),
              'absolute_path': p.join(root, rel),
              'width': dims?.$1 ?? 0,
              'height': dims?.$2 ?? 0,
              'bytes': bytes.length,
            });
          }
          final details = {
            'ok': true,
            'project_id': target.project.id,
            'page_id': target.page.id,
            'scale': scale,
            'split_count': exportedFiles.length,
            'files': exportedFiles,
          };
          return await buildImagePreviewResult(
            details,
            pngs.first,
            includeImage: includeImage,
            token: token,
          );
        } catch (e) {
          if (e is NaiAgentToolError) rethrow;
          throw NaiAgentToolError('export_failed', 'PNG export failed: $e');
        }
      case 'export_all_zip':
        assertAllowedKeys(params, {
          'action',
          'project_id',
          'scale',
          'file_name',
        });
        final project = await _resolveExportProject(params, token);
        final scale =
            optionalDouble(params, 'scale', min: 0.25, max: 4.0) ?? 1.0;
        final baseName = optionalString(params, 'file_name', maxLength: 160);
        await fontNotifier.ensureLoaded();
        checkAlive(token);
        try {
          final zipBytes = await exportService.exportProjectImagesZip(
            project,
            scale: scale,
          );
          checkAlive(token);
          final fileName = sanitizeExportName(
            baseName ?? '${project.title}_pages.zip',
            'comic_pages.zip',
            '.zip',
          );
          final rel = await files.export(
            fileName,
            zipBytes,
            () => checkAlive(token),
          );
          final root = await workspace.resolveSymbolicLinks();
          return naiAgentTextResult({
            'ok': true,
            'project_id': project.id,
            'page_count': project.pages.length,
            'path': rel.replaceAll('\\', '/'),
            'absolute_path': p.join(root, rel),
            'bytes': zipBytes.length,
          });
        } catch (e) {
          if (e is NaiAgentToolError) rethrow;
          throw NaiAgentToolError('export_failed', 'Images ZIP export failed: $e');
        }
      case 'export_project_zip':
        assertAllowedKeys(params, {
          'action',
          'project_id',
          'include_custom_templates',
          'file_name',
        });
        final project = await _resolveExportProject(params, token);
        final includeTpls =
            optionalBool(params, 'include_custom_templates') ?? true;
        final baseName = optionalString(params, 'file_name', maxLength: 160);
        try {
          final zipBytes = await exportService.exportEditableProjectZip(
            project,
            customTemplates: includeTpls ? wsState.customTemplates : const [],
          );
          checkAlive(token);
          final fileName = sanitizeExportName(
            baseName ?? '${project.title}.wofcomic.zip',
            'project.wofcomic.zip',
            '.wofcomic.zip',
          );
          final rel = await files.export(
            fileName,
            zipBytes,
            () => checkAlive(token),
          );
          final root = await workspace.resolveSymbolicLinks();
          return naiAgentTextResult({
            'ok': true,
            'project_id': project.id,
            'page_count': project.pages.length,
            'path': rel.replaceAll('\\', '/'),
            'absolute_path': p.join(root, rel),
            'bytes': zipBytes.length,
          });
        } catch (e) {
          if (e is NaiAgentToolError) rethrow;
          throw NaiAgentToolError(
            'export_failed',
            'Editable project ZIP export failed: $e',
          );
        }
      case 'save_panel_to_gallery':
        assertAllowedKeys(params, {
          'action',
          'project_id',
          'page_id',
          'panel_id',
        });
        final target = await _resolveExportProjectAndPage(params, token);
        final panelId = requireString(params, 'panel_id');
        final panel = target.page.panels
            .where((p) => p.id == panelId)
            .firstOrNull;
        if (panel == null) {
          throw NaiAgentToolError('panel_missing', 'Panel not found: $panelId');
        }
        if (!panel.hasImage) {
          throw const NaiAgentToolError(
            'invalid_comic_args',
            'Target panel has no bound image',
          );
        }
        final savedPath = await ref
            .read(comicGenerationOrchestratorProvider.notifier)
            .savePanelImageToMainGallery(
              projectId: target.project.id,
              relativeAssetPath: panel.imagePath!,
              seed: panel.genConfig.lastGeneratedSeed,
            );
        checkAlive(token);
        if (savedPath == null) {
          throw const NaiAgentToolError(
            'export_failed',
            'Failed to save panel image to WOF Gallery',
          );
        }
        return naiAgentTextResult({
          'ok': true,
          'panel_id': panel.id,
          'saved_path': savedPath,
        });
      default:
        throw NaiAgentToolError(
          'invalid_comic_args',
          'Unsupported comic_export action: $action',
        );
    }
  }

  Future<ComicProject> _resolveExportProject(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    final projectId = optionalString(params, 'project_id');
    final active = wsState.project;
    if (projectId == null || projectId == active?.id) {
      return requireProject();
    }
    final loaded = await projectRepo.loadProject(projectId);
    checkAlive(token);
    if (loaded == null) {
      throw NaiAgentToolError(
        'project_missing',
        'Comic project not found: $projectId',
      );
    }
    return loaded;
  }

  Future<({ComicProject project, ComicPage page})>
  _resolveExportProjectAndPage(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    final project = await _resolveExportProject(params, token);
    final pageId = optionalString(params, 'page_id');
    final ComicPage? page;
    if (pageId == null) {
      page = project.activePage;
    } else {
      page = project.pages.where((p) => p.id == pageId).firstOrNull;
    }
    if (page == null) {
      throw NaiAgentToolError(
        'page_missing',
        'Comic page not found: ${pageId ?? 'active'}',
      );
    }
    return (project: project, page: page);
  }

  // ==========================================================================
  // 工具 9：comic_batch
  // ==========================================================================

  static const Set<String> _batchAllowedTools = {
    'comic_project',
    'comic_layer',
    'comic_panel',
    'comic_element',
    'comic_color',
    'comic_assets',
  };

  Object? _resolveRefs(Object? value, Map<String, dynamic> aliases) {
    if (value is String) {
      final m = _batchRefPattern.firstMatch(value);
      if (m == null) return value;
      final alias = m.group(1)!;
      final path = m.group(2)!;
      if (!aliases.containsKey(alias)) {
        throw NaiAgentToolError(
          'batch_step_failed',
          'Unknown \$ref alias "$alias"',
        );
      }
      dynamic current = aliases[alias];
      for (final rawSeg in path.split('.')) {
        final seg = _refSegmentPattern.firstMatch(rawSeg);
        if (seg == null) {
          throw NaiAgentToolError(
            'batch_step_failed',
            'Invalid \$ref path segment "$rawSeg" in "$value"',
          );
        }
        final field = seg.group(1)!;
        final indexRaw = seg.group(2);
        if (current is! Map || !current.containsKey(field)) {
          throw NaiAgentToolError(
            'batch_step_failed',
            '\$ref field "$field" not found in "$value"',
          );
        }
        current = current[field];
        if (indexRaw != null) {
          final idx = int.parse(indexRaw);
          if (current is! List || idx < 0 || idx >= current.length) {
            throw NaiAgentToolError(
              'batch_step_failed',
              '\$ref index [$idx] out of bounds in "$value"',
            );
          }
          current = current[idx];
        }
      }
      return current;
    }
    if (value is List) {
      return [for (final item in value) _resolveRefs(item, aliases)];
    }
    if (value is Map) {
      return <String, dynamic>{
        for (final entry in value.entries)
          entry.key.toString(): _resolveRefs(entry.value, aliases),
      };
    }
    return value;
  }

  Future<Map<String, dynamic>> executeBatch(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    await ensureReady(token);
    final action = requireAction(params);
    if (action != 'execute') {
      throw NaiAgentToolError(
        'invalid_comic_args',
        'Unsupported comic_batch action: $action (expected execute)',
      );
    }
    assertAllowedKeys(params, {
      'action',
      'steps',
      'stop_on_error',
      'preview_after',
      'preview_scale',
    });
    ensureNotDragging();

    final rawSteps = params['steps'];
    if (rawSteps is! List || rawSteps.isEmpty || rawSteps.length > 64) {
      throw const NaiAgentToolError(
        'invalid_comic_args',
        'steps must be a non-empty array of at most 64 step objects',
      );
    }
    final stopOnError = optionalBool(params, 'stop_on_error') ?? true;
    final previewAfter = optionalBool(params, 'preview_after') ?? false;
    final previewScale =
        optionalDouble(params, 'preview_scale', min: 0.25, max: 2.0) ?? 0.5;

    // 预检全部步骤（零执行前拦截任何危险删除/移除动作与非法结构）
    final parsedSteps =
        <({String tool, Map<String, dynamic> args, String? alias})>[];
    final seenAliases = <String>{};
    for (var i = 0; i < rawSteps.length; i++) {
      final raw = rawSteps[i];
      if (raw is! Map) {
        throw NaiAgentToolError(
          'invalid_comic_args',
          'Batch step $i must be an object',
        );
      }
      final tool = raw['tool'];
      if (tool is! String || !_batchAllowedTools.contains(tool)) {
        throw NaiAgentToolError(
          'invalid_comic_args',
          'Batch step $i has unsupported tool: $tool',
        );
      }
      final args = raw['arguments'];
      if (args is! Map) {
        throw NaiAgentToolError(
          'invalid_comic_args',
          'Batch step $i arguments must be an object',
        );
      }
      final stepArgs = Map<String, dynamic>.from(args);
      final stepAction = stepArgs['action'];
      if (stepAction is! String ||
          stepAction.trim().isEmpty ||
          stepAction.startsWith(r'$ref:')) {
        throw NaiAgentToolError(
          'invalid_comic_args',
          'Batch step $i action must be a literal non-empty string (cannot use \$ref)',
        );
      }
      if (_batchDestructiveActionPattern.hasMatch(stepAction)) {
        throw NaiAgentToolError(
          'invalid_comic_args',
          'Destructive action "$stepAction" at step $i is forbidden inside comic_batch; call $tool directly',
        );
      }
      final alias = raw['as'];
      if (alias != null) {
        if (alias is! String || !_batchAliasPattern.hasMatch(alias)) {
          throw NaiAgentToolError(
            'invalid_comic_args',
            'Invalid alias "$alias" at step $i',
          );
        }
        if (!seenAliases.add(alias)) {
          throw NaiAgentToolError(
            'invalid_comic_args',
            'Duplicate alias "$alias" in comic_batch',
          );
        }
      }
      parsedSteps.add((tool: tool, args: stepArgs, alias: alias as String?));
    }

    final aliases = <String, dynamic>{};
    final results = <Map<String, dynamic>>[];
    var completedSteps = 0;
    final prevInBatch = _inBatch;
    _inBatch = true;
    try {
      for (var i = 0; i < parsedSteps.length; i++) {
        checkAlive(token);
        final step = parsedSteps[i];
        try {
          final resolvedArgs =
              _resolveRefs(step.args, aliases) as Map<String, dynamic>;
          final resolvedAction = resolvedArgs['action'];
          if (resolvedAction is! String ||
              resolvedAction.trim().isEmpty ||
              _batchDestructiveActionPattern.hasMatch(resolvedAction)) {
            throw NaiAgentToolError(
              'invalid_comic_args',
              'Destructive or invalid resolved action "$resolvedAction" at step $i is forbidden inside comic_batch',
            );
          }
          final handler = tools[step.tool]!;
          final stepResult = await handler(resolvedArgs, token);
          final details = stepResult['details'];
          if (step.alias != null) {
            aliases[step.alias!] = details;
          }
          results.add({
            'step_index': i,
            'tool': step.tool,
            if (step.alias != null) 'as': step.alias,
            'ok': true,
            'result': details,
          });
          completedSteps++;
        } on NaiAgentToolError catch (e) {
          if (stopOnError) {
            throw NaiAgentToolError(
              'batch_step_failed',
              'Batch step $i (${step.tool}) failed: ${e.message}',
              {
                'step_index': i,
                'tool': step.tool,
                'completed_steps': completedSteps,
                'cause_code': e.code,
                'cause_message': e.message,
              },
            );
          }
          results.add({
            'step_index': i,
            'tool': step.tool,
            if (step.alias != null) 'as': step.alias,
            'ok': false,
            'error': e.toJson(),
          });
        }
      }
    } finally {
      _inBatch = prevInBatch;
      if (!prevInBatch && completedSteps > 0) {
        await wsNotifier.saveNow();
      }
    }

    final summaryDetails = {
      'ok': true,
      'completed_steps': completedSteps,
      'total_steps': parsedSteps.length,
      'results': results,
      'active_page_id': wsState.project?.activePageId,
    };

    if (previewAfter) {
      final project = requireProject();
      final page = resolveTargetPage(null);
      await fontNotifier.ensureLoaded();
      checkAlive(token);
      final png = await exportService.exportPagePng(
        project.id,
        page,
        scale: previewScale,
      );
      checkAlive(token);
      return buildImagePreviewResult(
        {
          ...summaryDetails,
          'preview_scale': previewScale,
          'preview_png_bytes': png.length,
        },
        png,
        includeImage: true,
        token: token,
      );
    }
    return naiAgentTextResult(summaryDetails);
  }
}
