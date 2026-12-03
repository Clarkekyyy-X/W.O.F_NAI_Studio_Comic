import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:collection/collection.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:super_clipboard/super_clipboard.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/constants/model_display.dart';
import '../../../core/constants/model_spec.dart';
import '../../../core/enums/precise_ref_type.dart';
import '../../../core/enums/quality_tag_preset.dart';
import '../../../core/services/prompt_token_counter_service.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../core/utils/vibe_file_parser.dart';
import '../../../data/models/character/character_prompt.dart' as char_model;
import '../../../data/models/comic/comic_models.dart';
import '../../../data/models/image/image_params.dart';
import '../../../data/models/prompt/prompt_preset_mode.dart';
import '../../../data/models/prompt_block/pill_document.dart';
import '../../../data/models/vibe/vibe_library_entry.dart';
import '../../../data/models/vibe/vibe_reference.dart';
import '../../../data/services/alias_resolver_service.dart';
import '../../../data/services/comic/comic_project_repository.dart';
import '../../../data/services/precise_ref_library_storage_service.dart';
import '../../../data/services/vibe_file_storage_service.dart';
import '../../../data/services/vibe_library_storage_service.dart';
import '../../providers/image_generation_provider.dart';
import '../../providers/layout_state_provider.dart';
import '../../providers/pill_workspace_provider.dart';
import '../../providers/precise_ref_library_provider.dart';
import '../../providers/prompt_auto_translation_provider.dart';
import '../../providers/prompt_block_library_provider.dart';
import '../../providers/prompt_token_counter_provider.dart';
import '../../providers/prompt_translation_mode_provider.dart';
import '../../providers/prompt_translation_provider.dart';
import '../../providers/subscription_provider.dart';
import '../../providers/tips_provider.dart';
import '../../providers/vibe_library_provider.dart';
import '../../router/app_router.dart';
import '../../screens/generation/handlers/vibe_import_handler.dart';
import '../../ui/gen/gen_canvas.dart';
import '../../ui/gen/gen_contract.dart';
import '../../ui/gen/gen_page.dart';
import '../../ui/kit/ui_dialog.dart';
import '../../ui/kit/ui_popover.dart';
import '../../ui/refs/refs_contract.dart';
import '../../utils/dropped_file_reader.dart';
import '../../utils/precise_ref_library_import_helper.dart';
import '../../widgets/common/app_toast.dart';
import '../../widgets/common/prompt_translation_guide.dart';
import '../../widgets/common/themed_confirm_dialog.dart';
import '../../widgets/common/undo_snack_bar.dart';
import '../../widgets/image_editor/image_editor_screen.dart';
import '../../widgets/prompt/blocks/prompt_block_palette.dart';
import '../../widgets/prompt/pills/prompt_pill_editor.dart';
import '../../widgets/prompt/unified/unified_prompt_config.dart';
import '../blocks_edit_wiring.dart';
import '../generation_data_wiring.dart';
import '../generation_reference_picker.dart';
import '../generation_references.dart';
import '../generation_settings.dart';
import '../generation_view_mapping.dart';
import '../resource_block_drop_target.dart';
import '../resource_window_wiring.dart';

/// 漫画分镜独占药丸工作区 scope 命名工具（全部以 `comic:` 前缀与主生图页严格隔离）。
abstract final class ComicPanelPillScopes {
  static String main(String projectId, String pageId, String panelId) =>
      'comic:$projectId:$pageId:$panelId:main';

  static String neg(String projectId, String pageId, String panelId) =>
      'comic:$projectId:$pageId:$panelId:neg';

  static String charPos(
    String projectId,
    String pageId,
    String panelId,
    String characterId,
  ) => 'comic:$projectId:$pageId:$panelId:char:$characterId:pos';

  static String charNeg(
    String projectId,
    String pageId,
    String panelId,
    String characterId,
  ) => 'comic:$projectId:$pageId:$panelId:char:$characterId:neg';

  static List<String> allForPanel(
    String projectId,
    String pageId,
    ComicPanel panel, {
    bool? negativeOnly,
    bool includeDisabled = true,
  }) {
    final chars = panel.genConfig.characterConfig.characters;
    final scopes = <String>[];
    if (negativeOnly != true) {
      scopes.add(main(projectId, pageId, panel.id));
      for (final c in chars) {
        if (includeDisabled || c.enabled) {
          scopes.add(charPos(projectId, pageId, panel.id, c.id));
        }
      }
    }
    if (negativeOnly != false) {
      scopes.add(neg(projectId, pageId, panel.id));
      for (final c in chars) {
        if (includeDisabled || c.enabled) {
          scopes.add(charNeg(projectId, pageId, panel.id, c.id));
        }
      }
    }
    return scopes;
  }

  /// 清理已删除分镜或角色对应的药丸工作区注册表与本地持久化。
  static Future<void> forgetScopes(WidgetRef ref, Iterable<String> scopes) async {
    final storage = ref.read(pillWorkspaceStorageProvider);
    for (final scope in scopes) {
      PillWorkspaceNotifier.forgetScope(scope);
      await storage.deleteScope(scope);
    }
  }
}

/// 漫画分镜专用生图编辑列接线层：
///
/// 对标 [StyleExploreEditorWiring] 与 [GenerationWiring]，将当前选中分镜的独立
/// [ComicPanelGenConfig] 完整投影为 [GenViewData] / [GenActions] / [GenSlots]，
/// 喂给 WOF 原生 [GenHost] + [_ComicPositionBoardHost] + [GenEditorColumn]。
/// 所有可写状态 100% 落在目标分镜对象上，绝不污染全局主生图状态。
class ComicPanelEditorWiring extends ConsumerStatefulWidget {
  const ComicPanelEditorWiring({
    super.key,
    required this.projectId,
    required this.pageId,
    required this.panel,
    required this.projectRepository,
    required this.onUpdateConfig,
    this.onCollapseLeft,
    this.dockOpen = false,
    this.onDockOpenChanged,
    this.bottom,
    this.onGenerateSingle,
    this.onStopGeneration,
    this.isGenerating = false,
    this.generationProgress,
  });

  final String projectId;
  final String pageId;
  final ComicPanel panel;
  final ComicProjectRepository projectRepository;

  /// 原子更新当前分镜的 [ComicPanelGenConfig]（基于最新配置转换，避免并发回写覆盖）。
  final void Function(
    ComicPanelGenConfig Function(ComicPanelGenConfig current) updater,
  )
  onUpdateConfig;

  /// 顶栏收起左栏回调（为 null 时隐藏收起箭头）。
  final VoidCallback? onCollapseLeft;

  /// 块库侧栏展开态（透传给提示词卡片顶部块库按钮高亮）。
  final bool dockOpen;
  final ValueChanged<bool>? onDockOpenChanged;

  /// 底部生成条插槽（由 [ComicWorkspacePage] 注入 `ComicGenerateBottomBar`）。
  final Widget? bottom;

  /// 供 `GenActions.onGenerate` / `onStop` 使用（如未传 [bottom] 或快捷键触发）。
  final VoidCallback? onGenerateSingle;
  final VoidCallback? onStopGeneration;
  final bool isGenerating;
  final double? generationProgress;

  @override
  ConsumerState<ComicPanelEditorWiring> createState() =>
      _ComicPanelEditorWiringState();
}

class _ComicPanelEditorWiringState
    extends ConsumerState<ComicPanelEditorWiring> {
  static const _uuid = Uuid();

  bool _negativeTab = false;
  bool _positioning = false;
  GenDropTarget? _dropHover;
  final Set<String> _encodingVibeIds = {};

  /// 已完成本分镜首次 hydrate 的 scope 集合，防止重复覆盖用户新输入。
  final Set<String> _hydratedScopes = {};

  /// 正在 hydrate 中的 scope 集合，防止回写环路。
  final Set<String> _hydratingScopes = {};

  /// 缓存图生图源图自然分辨率（`projectId|relPath` → `(w, h)`）。
  final Map<String, ({int width, int height})> _sourceDimCache = {};

  /// 分镜独立 Token 实时统计结果与防抖计时器。
  Timer? _tokenDebounceTimer;
  int _tokenRevision = 0;
  String? _lastTokenSignature;
  PromptTokenUsage? _positiveTokenUsage;
  PromptTokenUsage? _negativeTokenUsage;
  final Map<String, PromptTokenUsage> _charPosTokens = {};
  final Map<String, PromptTokenUsage> _charNegTokens = {};

  ComicPanelGenConfig get _config => widget.panel.genConfig;
  ImageParams get _params => _config.imageParams;

  String get _mainScope =>
      ComicPanelPillScopes.main(widget.projectId, widget.pageId, widget.panel.id);
  String get _negScope =>
      ComicPanelPillScopes.neg(widget.projectId, widget.pageId, widget.panel.id);
  String _charPosScope(String charId) => ComicPanelPillScopes.charPos(
    widget.projectId,
    widget.pageId,
    widget.panel.id,
    charId,
  );
  String _charNegScope(String charId) => ComicPanelPillScopes.charNeg(
    widget.projectId,
    widget.pageId,
    widget.panel.id,
    charId,
  );

  @override
  void initState() {
    super.initState();
    _scheduleHydrate();
    _scheduleSourceDimensionResolve();
    _scheduleTokenCount(immediate: true);
  }

  @override
  void didUpdateWidget(ComicPanelEditorWiring oldWidget) {
    super.didUpdateWidget(oldWidget);
    final panelSwitched =
        oldWidget.projectId != widget.projectId ||
        oldWidget.pageId != widget.pageId ||
        oldWidget.panel.id != widget.panel.id;
    if (panelSwitched) {
      _positioning = false;
      _dropHover = null;
      _encodingVibeIds.clear();
      _positiveTokenUsage = null;
      _negativeTokenUsage = null;
      _charPosTokens.clear();
      _charNegTokens.clear();
      _lastTokenSignature = null;
      _scheduleHydrate();
    } else if (oldWidget.panel.genConfig.characterConfig.characters.length !=
        widget.panel.genConfig.characterConfig.characters.length) {
      _scheduleHydrate();
    }
    if (panelSwitched ||
        oldWidget.panel.genConfig.sourceImagePath !=
            widget.panel.genConfig.sourceImagePath) {
      _scheduleSourceDimensionResolve();
    }
    _scheduleTokenCount(immediate: panelSwitched);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.valuesOf(context).enabled) {
      PromptBlockPaletteButton.closeFloating();
    }
  }

  @override
  void dispose() {
    _tokenDebounceTimer?.cancel();
    PromptBlockPaletteButton.closeFloating();
    super.dispose();
  }

  void _run(Future<void> Function() task) {
    if (!mounted) return;
    unawaited(
      Future<void>.sync(task).catchError((Object error) {
        if (mounted) AppToast.error(context, error.toString());
      }),
    );
  }

  void _updateConfig(
    ComicPanelGenConfig Function(ComicPanelGenConfig current) updater,
  ) {
    widget.onUpdateConfig((current) => updater(current).copyWith(savedAt: DateTime.now()));
  }

  void _updateParams(ImageParams Function(ImageParams current) updater) {
    _updateConfig(
      (current) => current.copyWith(imageParams: updater(current.imageParams)),
    );
  }

  void _updateCharacters(
    char_model.CharacterPromptConfig Function(
      char_model.CharacterPromptConfig current,
    )
    updater,
  ) {
    _updateConfig(
      (current) =>
          current.copyWith(characterConfig: updater(current.characterConfig)),
    );
  }

  // ==================== Pill Hydration & Sync ====================

  void _scheduleHydrate() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _hydratePanelScopes();
    });
  }

  void _hydratePanelScopes() {
    final config = _config;
    _hydrateSingleScope(
      scope: _mainScope,
      pillJson: config.promptPillJson,
      plainText: config.imageParams.prompt,
    );
    _hydrateSingleScope(
      scope: _negScope,
      pillJson: config.negativePillJson,
      plainText: config.imageParams.negativePrompt,
    );
    for (final c in config.characterConfig.characters) {
      _hydrateSingleScope(
        scope: _charPosScope(c.id),
        pillJson: config.characterPromptPillJsons[c.id],
        plainText: c.prompt,
      );
      _hydrateSingleScope(
        scope: _charNegScope(c.id),
        pillJson: config.characterNegativePillJsons[c.id],
        plainText: c.negativePrompt,
      );
    }
  }

  void _hydrateSingleScope({
    required String scope,
    required Map<String, dynamic>? pillJson,
    required String plainText,
  }) {
    if (!_hydratedScopes.add(scope)) return;
    final provider = pillWorkspaceProvider(scope);
    final current = ref.read(provider);
    if (current.document.text.isNotEmpty || current.document.instances.isNotEmpty) {
      return;
    }
    _hydratingScopes.add(scope);
    try {
      if (pillJson != null && pillJson.isNotEmpty) {
        final doc = PillDocument.fromJson(pillJson);
        if (doc.text.isNotEmpty || doc.instances.isNotEmpty) {
          ref.read(provider.notifier).restoreDocument(doc);
          return;
        }
      }
      if (plainText.isNotEmpty) {
        ref.read(provider.notifier).replaceWithPlainText(plainText);
      }
    } catch (_) {
      if (plainText.isNotEmpty) {
        ref.read(provider.notifier).replaceWithPlainText(plainText);
      }
    } finally {
      _hydratingScopes.remove(scope);
    }
  }

  void _syncScopeToPanel(String scope, PillWorkspaceState state) {
    if (!mounted || _hydratingScopes.contains(scope)) return;
    final projection = state.projection;
    final docJson =
        state.document.text.isEmpty && state.document.instances.isEmpty
        ? null
        : state.document.toJson();

    if (scope == _mainScope) {
      if (_config.imageParams.prompt == projection &&
          const DeepCollectionEquality().equals(_config.promptPillJson, docJson)) {
        return;
      }
      _updateConfig(
        (current) => current.copyWith(
          imageParams: current.imageParams.copyWith(prompt: projection),
          promptPillJson: docJson,
          clearPromptPillJson: docJson == null,
        ),
      );
      return;
    }

    if (scope == _negScope) {
      if (_config.imageParams.negativePrompt == projection &&
          const DeepCollectionEquality().equals(
            _config.negativePillJson,
            docJson,
          )) {
        return;
      }
      _updateConfig(
        (current) => current.copyWith(
          imageParams: current.imageParams.copyWith(negativePrompt: projection),
          negativePillJson: docJson,
          clearNegativePillJson: docJson == null,
        ),
      );
      return;
    }

    for (final c in _config.characterConfig.characters) {
      if (scope == _charPosScope(c.id)) {
        if (c.prompt == projection &&
            const DeepCollectionEquality().equals(
              _config.characterPromptPillJsons[c.id],
              docJson,
            )) {
          return;
        }
        _updateConfig((current) {
          final existing = current.characterConfig.findCharacterById(c.id);
          if (existing == null) return current;
          final nextJsons = Map<String, Map<String, dynamic>>.of(
            current.characterPromptPillJsons,
          );
          if (docJson == null) {
            nextJsons.remove(c.id);
          } else {
            nextJsons[c.id] = docJson;
          }
          return current.copyWith(
            characterConfig: current.characterConfig.updateCharacter(
              existing.copyWith(prompt: projection),
            ),
            characterPromptPillJsons: nextJsons,
          );
        });
        return;
      }
      if (scope == _charNegScope(c.id)) {
        if (c.negativePrompt == projection &&
            const DeepCollectionEquality().equals(
              _config.characterNegativePillJsons[c.id],
              docJson,
            )) {
          return;
        }
        _updateConfig((current) {
          final existing = current.characterConfig.findCharacterById(c.id);
          if (existing == null) return current;
          final nextJsons = Map<String, Map<String, dynamic>>.of(
            current.characterNegativePillJsons,
          );
          if (docJson == null) {
            nextJsons.remove(c.id);
          } else {
            nextJsons[c.id] = docJson;
          }
          return current.copyWith(
            characterConfig: current.characterConfig.updateCharacter(
              existing.copyWith(negativePrompt: projection),
            ),
            characterNegativePillJsons: nextJsons,
          );
        });
        return;
      }
    }
  }

  // ==================== Source Image Dimensions ====================

  void _scheduleSourceDimensionResolve() {
    final path = _config.sourceImagePath;
    if (path == null || path.isEmpty) return;
    final cacheKey = '${widget.projectId}|$path';
    if (_sourceDimCache.containsKey(cacheKey)) return;
    unawaited(() async {
      final bytes = await widget.projectRepository.readAssetBytes(
        widget.projectId,
        path,
      );
      if (bytes == null || bytes.isEmpty || !mounted) return;
      try {
        final codec = await ui.instantiateImageCodec(bytes);
        final frame = await codec.getNextFrame();
        final width = frame.image.width;
        final height = frame.image.height;
        frame.image.dispose();
        codec.dispose();
        if (!mounted) return;
        setState(() {
          _sourceDimCache[cacheKey] = (width: width, height: height);
        });
      } catch (_) {}
    }());
  }

  // ==================== Debounced Local T5 Token Counting ====================

  PromptTokenCountPayload _buildPayload(PromptTokenCountTarget target) {
    final params = _params;
    final spec = ModelSpecs.of(params.model);
    final resolver = ref.read(aliasResolverServiceProvider.notifier);
    final qualityMode = _config.qualityPresetMode;
    final qualityTagPreset = switch (qualityMode) {
      PromptPresetMode.naiLight => QualityTagPreset.light,
      PromptPresetMode.none => QualityTagPreset.none,
      _ => QualityTagPreset.standard,
    };
    final ucPresetType = _config.ucPresetMode == PromptPresetMode.none
        ? UcPresetType.none
        : UcPresets.getPresetTypeFromInt(params.ucPreset, model: params.model);
    return buildPromptTokenCountPayload(
      target: target,
      prompt: params.prompt,
      negativePrompt: params.negativePrompt,
      model: params.model,
      qualityToggle: qualityMode != PromptPresetMode.none,
      qualityTagPreset: qualityTagPreset,
      ucPreset: UcPresets.toApiValue(ucPresetType),
      transparentBackground: params.transparentBackground,
      qualityMode: qualityMode,
      ucPresetType: ucPresetType,
      useCustomUcPreset: false,
      characters: spec.characterPrompts
          ? _config.characterConfig.characters
          : const [],
      resolveAliases: resolver.resolveAliases,
    );
  }

  void _scheduleTokenCount({bool immediate = false}) {
    final params = _params;
    final spec = ModelSpecs.of(params.model);
    if (!spec.v4Prompts) {
      if (_positiveTokenUsage != null || _negativeTokenUsage != null) {
        _positiveTokenUsage = null;
        _negativeTokenUsage = null;
      }
      return;
    }
    final sig = [
      widget.panel.id,
      params.model,
      params.prompt,
      params.negativePrompt,
      params.ucPreset,
      params.transparentBackground,
      _config.qualityPresetMode.name,
      _config.ucPresetMode.name,
      for (final c in _config.characterConfig.characters)
        '${c.id}:${c.enabled}:${c.prompt}:${c.negativePrompt}',
    ].join('\u0000');
    if (sig == _lastTokenSignature && !immediate) return;
    _lastTokenSignature = sig;
    _tokenDebounceTimer?.cancel();
    if (immediate) {
      unawaited(_computeTokens());
    } else {
      _tokenDebounceTimer = Timer(
        const Duration(milliseconds: 180),
        () => unawaited(_computeTokens()),
      );
    }
  }

  Future<void> _computeTokens() async {
    if (!mounted) return;
    final revision = ++_tokenRevision;
    final params = _params;
    final spec = ModelSpecs.of(params.model);
    if (!spec.v4Prompts) return;

    final posPayload = _buildPayload(PromptTokenCountTarget.positive);
    final negPayload = _buildPayload(PromptTokenCountTarget.negative);
    final chars = spec.characterPrompts
        ? _config.characterConfig.characters
        : const <char_model.CharacterPrompt>[];
    final resolver = ref.read(aliasResolverServiceProvider.notifier);

    try {
      final service = await ref.read(promptTokenCounterServiceProvider.future);
      if (!mounted || revision != _tokenRevision) return;

      final posUsage = await service.countUsageFromTexts(
        model: params.model,
        mainText: posPayload.mainText,
        extraTexts: posPayload.extraTexts,
      );
      final negUsage = await service.countUsageFromTexts(
        model: params.model,
        mainText: negPayload.mainText,
        extraTexts: negPayload.extraTexts,
      );
      final nextCharPos = <String, PromptTokenUsage>{};
      final nextCharNeg = <String, PromptTokenUsage>{};
      for (final c in chars) {
        if (!mounted || revision != _tokenRevision) return;
        final cp = await service.countUsageFromTexts(
          model: params.model,
          mainText: resolver.resolveAliases(c.prompt),
          applyWebAdjustment: false,
        );
        if (cp != null) nextCharPos[c.id] = cp;
        final cn = await service.countUsageFromTexts(
          model: params.model,
          mainText: resolver.resolveAliases(c.negativePrompt),
          applyWebAdjustment: false,
        );
        if (cn != null) nextCharNeg[c.id] = cn;
      }
      if (!mounted || revision != _tokenRevision) return;
      setState(() {
        _positiveTokenUsage = posUsage;
        _negativeTokenUsage = negUsage;
        _charPosTokens
          ..clear()
          ..addAll(nextCharPos);
        _charNegTokens
          ..clear()
          ..addAll(nextCharNeg);
      });
    } catch (_) {}
  }

  // ==================== Scoped Prompt & Translation Actions ====================

  List<String> _translationScopes(bool negative, {bool includeDisabled = false}) {
    return ComicPanelPillScopes.allForPanel(
      widget.projectId,
      widget.pageId,
      widget.panel,
      negativeOnly: negative,
      includeDisabled: includeDisabled,
    );
  }

  Map<String, String> _plainTextSeedMap(bool negative) {
    final map = <String, String>{};
    if (negative) {
      map[_negScope] = _params.negativePrompt;
      for (final c in _config.characterConfig.characters) {
        map[_charNegScope(c.id)] = c.negativePrompt;
      }
    } else {
      map[_mainScope] = _params.prompt;
      for (final c in _config.characterConfig.characters) {
        map[_charPosScope(c.id)] = c.prompt;
      }
    }
    return map;
  }

  String _scopeForTarget(GenEditorTarget target) {
    if (target.isBase) {
      return target.negative ? _negScope : _mainScope;
    }
    final idx = target.character!;
    final chars = _config.characterConfig.characters;
    if (idx < 0 || idx >= chars.length) {
      throw StateError(context.l10n.bridge_conflict);
    }
    final id = chars[idx].id;
    return target.negative ? _charNegScope(id) : _charPosScope(id);
  }

  Future<void> _clearPromptTarget(GenEditorTarget target) async {
    final scope = _scopeForTarget(target);
    final lane = pillWorkspaceProvider(scope);
    final before = ref.read(lane).document;
    if (before.text.isEmpty && before.instances.isEmpty) {
      // 同步清理可能残留在纯文本里的内容
      _syncScopeToPanel(
        scope,
        PillWorkspaceState(document: PillDocument.empty(), projection: ''),
      );
      return;
    }
    ref.read(lane.notifier).replaceWithPlainText('');
    _syncScopeToPanel(scope, ref.read(lane));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      undoSnackBar(
        duration: const Duration(seconds: 2),
        content: Text(context.l10n.common_clear),
        undoLabel: context.l10n.common_undo,
        onUndo: () {
          if (!mounted) return;
          ref.read(lane.notifier).restoreDocument(before);
          _syncScopeToPanel(scope, ref.read(lane));
        },
      ),
    );
  }

  // ==================== Model / Preset / Param Actions ====================

  void _onModelChanged(String model) {
    if (!ImageModels.allModels.contains(model)) return;
    _updateConfig((current) {
      final hasPrecise = current.preciseReferences.any((p) => p.enabled);
      var targetModel = model;
      if (hasPrecise && ImageModels.isTurboModel(targetModel)) {
        targetModel =
            ImageModels.baseModelForTurboModel(targetModel) ?? targetModel;
      }
      final base = ImageModels.baseModelForTurboModel(targetModel) ?? targetModel;
      final allowed = Samplers.samplersForModel(base);
      final sampler = allowed.contains(current.imageParams.sampler)
          ? current.imageParams.sampler
          : Samplers.kEulerAncestral;
      final spec = ModelSpecs.of(targetModel);
      var qualityMode = current.qualityPresetMode;
      if (!spec.isV5 && qualityMode == PromptPresetMode.naiLight) {
        qualityMode = PromptPresetMode.naiDefault;
      }
      return current.copyWith(
        qualityPresetMode: qualityMode,
        imageParams: current.imageParams.copyWith(
          model: targetModel,
          sampler: sampler,
          qualityTagPreset: qualityMode == PromptPresetMode.none
              ? QualityTagPreset.none
              : (qualityMode == PromptPresetMode.naiLight
                    ? QualityTagPreset.light
                    : QualityTagPreset.standard),
        ),
      );
    });
  }

  void _onTurboChanged(bool value) {
    if (value && _config.preciseReferences.any((p) => p.enabled)) return;
    final target = value
        ? ImageModels.turboModelForModel(_params.model)
        : ImageModels.baseModelForTurboModel(_params.model);
    if (target != null) _onModelChanged(target);
  }

  void _onQualityPreset(String value) {
    final preset = QualityTagPreset.values
        .where((p) => p.name == value)
        .firstOrNull;
    if (preset == null) return;
    final mode = switch (preset) {
      QualityTagPreset.standard => PromptPresetMode.naiDefault,
      QualityTagPreset.light => PromptPresetMode.naiLight,
      QualityTagPreset.none => PromptPresetMode.none,
    };
    _updateConfig(
      (current) => current.copyWith(
        qualityPresetMode: mode,
        imageParams: current.imageParams.copyWith(
          qualityToggle: preset != QualityTagPreset.none,
          qualityTagPreset: preset,
        ),
      ),
    );
  }

  void _onUcPreset(String value) {
    if (!ModelSpecs.of(_params.model).customNegativePrompt) return;
    final type = UcPresetType.values.where((p) => p.name == value).firstOrNull;
    if (type == null) return;
    _updateConfig(
      (current) => current.copyWith(
        ucPresetMode: type == UcPresetType.none
            ? PromptPresetMode.none
            : PromptPresetMode.naiDefault,
        imageParams: current.imageParams.copyWith(
          ucPreset: UcPresets.toApiValue(type),
        ),
      ),
    );
  }

  // ==================== Reference Image Actions ====================

  Future<void> _importImg2ImgBytes(Uint8List bytes) async {
    final relPath = await widget.projectRepository.saveRefImageBytes(
      widget.projectId,
      bytes,
      prefix: 'i2i',
    );
    if (!mounted) return;
    _updateConfig(
      (current) => current.copyWith(
        img2imgEnabled: true,
        sourceImagePath: relPath,
        clearMaskImagePath: true,
      ),
    );
    _scheduleSourceDimensionResolve();
  }

  Future<void> _pickImg2ImgFiles() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp'],
      allowMultiple: false,
      withData: true,
    );
    if (picked == null || picked.files.isEmpty || !mounted) return;
    final file = picked.files.first;
    final bytes = file.bytes ?? await File(file.path!).readAsBytes();
    if (!mounted) return;
    await _importImg2ImgBytes(bytes);
  }

  Future<void> _pickImg2ImgFromLibrary() async {
    final selected = await GenerationReferencePicker.show(
      context,
      kind: RefsKind.precise,
      single: true,
    );
    if (selected == null || selected.keys.isEmpty || !mounted) return;
    final storage = ref.read(preciseRefLibraryStorageServiceProvider);
    final bytes = await storage.readImageBytes(selected.keys.first);
    if (bytes == null || bytes.isEmpty || !mounted) return;
    await _importImg2ImgBytes(bytes);
    if (mounted) {
      await ref
          .read(preciseRefLibraryNotifierProvider.notifier)
          .recordUsage(selected.keys.first);
    }
  }

  Future<void> _openImg2ImgEditor({
    required bool sketchNew,
    required bool inpaint,
  }) async {
    Uint8List? initialBytes;
    Uint8List? maskBytes;
    if (!sketchNew) {
      final src = _config.sourceImagePath;
      if (src == null || src.isEmpty) return;
      initialBytes = await widget.projectRepository.readAssetBytes(
        widget.projectId,
        src,
      );
      if (initialBytes == null || !mounted) return;
      final maskPath = _config.maskImagePath;
      if (maskPath != null && maskPath.isNotEmpty) {
        maskBytes = await widget.projectRepository.readAssetBytes(
          widget.projectId,
          maskPath,
        );
      }
    }
    if (!mounted) return;
    final result = await ImageEditorScreen.show(
      context,
      initialImage: initialBytes,
      existingMask: maskBytes,
      mode: inpaint ? ImageEditorMode.inpaint : ImageEditorMode.edit,
    );
    if (result == null || !mounted) return;

    final nextImage = result.inpaintSourceImage ?? result.modifiedImage;
    String? nextSourcePath = _config.sourceImagePath;
    if (nextImage != null && nextImage.isNotEmpty) {
      nextSourcePath = await widget.projectRepository.saveRefImageBytes(
        widget.projectId,
        nextImage,
        prefix: 'i2i',
      );
    }
    String? nextMaskPath = _config.maskImagePath;
    var clearMask = false;
    if (result.hasMaskChanges) {
      if (result.maskImage != null && result.maskImage!.isNotEmpty) {
        nextMaskPath = await widget.projectRepository.saveRefImageBytes(
          widget.projectId,
          result.maskImage!,
          prefix: 'mask',
        );
      } else {
        nextMaskPath = null;
        clearMask = true;
      }
    }
    if (!mounted) return;
    _updateConfig(
      (current) => current.copyWith(
        img2imgEnabled: nextSourcePath != null,
        sourceImagePath: nextSourcePath,
        maskImagePath: nextMaskPath,
        clearMaskImagePath: clearMask,
        imageParams: result.inpaintStrength != null
            ? current.imageParams.copyWith(
                inpaintStrength: result.inpaintStrength!.clamp(0.0, 1.0),
              )
            : current.imageParams,
      ),
    );
    _scheduleSourceDimensionResolve();
  }

  Future<ComicVibeRefEntry> _persistVibeReference(VibeReference vibe) async {
    String? rawPath;
    if (vibe.rawImageData != null && vibe.rawImageData!.isNotEmpty) {
      rawPath = await widget.projectRepository.saveRefImageBytes(
        widget.projectId,
        vibe.rawImageData!,
        prefix: 'vibe_raw',
      );
    }
    String? thumbPath;
    if (vibe.thumbnail != null && vibe.thumbnail!.isNotEmpty) {
      thumbPath = await widget.projectRepository.saveRefImageBytes(
        widget.projectId,
        vibe.thumbnail!,
        prefix: 'vibe_thumb',
      );
    }
    return ComicVibeRefEntry(
      reference: vibe,
      rawImagePath: rawPath,
      thumbnailPath: thumbPath,
    );
  }

  Future<void> _addVibeFilesFromList(
    List<({String name, Uint8List bytes})> files, {
    bool replace = false,
  }) async {
    if (!ModelSpecs.of(_params.model).vibetransfer || files.isEmpty) return;
    final parsed = <VibeReference>[];
    for (final file in files) {
      parsed.addAll(await VibeFileParser.parseFile(file.name, file.bytes));
    }
    if (parsed.isEmpty || !mounted) return;
    final baseCount = replace ? 0 : _config.vibeReferences.length;
    if (baseCount + parsed.length > 16) {
      throw StateError(context.l10n.toast_styleReferenceLimit(16));
    }
    final entries = <ComicVibeRefEntry>[];
    for (final v in parsed) {
      entries.add(await _persistVibeReference(v));
    }
    if (!mounted) return;
    _updateConfig(
      (current) => current.copyWith(
        vibeReferences: [
          if (!replace) ...current.vibeReferences,
          ...entries,
        ],
      ),
    );
  }

  Future<void> _pickVibeFiles() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const [
        'png',
        'jpg',
        'jpeg',
        'webp',
        'naiv4vibe',
        'naiv3vibe',
        'zip',
      ],
      allowMultiple: true,
      withData: true,
    );
    if (picked == null || picked.files.isEmpty || !mounted) return;
    final files = <({String name, Uint8List bytes})>[];
    for (final f in picked.files) {
      final bytes = f.bytes ?? await File(f.path!).readAsBytes();
      files.add((name: f.name, bytes: bytes));
    }
    await _addVibeFilesFromList(files);
  }

  Future<List<VibeReference>> _hydrateVibeLibraryEntry(
    VibeLibraryEntry entry,
  ) async {
    final service = VibeFileStorageService();
    final path = entry.filePath;
    if (entry.isBundle) {
      if (path != null) return service.extractVibesFromBundle(path);
      return [
        for (var i = 0; i < entry.bundledVibeCount; i++)
          VibeReference(
            displayName: entry.bundledVibeNames![i],
            vibeEncoding: entry.bundledVibeEncodings?.elementAtOrNull(i) ?? '',
            thumbnail: entry.bundledVibePreviews?.elementAtOrNull(i),
            strength:
                entry.bundledVibeStrengths?.elementAtOrNull(i) ?? entry.strength,
            infoExtracted:
                entry.bundledVibeInfoExtracted?.elementAtOrNull(i) ??
                entry.infoExtracted,
            encodingModel:
                entry.bundledVibeEncodingModels?.elementAtOrNull(i) ??
                entry.encodingModel,
            sourceType: VibeSourceType.naiv4vibebundle,
            bundleSource: entry.displayName,
          ),
      ];
    }
    if (entry.vibeEncoding.isNotEmpty || entry.canReencodeFromRawSource) {
      final normalized = entry.copyWith(
        sourceTypeIndex:
            VibeSourceType.values
                .elementAtOrNull(entry.sourceTypeIndex)
                ?.index ??
            VibeSourceType.rawImage.index,
      );
      return [normalized.toVibeReference()];
    }
    if (path == null) throw StateError(currentL10n.vibeParseFailed);
    final value = await service.loadVibeFromFile(path);
    if (value == null) throw StateError(currentL10n.vibeParseFailed);
    return [
      value.copyWith(
        strength: entry.strength,
        infoExtracted: entry.infoExtracted,
      ),
    ];
  }

  Future<void> _pickVibesFromLibrary() async {
    if (!ModelSpecs.of(_params.model).vibetransfer) return;
    final selected = await GenerationReferencePicker.show(
      context,
      kind: RefsKind.vibe,
    );
    if (selected == null || selected.keys.isEmpty || !mounted) return;
    final storage = ref.read(vibeLibraryStorageServiceProvider);
    final vibes = <VibeReference>[];
    for (final key in selected.keys.toSet()) {
      final entry = await storage.getEntry(key);
      if (entry == null) continue;
      vibes.addAll(await _hydrateVibeLibraryEntry(entry));
    }
    if (vibes.isEmpty || !mounted) return;
    final baseCount = selected.replace ? 0 : _config.vibeReferences.length;
    if (baseCount + vibes.length > 16) {
      throw StateError(context.l10n.toast_styleReferenceLimit(16));
    }
    final persisted = <ComicVibeRefEntry>[];
    for (final v in vibes) {
      persisted.add(await _persistVibeReference(v));
    }
    if (!mounted) return;
    _updateConfig(
      (current) => current.copyWith(
        vibeReferences: [
          if (!selected.replace) ...current.vibeReferences,
          ...persisted,
        ],
      ),
    );
    for (final key in selected.keys.toSet()) {
      if (!mounted) return;
      await ref.read(vibeLibraryNotifierProvider.notifier).recordUsage(key);
    }
  }

  int _vibeIndexById(String id) {
    final parsed = int.tryParse(id.replaceFirst('vibe_', ''));
    if (parsed == null ||
        parsed < 0 ||
        parsed >= _config.vibeReferences.length) {
      return -1;
    }
    return parsed;
  }

  Future<void> _encodeVibe(String id) async {
    final index = _vibeIndexById(id);
    if (index < 0 || _encodingVibeIds.contains(id)) return;
    final entry = _config.vibeReferences[index];
    final rawBytes =
        entry.reference.rawImageData ??
        (entry.rawImagePath != null
            ? await widget.projectRepository.readAssetBytes(
                widget.projectId,
                entry.rawImagePath!,
              )
            : null);
    if (rawBytes == null || rawBytes.isEmpty || !mounted) return;

    final paramsNotifier = ref.read(generationParamsNotifierProvider.notifier);
    final cached = paramsNotifier.getCachedVibeEncoding(
      rawBytes,
      model: _params.model,
      informationExtracted: entry.reference.infoExtracted,
    );
    if (cached == null) {
      final ok = await ThemedConfirmDialog.show(
        context: context,
        title: context.l10n.vibe_import_confirmCost,
        content:
            '${context.l10n.gen_encodeTip(2)}\n${context.l10n.gen_anlasTip(ref.read(anlasBalanceProvider)?.toString() ?? '—')}',
        confirmText: context.l10n.common_continue,
        cancelText: context.l10n.common_cancel,
      );
      if (!ok || !mounted) return;
    }

    setState(() => _encodingVibeIds.add(id));
    try {
      final encoding =
          cached ??
          await paramsNotifier.encodeVibeWithCache(
            rawBytes,
            model: _params.model,
            informationExtracted: entry.reference.infoExtracted,
            vibeName: entry.reference.displayName,
          );
      if (encoding == null || encoding.isEmpty) {
        throw StateError(currentL10n.vibeParseFailed);
      }
      if (!mounted) return;
      _updateConfig((current) {
        if (index >= current.vibeReferences.length) return current;
        final list = List<ComicVibeRefEntry>.of(current.vibeReferences);
        list[index] = list[index].copyWith(
          reference: list[index].reference.withEncodedVibe(
            encoding,
            model: current.imageParams.model,
          ),
        );
        return current.copyWith(vibeReferences: list);
      });
    } finally {
      if (mounted) {
        setState(() => _encodingVibeIds.remove(id));
      }
    }
  }

  Future<void> _saveVibesToLibrary() async {
    final hydrated = <VibeReference>[];
    for (final entry in _config.vibeReferences) {
      var refItem = entry.reference;
      if (refItem.rawImageData == null && entry.rawImagePath != null) {
        final raw = await widget.projectRepository.readAssetBytes(
          widget.projectId,
          entry.rawImagePath!,
        );
        if (raw != null) refItem = refItem.copyWith(rawImageData: raw);
      }
      if (refItem.thumbnail == null && entry.thumbnailPath != null) {
        final thumb = await widget.projectRepository.readAssetBytes(
          widget.projectId,
          entry.thumbnailPath!,
        );
        if (thumb != null) refItem = refItem.copyWith(thumbnail: thumb);
      }
      hydrated.add(refItem);
    }
    if (hydrated.isEmpty || !mounted) return;
    await VibeImportHandler(context: context, ref: ref).saveToLibrary(hydrated);
  }

  Future<void> _addPreciseFilesFromList(
    List<
      ({
        String name,
        Uint8List bytes,
        PreciseRefType type,
        double strength,
        double fidelity,
        bool? preferSameOutfit,
      })
    >
    files, {
    bool replace = false,
  }) async {
    if (!ModelSpecs.of(_params.model).characterReferences || files.isEmpty) {
      return;
    }
    final existing = replace ? 0 : _config.preciseReferences.length;
    if (existing + files.length > ModelSpec.maxPreciseReferences) {
      throw StateError(
        context.l10n.gen_preciseLimit(ModelSpec.maxPreciseReferences),
      );
    }
    final added = <ComicPreciseRefEntry>[];
    for (final file in files) {
      final relPath = await widget.projectRepository.saveRefImageBytes(
        widget.projectId,
        file.bytes,
        prefix: 'pr',
      );
      added.add(
        ComicPreciseRefEntry(
          id: _uuid.v4(),
          imagePath: relPath,
          type: file.type,
          preferSameOutfit: file.preferSameOutfit,
          strength: file.strength,
          fidelity: file.fidelity,
          enabled: true,
          displayName: file.name,
        ),
      );
    }
    if (!mounted) return;
    _updateConfig((current) {
      var nextParams = current.imageParams;
      if (ImageModels.isTurboModel(nextParams.model)) {
        final base = ImageModels.baseModelForTurboModel(nextParams.model);
        if (base != null) nextParams = nextParams.copyWith(model: base);
      }
      return current.copyWith(
        imageParams: nextParams,
        preciseReferences: [
          if (!replace) ...current.preciseReferences,
          ...added,
        ],
      );
    });
  }

  Future<void> _pickPreciseFiles() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp'],
      allowMultiple: true,
      withData: true,
    );
    if (picked == null || picked.files.isEmpty || !mounted) return;
    final list = <
      ({
        String name,
        Uint8List bytes,
        PreciseRefType type,
        double strength,
        double fidelity,
        bool? preferSameOutfit,
      })
    >[];
    for (final f in picked.files) {
      final bytes = f.bytes ?? await File(f.path!).readAsBytes();
      list.add((
        name: f.name,
        bytes: bytes,
        type: PreciseRefType.character,
        strength: 1.0,
        fidelity: 1.0,
        preferSameOutfit: null,
      ));
    }
    await _addPreciseFilesFromList(list);
  }

  Future<void> _pickPreciseFromLibrary() async {
    if (!ModelSpecs.of(_params.model).characterReferences) return;
    final selected = await GenerationReferencePicker.show(
      context,
      kind: RefsKind.precise,
    );
    if (selected == null || selected.keys.isEmpty || !mounted) return;
    final storage = ref.read(preciseRefLibraryStorageServiceProvider);
    final allEntries = await storage.getAllEntries();
    final list = <
      ({
        String name,
        Uint8List bytes,
        PreciseRefType type,
        double strength,
        double fidelity,
        bool? preferSameOutfit,
      })
    >[];
    for (final key in selected.keys.toSet()) {
      final entry = allEntries.where((e) => e.id == key).firstOrNull;
      final bytes = await storage.readImageBytes(key);
      if (entry == null || bytes == null) continue;
      list.add((
        name: entry.name,
        bytes: bytes,
        type: entry.type,
        strength: entry.strength,
        fidelity: entry.fidelity,
        preferSameOutfit: entry.preferSameOutfit,
      ));
    }
    await _addPreciseFilesFromList(list, replace: selected.replace);
    for (final key in selected.keys.toSet()) {
      if (!mounted) return;
      await ref.read(preciseRefLibraryNotifierProvider.notifier).recordUsage(key);
    }
  }

  Future<void> _savePreciseToLibrary() async {
    for (final entry in _config.preciseReferences) {
      if (!mounted) return;
      final bytes = await widget.projectRepository.readAssetBytes(
        widget.projectId,
        entry.imagePath,
      );
      if (bytes == null || bytes.isEmpty || !mounted) continue;
      await saveBytesToPreciseRefLibrary(
        ref,
        context,
        bytes,
        type: entry.type,
        strength: entry.strength,
        fidelity: entry.fidelity,
        preferSameOutfit: entry.preferSameOutfit,
      );
    }
  }

  // ==================== ViewData Projection ====================

  GenRefsData _buildRefsView(ModelSpec spec) {
    final srcPath = _config.sourceImagePath;
    final dims = srcPath == null
        ? null
        : _sourceDimCache['${widget.projectId}|$srcPath'];
    final hasInpaint =
        _config.img2imgEnabled &&
        srcPath != null &&
        srcPath.isNotEmpty &&
        _config.maskImagePath != null &&
        _config.maskImagePath!.isNotEmpty;

    return GenRefsData(
      dropHover: _dropHover,
      vibeSuspendedForInpaint:
          hasInpaint && _config.vibeReferences.any((v) => v.reference.enabled),
      img2img: GenImg2Img(
        image: srcPath == null || srcPath.isEmpty
            ? null
            : _ComicProjectImageProvider(
                projectRepository: widget.projectRepository,
                projectId: widget.projectId,
                relativePath: srcPath,
              ),
        width: dims?.width ?? 0,
        height: dims?.height ?? 0,
        strength: _params.strength,
        noise: _params.noise,
        enabled: _config.img2imgEnabled,
        mask: (_config.maskImagePath?.isNotEmpty == true)
            ? GenMask.ready
            : GenMask.none,
        inpaintStrength: _params.inpaintStrength,
      ),
      vibes: spec.vibetransfer
          ? GenVibesData(
              normalize: _params.normalizeVibeStrength,
              list: [
                for (var i = 0; i < _config.vibeReferences.length; i++)
                  () {
                    final entry = _config.vibeReferences[i];
                    final id = 'vibe_$i';
                    final thumbPath = entry.thumbnailPath ?? entry.rawImagePath;
                    final ImageProvider thumb = thumbPath != null
                        ? _ComicProjectImageProvider(
                            projectRepository: widget.projectRepository,
                            projectId: widget.projectId,
                            relativePath: thumbPath,
                          )
                        : generationReferenceThumbnail(
                            entry.reference.thumbnail ??
                                entry.reference.rawImageData,
                          );
                    final canReencode =
                        entry.reference.canReencodeFromRawSource ||
                        (entry.rawImagePath?.isNotEmpty == true);
                    final needsEncode =
                        canReencode &&
                        (!entry.reference.hasVibeEncoding ||
                            entry.reference.encodingModel != _params.model);
                    return GenVibe(
                      id: id,
                      thumb: thumb,
                      name: entry.reference.displayName,
                      strength: entry.reference.strength,
                      info: entry.reference.infoExtracted,
                      enabled: entry.reference.enabled,
                      state: _encodingVibeIds.contains(id)
                          ? GenVibeState.encoding
                          : needsEncode
                          ? GenVibeState.pending
                          : GenVibeState.encoded,
                    );
                  }(),
              ],
            )
          : null,
      precise: spec.characterReferences
          ? GenPreciseData(
              max: ModelSpec.maxPreciseReferences,
              supportsOutfit: spec.outfitReferences,
              showFidelity: spec.characterReferenceFidelity,
              strengthMax: spec.characterReferenceStrengthMax,
              suspendedForInpaint: hasInpaint && !spec.charRefInpainting,
              hasUnsupportedOutfit:
                  !spec.outfitReferences &&
                  _config.preciseReferences.any(
                    (p) => p.enabled && p.type == PreciseRefType.outfit,
                  ),
              list: [
                for (final entry in _config.preciseReferences)
                  GenPrecise(
                    id: entry.id,
                    thumb: _ComicProjectImageProvider(
                      projectRepository: widget.projectRepository,
                      projectId: widget.projectId,
                      relativePath: entry.imagePath,
                    ),
                    type: switch (entry.type) {
                      PreciseRefType.character => GenPreciseType.character,
                      PreciseRefType.style => GenPreciseType.style,
                      PreciseRefType.characterAndStyle => GenPreciseType.both,
                      PreciseRefType.outfit => GenPreciseType.outfit,
                    },
                    preferSameOutfit: entry.preferSameOutfit,
                    strength: entry.strength,
                    fidelity: entry.fidelity,
                    enabled: entry.enabled,
                  ),
              ],
            )
          : null,
    );
  }

  GenViewData _buildViewData(BuildContext context) {
    final l = context.l10n;
    final params = _params;
    final spec = ModelSpecs.of(params.model);
    final layout = ref.watch(layoutStateNotifierProvider);
    final subscription = ref.watch(subscriptionNotifierProvider).subscription;
    final translationRoute = ref.watch(generationTranslationRouteLabelProvider);
    final translating = ref.watch(promptTranslationBusyProvider);
    final resolver = ref.read(aliasResolverServiceProvider.notifier);
    final characters = _config.characterConfig.characters;

    final showUc = spec.customNegativePrompt && _negativeTab;
    final positivePayload = _buildPayload(PromptTokenCountTarget.positive);
    final negativePayload = _buildPayload(PromptTokenCountTarget.negative);
    final presetText = (showUc ? negativePayload : positivePayload)
        .breakdown[1]
        .texts
        .join(', ')
        .trim();
    final nativePrefix =
        _config.qualityPresetMode != PromptPresetMode.none &&
        QualityTags.prependsToPrompt(params.model);

    List<GenPreviewSection> sections(PromptTokenCountTarget target) {
      final content = target == PromptTokenCountTarget.positive
          ? positivePayload
          : negativePayload;
      return [
        GenPreviewSection(
          label: target == PromptTokenCountTarget.positive
              ? l.prompt_mainPositive
              : l.gen_negative,
          text: content.breakdown[0].texts.join(', '),
        ),
        if (content.breakdown[1].texts.any((t) => t.trim().isNotEmpty))
          GenPreviewSection(
            label: target == PromptTokenCountTarget.positive
                ? l.qualityTags_positive
                : l.promptToken_negativePreset,
            text: content.breakdown[1].texts.join(', '),
          ),
        for (var i = 0; i < characters.length; i++)
          if (spec.characterPrompts &&
              characters[i].enabled &&
              (target == PromptTokenCountTarget.positive
                      ? characters[i].prompt
                      : characters[i].negativePrompt)
                  .trim()
                  .isNotEmpty)
            GenPreviewSection(
              label: characters[i].customName.isNotEmpty
                  ? characters[i].customName
                  : l.gen_characterN(i + 1),
              text: resolver.resolveAliases(
                target == PromptTokenCountTarget.positive
                    ? characters[i].prompt
                    : characters[i].negativePrompt,
              ),
            ),
      ];
    }

    final translationScopes = _translationScopes(showUc, includeDisabled: true);
    final translationDocs = [
      for (final scope in translationScopes)
        ref.watch(pillWorkspaceProvider(scope)).document,
    ];
    final translations = [
      for (final doc in translationDocs)
        for (final instance in doc.instances.values)
          if (instance.translation != null) instance.translation!,
    ];
    final inlineReadings = translationDocs.expand((doc) => doc.readings);
    final translationMode =
        ref.watch(promptTranslationModeProvider) ??
        (inlineReadings.isNotEmpty
            ? PromptTranslationMode.inline
            : translations.isNotEmpty
            ? PromptTranslationMode.blocks
            : PromptTranslationMode.inline);

    final tokenLimit =
        PromptTokenCounterService.tokenLimitForModel(params.model) ?? 512;
    GenTokens toTokens(PromptTokenUsage? usage) =>
        GenTokens(usage?.usedTokens ?? 0, usage?.limit ?? tokenLimit);

    final qualityPresetId = switch (_config.qualityPresetMode) {
      PromptPresetMode.none => QualityTagPreset.none.name,
      PromptPresetMode.naiLight =>
        spec.isV5 ? QualityTagPreset.light.name : QualityTagPreset.standard.name,
      _ => QualityTagPreset.standard.name,
    };
    final ucPresetType = _config.ucPresetMode == PromptPresetMode.none
        ? UcPresetType.none
        : UcPresets.effectiveTypeForModel(
            params.model,
            UcPresets.getPresetTypeFromInt(params.ucPreset, model: params.model),
          );
    final usage = spec.opusUsageLimit ? subscription?.usage : null;

    return GenViewData(
      model: params.model,
      displayModel: ImageModels.baseModelForTurboModel(params.model),
      turboVisible: spec.isV5,
      turbo: spec.supportsTurbo ? spec.isTurbo : null,
      turboBlockedByPrecise:
          spec.supportsTurbo && _config.preciseReferences.any((p) => p.enabled),
      models: [
        for (final id in {
          ...ImageModels.allModels.where((id) => !ImageModels.isTurboModel(id)),
          ImageModels.baseModelForTurboModel(params.model) ?? params.model,
        })
          GenModel(
            id: id,
            name: ModelDisplay.shortNameOf(id),
            description: ModelDisplay.descriptionOf(l, id),
            legacy: ModelDisplay.groupOf(id) == ModelListGroup.legacy,
          ),
      ],
      furry: spec.v4Prompts ? params.furryMode : null,
      quota: GenQuota(
        anlas: subscription?.anlasBalance,
        subscriptionAnlas:
            subscription?.trainingStepsLeft?.fixedTrainingStepsLeft,
        purchasedAnlas: subscription?.trainingStepsLeft?.purchasedTrainingSteps,
        opusPercent: usage?.activePercent,
        opusUsingReserve: usage?.isUsingReserve ?? false,
        opusTip: usage == null ? null : generationOpusTip(l, usage),
      ),
      layout: GenLayout(leftOpen: true, dockOpen: widget.dockOpen),
      prompt: GenPromptData(
        negative: showUc,
        negativeSupported: spec.customNegativePrompt,
        presetHint: presetText.isEmpty
            ? null
            : GenPreviewSection(
                label: showUc
                    ? l.ucPreset_addToNegative
                    : nativePrefix
                    ? l.qualityTags_addToStart
                    : l.qualityTags_addToEnd,
                text: presetText,
              ),
        positiveTokens: toTokens(_positiveTokenUsage),
        negativeTokens: toTokens(_negativeTokenUsage),
        qualityPresets: [
          GenOption(id: 'standard', label: l.qualityTags_standard),
          if (spec.isV5) GenOption(id: 'light', label: l.qualityTags_light),
          GenOption(id: 'none', label: l.qualityTags_none),
        ],
        qualityPreset: qualityPresetId,
        ucPresets: [
          for (final type in UcPresets.getPresetsForModel(params.model).keys)
            GenOption(id: type.name, label: generationUcLabel(l, type)),
        ],
        ucPreset: ucPresetType.name,
        transparent: spec.transparency ? params.transparentBackground : null,
        positivePreview: sections(PromptTokenCountTarget.positive),
        negativePreview: sections(PromptTokenCountTarget.negative),
        tools: GenPromptTools(
          palettePinned: layout.blockPaletteToolPinned,
          resourceWindowsPinned: layout.resourceWindowsPinned,
          resourceWindowVisibility: ref.watch(resourceWindowVisibilityProvider),
          dockPinned: layout.blockLibraryPanelToolPinned,
          translatePinned: layout.translationToolPinned,
          agentPinned: false,
          autoFormat: ref.watch(autoFormatPromptSettingsProvider),
          highlight: ref.watch(highlightEmphasisSettingsProvider),
          sdConvert: ref.watch(sdSyntaxAutoConvertSettingsProvider),
          related: ref.watch(cooccurrenceSettingsProvider),
        ),
        translate: GenTranslate(
          mode: translationMode,
          automatic: ref.watch(promptAutoTranslationEnabledProvider),
          automaticFailed: ref
              .watch(promptAutoTranslationFailuresProvider)
              .any(translationScopes.contains),
          busy: translating,
          showing: translationMode == PromptTranslationMode.inline
              ? translationDocs.any(
                  (doc) => doc.readings.isNotEmpty && doc.readingsVisible,
                )
              : translations.any((pill) => !pill.showOriginal),
          hasTranslations: translationMode == PromptTranslationMode.inline
              ? inlineReadings.isNotEmpty
              : translations.isNotEmpty,
          canAdjust: false,
          route: translationRoute,
        ),
      ),
      characters: !spec.characterPrompts
          ? null
          : GenCharactersData(
              aiPosition: _config.characterConfig.globalAiChoice,
              max: spec.maxCharacters,
              freeform: spec.freeformCharacterPosition,
              list: [
                for (final role in characters)
                  GenCharacter(
                    id: role.id,
                    name: role.customName.isEmpty ? null : role.customName,
                    gender: GenGender.values.byName(role.gender.name),
                    enabled: role.enabled,
                    positiveTokens: toTokens(_charPosTokens[role.id]),
                    negativeTokens: toTokens(_charNegTokens[role.id]),
                    position:
                        role.customPosition == null ||
                            role.positionMode ==
                                char_model.CharacterPositionMode.aiChoice
                        ? null
                        : Offset(
                            role.customPosition!.column,
                            role.customPosition!.row,
                          ),
                  ),
              ],
            ),
      refs: _buildRefsView(spec),
      image: generationImageView(params, imagesPerRequest: 1),
      params: generationParamsView(params, lastSeed: _config.lastGeneratedSeed),
      generate: GenGenerateData(
        state: widget.isGenerating ? GenRunState.generating : GenRunState.ready,
        label: widget.isGenerating ? l.generation_generating : l.common_confirm,
        progress: widget.generationProgress,
      ),
      canvas: GenCanvasData(positioning: _positioning),
    );
  }

  // ==================== Actions & Slots ====================

  GenActions _buildActions(BuildContext context, GenViewData data) {
    final globalSettings = ref.read(generationSettingsProvider);
    final spec = ModelSpecs.of(_params.model);

    return GenActions(
      onLayoutChanged: (next) {
        if (!next.leftOpen) {
          widget.onCollapseLeft?.call();
        }
        if (next.dockOpen != widget.dockOpen) {
          widget.onDockOpenChanged?.call(next.dockOpen);
        }
      },
      onModelChanged: _onModelChanged,
      onTurboChanged: _onTurboChanged,
      onFurryChanged: (value) {
        if (spec.v4Prompts) {
          _updateParams((p) => p.copyWith(furryMode: value));
        }
      },
      onOpenQuota: () => _run(
        () => ref.read(subscriptionNotifierProvider.notifier).refreshBalance(),
      ),
      onNegativeTab: (value) {
        if (spec.customNegativePrompt) {
          setState(() => _negativeTab = value);
        }
      },
      onClearPrompt: (target) => _run(() => _clearPromptTarget(target)),
      onQualityPreset: _onQualityPreset,
      onUcPreset: _onUcPreset,
      onTransparentChanged: (value) {
        if (spec.transparency) {
          _updateParams((p) => p.copyWith(transparentBackground: value));
        }
      },
      onPromptTool: (tool, value) =>
          _run(() => globalSettings.promptTool(tool, value)),
      onOpenPalette: (rect) =>
          _run(() => PromptBlockPaletteButton.showAt(context, rect)),
      onToggleResourceWindow: (pointer) => _run(
        () => ref
            .read(resourceWindowOpenerProvider)
            .toggle(fromPointer: pointer),
      ),
      onTranslate: () => _run(() async {
        if (ref.exists(promptAutoTranslationProvider)) {
          ref.read(promptAutoTranslationProvider).suspend();
        }
        final negative = data.prompt.negative;
        final scopes = _translationScopes(negative);
        await ref
            .read(promptTranslationCoordinatorProvider)
            .translate(
              negative,
              mode: data.prompt.translate.mode,
              scopesOverride: scopes,
              plainTextSeed: _plainTextSeedMap(negative),
            );
        if (!mounted) return;
        for (final scope in scopes) {
          _syncScopeToPanel(scope, ref.read(pillWorkspaceProvider(scope)));
        }
      }),
      onToggleTranslation: () {
        final negative = data.prompt.negative;
        final scopes = _translationScopes(negative, includeDisabled: true);
        ref
            .read(promptTranslationCoordinatorProvider)
            .toggleAll(
              negative,
              mode: data.prompt.translate.mode,
              scopesOverride: scopes,
            );
        for (final scope in scopes) {
          _syncScopeToPanel(scope, ref.read(pillWorkspaceProvider(scope)));
        }
      },
      onTranslationMode: (mode) => _run(
        () => ref.read(promptTranslationModeProvider.notifier).select(mode),
      ),
      onAutomaticTranslation: (enabled) => _run(() async {
        if (enabled) {
          await ref
              .read(promptTranslationModeProvider.notifier)
              .select(PromptTranslationMode.inline);
        }
        await ref
            .read(promptAutoTranslationEnabledProvider.notifier)
            .setEnabled(enabled);
      }),
      onClearTranslations: () {
        if (ref.exists(promptAutoTranslationProvider)) {
          ref.read(promptAutoTranslationProvider).suspend();
        }
        final negative = data.prompt.negative;
        final scopes = _translationScopes(negative, includeDisabled: true);
        final coordinator = ref.read(promptTranslationCoordinatorProvider);
        if (coordinator.clearTranslations(
              negative,
              mode: data.prompt.translate.mode,
              scopesOverride: scopes,
            ) ==
            0) {
          return;
        }
        for (final scope in scopes) {
          _syncScopeToPanel(scope, ref.read(pillWorkspaceProvider(scope)));
        }
        ScaffoldMessenger.of(context).showSnackBar(
          undoSnackBar(
            content: Text(
              data.prompt.translate.mode == PromptTranslationMode.inline
                  ? context.l10n.promptReading_cleared
                  : context.l10n.gen_translateCleared,
            ),
            undoLabel: context.l10n.common_undo,
            onUndo: () {
              coordinator.restoreTranslations(negative, scopesOverride: scopes);
              for (final scope in scopes) {
                _syncScopeToPanel(scope, ref.read(pillWorkspaceProvider(scope)));
              }
            },
          ),
        );
      },
      onTranslationSettings: () =>
          context.go('${AppRoutes.settings}?section=promptAssistant'),
      onOpenBridge: (_) {},
      // ---- Characters ----
      onAddCharacter: (gender) {
        if (_config.characterConfig.characters.length >= spec.maxCharacters) {
          return;
        }
        _updateCharacters(
          (c) => c.addCharacter(
            gender: char_model.CharacterGender.values.byName(gender.name),
          ),
        );
      },
      onClearCharacters: () {
        final oldScopes = [
          for (final c in _config.characterConfig.characters) ...[
            _charPosScope(c.id),
            _charNegScope(c.id),
          ],
        ];
        _updateConfig(
          (current) => current.copyWith(
            characterConfig: current.characterConfig.clearAllCharacters(),
            characterPromptPillJsons: const {},
            characterNegativePillJsons: const {},
          ),
        );
        unawaited(ComicPanelPillScopes.forgetScopes(ref, oldScopes));
      },
      onRemoveCharacter: (index) {
        final chars = _config.characterConfig.characters;
        if (index < 0 || index >= chars.length) return;
        final removed = chars[index];
        _updateConfig((current) {
          final nextPos = Map<String, Map<String, dynamic>>.of(
            current.characterPromptPillJsons,
          )..remove(removed.id);
          final nextNeg = Map<String, Map<String, dynamic>>.of(
            current.characterNegativePillJsons,
          )..remove(removed.id);
          return current.copyWith(
            characterConfig: current.characterConfig.removeCharacter(removed.id),
            characterPromptPillJsons: nextPos,
            characterNegativePillJsons: nextNeg,
          );
        });
        unawaited(
          ComicPanelPillScopes.forgetScopes(ref, [
            _charPosScope(removed.id),
            _charNegScope(removed.id),
          ]),
        );
      },
      onMoveCharacter: (index, delta) {
        final chars = _config.characterConfig.characters;
        final target = index + delta;
        if (index < 0 ||
            index >= chars.length ||
            target < 0 ||
            target >= chars.length) {
          return;
        }
        _updateCharacters(
          (c) => c.reorderCharacters(index, target > index ? target + 1 : target),
        );
      },
      onCharacterEnabled: (index, value) {
        final chars = _config.characterConfig.characters;
        if (index < 0 || index >= chars.length) return;
        _updateCharacters(
          (c) => c.updateCharacter(chars[index].copyWith(enabled: value)),
        );
      },
      onRenameCharacter: (index, value) {
        final chars = _config.characterConfig.characters;
        if (index < 0 || index >= chars.length) return;
        final trimmed = value.trim();
        _updateCharacters(
          (c) => c.updateCharacter(
            chars[index].copyWith(
              name: trimmed,
              nameIsCustom: trimmed.isNotEmpty,
            ),
          ),
        );
      },
      onCharacterGender: (index, value) {
        final chars = _config.characterConfig.characters;
        if (index < 0 || index >= chars.length) return;
        _updateCharacters(
          (c) => c.updateCharacter(
            chars[index].copyWith(
              gender: char_model.CharacterGender.values.byName(value.name),
            ),
          ),
        );
      },
      onCharacterToLibrary: (index) {
        final chars = _config.characterConfig.characters;
        if (index < 0 || index >= chars.length) return;
        final role = chars[index];
        _run(
          () => BlocksEditWiring.createWithDialog(
            context,
            ref,
            initialTitle: role.customName,
            initialContent: role.prompt,
            isFavorite: true,
          ),
        );
      },
      onAiPositionChanged: (value) {
        if (!spec.characterPrompts) return;
        _updateCharacters((c) => c.copyWith(globalAiChoice: value));
      },
      onCharacterPosition: (index, value) {
        if (!spec.characterPrompts || !value.dx.isFinite || !value.dy.isFinite) {
          return;
        }
        final chars = _config.characterConfig.characters;
        if (index < 0 || index >= chars.length) return;
        double coord(double v) => spec.freeformCharacterPosition
            ? v.clamp(0.0, 1.0)
            : ((v.clamp(0.0, 1.0) * 5).floor().clamp(0, 4) + .5) / 5;
        final updatedChar = chars[index].copyWith(
          positionMode: char_model.CharacterPositionMode.custom,
          customPosition: char_model.CharacterPosition(
            mode: char_model.CharacterPositionMode.custom,
            column: coord(value.dx),
            row: coord(value.dy),
          ),
        );
        _updateCharacters(
          (c) => c.copyWith(globalAiChoice: false).updateCharacter(updatedChar),
        );
      },
      onPositioningChanged: (value) => setState(() => _positioning = value),
      // ---- Img2Img ----
      onImg2ImgUpload: () => _run(_pickImg2ImgFiles),
      onImg2ImgFromLibrary: () => _run(_pickImg2ImgFromLibrary),
      onImg2ImgSketch: () =>
          _run(() => _openImg2ImgEditor(sketchNew: true, inpaint: false)),
      onImg2ImgChanged: (value) {
        _updateConfig(
          (current) => current.copyWith(
            img2imgEnabled: value.enabled,
            imageParams: current.imageParams.copyWith(
              strength: value.strength.clamp(0.0, 1.0),
              noise: value.noise.clamp(0.0, 1.0),
              inpaintStrength: value.inpaintStrength.clamp(0.0, 1.0),
            ),
          ),
        );
      },
      onImg2ImgEdit: () =>
          _run(() => _openImg2ImgEditor(sketchNew: false, inpaint: false)),
      onImg2ImgInpaint: () =>
          _run(() => _openImg2ImgEditor(sketchNew: false, inpaint: true)),
      onImg2ImgPlace: () {},
      onImg2ImgRemove: () {
        _updateConfig(
          (current) => current.copyWith(
            img2imgEnabled: false,
            clearSourceImagePath: true,
            clearMaskImagePath: true,
          ),
        );
      },
      // ---- Vibe Transfer ----
      onAddVibeFiles: () => _run(_pickVibeFiles),
      onAddVibeFromLibrary: () => _run(_pickVibesFromLibrary),
      onVibeChanged: (value) {
        final index = _vibeIndexById(value.id);
        if (index < 0) return;
        _updateConfig((current) {
          if (index >= current.vibeReferences.length) return current;
          final list = List<ComicVibeRefEntry>.of(current.vibeReferences);
          final old = list[index];
          final nextInfo = VibeReference.sanitizeInfoExtracted(value.info);
          final infoChanged = (nextInfo - old.reference.infoExtracted).abs() > 1e-6;
          final hasRaw =
              old.reference.canReencodeFromRawSource ||
              (old.rawImagePath?.isNotEmpty == true);
          list[index] = old.copyWith(
            reference: old.reference.copyWith(
              strength: VibeReference.sanitizeStrength(value.strength),
              infoExtracted: nextInfo,
              enabled: value.enabled,
              vibeEncoding: infoChanged && hasRaw
                  ? ''
                  : old.reference.vibeEncoding,
              encodingModel: infoChanged && hasRaw
                  ? null
                  : old.reference.encodingModel,
            ),
          );
          return current.copyWith(vibeReferences: list);
        });
      },
      onEncodeVibe: (id) => _run(() => _encodeVibe(id)),
      onRemoveVibe: (id) {
        final index = _vibeIndexById(id);
        if (index < 0) return;
        _updateConfig((current) {
          if (index >= current.vibeReferences.length) return current;
          final list = List<ComicVibeRefEntry>.of(current.vibeReferences)
            ..removeAt(index);
          return current.copyWith(vibeReferences: list);
        });
      },
      onClearVibes: () {
        _updateConfig((current) => current.copyWith(vibeReferences: const []));
      },
      onSaveVibes: () => _run(_saveVibesToLibrary),
      onNormalizeChanged: (value) {
        _updateParams((p) => p.copyWith(normalizeVibeStrength: value));
      },
      // ---- Precise Reference ----
      onAddPreciseFiles: () => _run(_pickPreciseFiles),
      onAddPreciseFromLibrary: () => _run(_pickPreciseFromLibrary),
      onPreciseChanged: (value) {
        _updateConfig((current) {
          final idx = current.preciseReferences.indexWhere(
            (e) => e.id == value.id,
          );
          if (idx < 0) return current;
          final list = List<ComicPreciseRefEntry>.of(current.preciseReferences);
          final old = list[idx];
          list[idx] = old.copyWith(
            type: switch (value.type) {
              GenPreciseType.character => PreciseRefType.character,
              GenPreciseType.style => PreciseRefType.style,
              GenPreciseType.both => PreciseRefType.characterAndStyle,
              GenPreciseType.outfit => PreciseRefType.outfit,
            },
            preferSameOutfit: value.preferSameOutfit,
            clearPreferSameOutfit: value.preferSameOutfit == null,
            strength: value.strength,
            fidelity: value.fidelity,
            enabled: value.enabled,
          );
          var nextParams = current.imageParams;
          if (list.any((p) => p.enabled) &&
              ImageModels.isTurboModel(nextParams.model)) {
            final base = ImageModels.baseModelForTurboModel(nextParams.model);
            if (base != null) nextParams = nextParams.copyWith(model: base);
          }
          return current.copyWith(
            imageParams: nextParams,
            preciseReferences: list,
          );
        });
      },
      onRemovePrecise: (id) {
        _updateConfig(
          (current) => current.copyWith(
            preciseReferences: current.preciseReferences
                .where((e) => e.id != id)
                .toList(),
          ),
        );
      },
      onClearPrecise: () {
        _updateConfig(
          (current) => current.copyWith(preciseReferences: const []),
        );
      },
      onSavePrecise: () => _run(_savePreciseToLibrary),
      // ---- Image Size ----
      onSizeChanged: (width, height) {
        int aligned(int v) => ((v / 64).round() * 64).clamp(64, 4096);
        _updateParams(
          (p) => p.copyWith(width: aligned(width), height: aligned(height)),
        );
      },
      onCountChanged: (_) {},
      onRepeatChanged: (value) {
        _updateConfig(
          (current) => current.copyWith(batchCount: value.clamp(1, 8)),
        );
      },
      // ---- Sampler & Advanced Params ----
      onParamChanged: (param, value) {
        if (!value.isFinite) return;
        _updateParams((p) {
          switch (param) {
            case GenParam.steps:
              return spec.isTurbo
                  ? p
                  : p.copyWith(steps: value.round().clamp(1, 50));
            case GenParam.scale:
              return p.copyWith(scale: value.clamp(0.0, 10.0));
            case GenParam.cfgRescale:
              return spec.cfgRescale
                  ? p.copyWith(cfgRescale: value.clamp(0.0, 1.0))
                  : p;
          }
        });
      },
      onSeedChanged: (value) {
        _updateParams((p) => p.copyWith(seed: value.clamp(0, 4294967295)));
      },
      onSeedPinned: (value) {
        _updateParams((p) {
          if (!value) return p.copyWith(seed: -1);
          if (p.seed != -1) return p;
          final seed =
              _config.lastGeneratedSeed ?? math.Random().nextInt(0x7fffffff);
          return p.copyWith(seed: seed);
        });
      },
      onSamplerChanged: (value) {
        if (spec.isTurbo) return;
        if (Samplers.samplersForModel(_params.model).contains(value)) {
          _updateParams((p) => p.copyWith(sampler: value));
        }
      },
      onNoiseChanged: (value) {
        if (spec.noiseSchedule && NoiseSchedules.all.contains(value)) {
          _updateParams((p) => p.copyWith(noiseSchedule: value));
        }
      },
      onVarietyChanged: (value) {
        if (spec.varietyPlus) {
          _updateParams((p) => p.copyWith(varietyPlus: value));
        }
      },
      onDecrispChanged: (value) {
        if (_params.isV3Model) {
          _updateParams((p) => p.copyWith(decrisp: value));
        }
      },
      onSmeaChanged: (value) {
        final s = _params.sampler;
        if (!_params.isV3Model ||
            !spec.smea ||
            s == Samplers.ddim ||
            s == Samplers.ddimV3) {
          return;
        }
        _updateParams(
          (p) => p.copyWith(
            smeaAuto: value.auto,
            smea: value.smea,
            smeaDyn: value.dyn && value.smea,
          ),
        );
      },
      // ---- Generation & unused canvas/history callbacks ----
      onGenerate: () => widget.onGenerateSingle?.call(),
      onStop: () => widget.onStopGeneration?.call(),
      onEnhance: (_) {},
      onVariations: (_) {},
      onUpscale: (_) {},
      onUpscaleOption: (_) {},
      onSetInit: (_) {},
      onEditImage: (_) {},
      onInpaint: (_) {},
      onSendToTools: (_) {},
      onUseSeed: (_) {},
      onCopySeed: (_) {},
      onPin: (_, _) {},
      onCopyImage: (_) {},
      onSaveImage: (_) {},
      onOpenViewer: (_) {},
      onFocusTile: (_) {},
      onBackdropChanged: (_) {},
      onZoomToFillChanged: (_) {},
      onRetry: () {},
      onDismissError: () {},
      onFocusBatch: (_) {},
      onAutoSaveChanged: (_) {},
      onFocusPins: () {},
      onSaveImages: (_) {},
      onPackImages: (_) {},
      onDeleteImages: (_) {},
      onClearHistory: () {},
      onFavorite: (_, _) {},
      onSendTo: (_, _) {},
      onReveal: (_) {},
    );
  }

  Widget _buildEditorSlot(BuildContext context, GenEditorTarget target) {
    final spec = ModelSpecs.of(_params.model);
    if (target.negative && !spec.customNegativePrompt) {
      return Text(context.l10n.gen_turboNegative);
    }

    String scope;
    String plain;
    Map<String, dynamic>? pillJson;
    bool enabled = true;
    if (target.isBase) {
      scope = target.negative ? _negScope : _mainScope;
      plain = target.negative ? _params.negativePrompt : _params.prompt;
      pillJson = target.negative
          ? _config.negativePillJson
          : _config.promptPillJson;
    } else {
      final idx = target.character!;
      final chars = _config.characterConfig.characters;
      if (idx < 0 || idx >= chars.length) return const SizedBox.shrink();
      final role = chars[idx];
      enabled = role.enabled;
      scope = target.negative ? _charNegScope(role.id) : _charPosScope(role.id);
      plain = target.negative ? role.negativePrompt : role.prompt;
      pillJson = target.negative
          ? _config.characterNegativePillJsons[role.id]
          : _config.characterPromptPillJsons[role.id];
    }

    final editorConfig = UnifiedPromptConfig(
      embedded: true,
      enableSyntaxHighlight: ref.watch(highlightEmphasisSettingsProvider),
      numericEmphasisEnabled: spec.v4Prompts,
      enableAutoFormat: ref.watch(autoFormatPromptSettingsProvider),
      enableSdSyntaxAutoConvert: ref.watch(sdSyntaxAutoConvertSettingsProvider),
      showClearButton: false,
      hintText: target.isBase && !target.negative
          ? watchTipHint(ref, context.l10n, TipSurface.prompt)
          : null,
      enableComfyuiImport: false,
    );
    final textStyle = DefaultTextStyle.of(
      context,
    ).style.copyWith(fontSize: target.fullscreen ? 14 : 13, height: 1.5);

    Widget editor(int minLines) => ResourceBlockDropTarget(
      scope: scope,
      child: PromptPillEditor(
        key: ValueKey('comic-editor-$scope-${target.fullscreen}'),
        pillScope: scope,
        enableBlurredUndo: false,
        enableAutomaticTranslation: enabled,
        // 有 pillJson 时由 _hydratePanelScopes 恢复完整药丸文档，避免 _runPendingSeed 覆写
        initialPlainText: pillJson == null ? plain : null,
        minLines: minLines,
        autoGrow: true,
        textStyle: textStyle,
        decoration: const InputDecoration(
          contentPadding: EdgeInsets.zero,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          filled: false,
        ),
        config: editorConfig,
        onChanged: (value) {
          if (!mounted) return;
          final ws = ref.read(pillWorkspaceProvider(scope));
          if (ws.projection != value) return;
          _syncScopeToPanel(scope, ws);
        },
      ),
    );

    if (target.fullscreen) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final lineHeight =
              MediaQuery.textScalerOf(context).scale(textStyle.fontSize!) *
              textStyle.height!;
          final lines = constraints.hasBoundedHeight
              ? (constraints.maxHeight / lineHeight).floor().clamp(8, 80)
              : 8;
          return SingleChildScrollView(child: editor(lines));
        },
      );
    }
    if (!target.isBase) return editor(1);
    return LayoutBuilder(
      builder: (context, constraints) {
        final lineHeight =
            MediaQuery.textScalerOf(context).scale(textStyle.fontSize!) *
            textStyle.height!;
        final minLines = constraints.hasBoundedWidth
            ? ((constraints.maxWidth * .62 - 60) / lineHeight).round().clamp(
                3,
                12,
              )
            : 4;
        return editor(minLines);
      },
    );
  }

  Widget _buildDropSlot(
    BuildContext context,
    GenDropTarget target,
    Widget child,
  ) {
    return _ComicRefDropTarget(
      target: target,
      onHoverChanged: (hover) {
        if (!mounted) return;
        setState(() {
          if (hover) {
            _dropHover = target;
          } else if (_dropHover == target) {
            _dropHover = null;
          }
        });
      },
      onFilesDropped: (files) => _run(() async {
        if (files.isEmpty) return;
        switch (target) {
          case GenDropTarget.img2img:
            await _importImg2ImgBytes(files.first.bytes);
          case GenDropTarget.vibe:
            await _addVibeFilesFromList(files);
          case GenDropTarget.precise:
            await _addPreciseFilesFromList([
              for (final f in files)
                (
                  name: f.name,
                  bytes: f.bytes,
                  type: PreciseRefType.character,
                  strength: 1.0,
                  fidelity: 1.0,
                  preferSameOutfit: null,
                ),
            ]);
        }
      }),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    // 监听块库变更以即时重算 Token 与药丸投影
    ref.listen(promptBlockLibraryNotifierProvider, (_, _) {
      _scheduleTokenCount();
    });

    // 监听当前分镜全部药丸工作区（覆盖外部块拖入、翻译完成、未挂载 tab 等路径）
    final scopesToWatch = ComicPanelPillScopes.allForPanel(
      widget.projectId,
      widget.pageId,
      widget.panel,
    );
    for (final scope in scopesToWatch) {
      ref.listen(pillWorkspaceProvider(scope), (_, next) {
        _syncScopeToPanel(scope, next);
      });
    }

    final data = _buildViewData(context);
    final actions = _buildActions(context, data);
    final slots = GenSlots(
      editor: _buildEditorSlot,
      drop: _buildDropSlot,
      translationGuide: (_, onBack) => PromptTranslationGuide(onBack: onBack),
    );

    return GenHost(
      data: data,
      actions: actions,
      slots: slots,
      child: _ComicPositionBoardHost(
        child: GenEditorColumn(
          showCount: false,
          collapsible: widget.onCollapseLeft != null,
          bottom: widget.bottom,
        ),
      ),
    );
  }
}

/// 分镜角色定位板弹窗：对标 [StyleExploreEditorWiring] 的 `_PositionBoardHost`。
class _ComicPositionBoardHost extends StatelessWidget {
  const _ComicPositionBoardHost({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scope = GenScope.of(context);
    final open = scope.data.canvas.positioning && scope.data.characters != null;
    return UiModal(
      dialog: open
          ? (context) {
              final size = MediaQuery.sizeOf(context);
              return GenScope(
                data: scope.data,
                actions: scope.actions,
                slots: scope.slots,
                controller: scope.controller,
                child: UiPopoverSurface(
                  key: const Key('comic-position-board'),
                  width: math.min(960, size.width * .7),
                  child: SizedBox(
                    height: size.height * .82,
                    child: const GenPositionBoard(),
                  ),
                ),
              );
            }
          : null,
      onDismiss: () => scope.actions.onPositioningChanged(false),
      child: child,
    );
  }
}

/// 分镜参考区拖放目标（不碰全局 `generationDropHoverProvider`）。
class _ComicRefDropTarget extends StatefulWidget {
  const _ComicRefDropTarget({
    required this.target,
    required this.onHoverChanged,
    required this.onFilesDropped,
    required this.child,
  });

  final GenDropTarget target;
  final ValueChanged<bool> onHoverChanged;
  final ValueChanged<List<({String name, Uint8List bytes})>> onFilesDropped;
  final Widget child;

  @override
  State<_ComicRefDropTarget> createState() => _ComicRefDropTargetState();
}

class _ComicRefDropTargetState extends State<_ComicRefDropTarget> {
  bool _busy = false;

  Future<void> _handleDrop(PerformDropEvent event) async {
    if (_busy) return;
    _busy = true;
    widget.onHoverChanged(false);
    final readers = [
      for (final item in event.session.items)
        if (item.dataReader case final reader?) reader,
    ];
    unawaited(_readReaders(readers));
  }

  Future<void> _readReaders(List<DataReader> readers) async {
    try {
      final pending = [
        for (final r in readers)
          DroppedFileReader.capture(r, logTag: 'ComicRefDrop'),
      ];
      final files = <({String name, Uint8List bytes})>[];
      for (final fut in pending) {
        final f = await fut;
        if (f != null) {
          files.add((name: f.fileName, bytes: f.bytes));
        }
      }
      if (mounted && files.isNotEmpty) {
        widget.onFilesDropped(files);
      }
    } catch (e) {
      if (mounted) AppToast.error(context, e.toString());
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return DropRegion(
      formats: Formats.standardFormats,
      hitTestBehavior: HitTestBehavior.opaque,
      onDropOver: (event) {
        if (_busy ||
            !event.session.allowedOperations.contains(DropOperation.copy)) {
          return DropOperation.none;
        }
        widget.onHoverChanged(true);
        return DropOperation.copy;
      },
      onDropLeave: (_) => widget.onHoverChanged(false),
      onPerformDrop: _handleDrop,
      child: widget.child,
    );
  }
}

/// 异步读取工程目录内相对路径图片的轻量 [ImageProvider]（带缓存键）。
@immutable
class _ComicProjectImageProvider
    extends ImageProvider<_ComicProjectImageProvider> {
  const _ComicProjectImageProvider({
    required this.projectRepository,
    required this.projectId,
    required this.relativePath,
  });

  final ComicProjectRepository projectRepository;
  final String projectId;
  final String relativePath;

  @override
  Future<_ComicProjectImageProvider> obtainKey(
    ImageConfiguration configuration,
  ) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _ComicProjectImageProvider key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final bytes = await projectRepository.readAssetBytes(
      projectId,
      relativePath,
    );
    if (bytes == null || bytes.isEmpty) {
      throw StateError('Comic reference image unavailable: $relativePath');
    }
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) =>
      other is _ComicProjectImageProvider &&
      other.projectId == projectId &&
      other.relativePath == relativePath;

  @override
  int get hashCode => Object.hash(projectId, relativePath);
}
