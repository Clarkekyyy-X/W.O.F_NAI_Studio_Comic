import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/comic/comic_geometry.dart';
import '../../../core/comic/comic_page_render_engine.dart';
import '../../../core/comic/comic_resolution.dart';
import '../../../core/comic/comic_templates.dart';
import '../../../core/constants/storage_keys.dart';
import '../../../core/storage/local_storage_service.dart';
import '../../../core/utils/nai_resolution_adapter.dart';
import '../../../data/models/character/character_prompt.dart' as char_model;
import '../../../data/models/comic/comic_models.dart';
import '../../../data/models/image/image_params.dart';
import '../../../data/services/comic/comic_font_repository.dart';
import '../../providers/auth_provider.dart';
import '../../providers/canvas_channel_provider.dart';
import '../../providers/comic/comic_font_provider.dart';
import '../../providers/comic/comic_generation_orchestrator.dart';
import '../../providers/comic/comic_sticker_provider.dart';
import '../../providers/comic/comic_workspace_provider.dart';
import '../../providers/cost_estimate_provider.dart';
import '../../providers/generation/image_workflow_controller.dart';
import '../../providers/image_generation_provider.dart';
import '../../providers/pill_roll_coordinator.dart';
import '../../providers/pill_workspace_provider.dart';
import '../../providers/subscription_provider.dart';
import '../../ui/channel/channel_contract.dart';
import '../../ui/channel/channel_format.dart';
import '../../ui/channel/channel_geometry.dart';
import '../../ui/channel/channel_layer.dart';
import '../../ui/comic/comic_ui.dart';
import '../../ui/gen/gen_contract.dart';
import '../../ui/gen/gen_page.dart';
import '../../ui/gen/gen_parts.dart';
import '../../ui/kit/ui_colors.dart';
import '../../ui/kit/ui_controls.dart';
import '../../ui/kit/ui_glyph.dart';
import '../../ui/kit/ui_popover.dart';
import '../../ui/kit/ui_text.dart';
import '../../utils/asset_protection_guard.dart';
import '../../utils/prompt_block_bundle_insertion.dart';
import '../../widgets/common/app_toast.dart';
import '../../widgets/common/drag_preview_divider.dart';
import '../../widgets/navigation/window_chrome_layout.dart';
import '../blocks_dock_wiring.dart';
import '../blocks_preferences.dart';
import 'comic_backdrop_wiring.dart';
import 'comic_gallery_picker_dialog.dart';
import 'comic_image_cache.dart';
import 'comic_panel_editor_wiring.dart';

/// W.O.F NAI Studio 漫画工作台主页面（总装接线层）。
///
/// 对齐原生 `GenerationPage` 三栏骨架：
/// - 左栏（`352..560`，默认 `420`，可拖拽并可收起为 `40px` 竖条）：
///   顶部 `ComicPanelContextBar` + `ComicPanelEditorWiring`（完整原版 `GenEditorColumn`）+ 底部 `ComicGenerateBottomBar`；
/// - 可选块库侧栏（`BlocksDockWiring`，插入仅作用于当前分镜 `comic:` scope）；
/// - 中栏自适应：`ComicCanvasView` 无限漫画画布；
/// - 右栏（`200..400`，默认 `248`，可拖拽并可收起为 `40px` 竖条）：`ComicRightDrawer` 四标签多功能抽屉。
class ComicWorkspacePage extends ConsumerStatefulWidget {
  const ComicWorkspacePage({super.key});

  @override
  ConsumerState<ComicWorkspacePage> createState() => _ComicWorkspacePageState();
}

class _ComicWorkspacePageState extends ConsumerState<ComicWorkspacePage> {
  static const double _minLeft = GenLayout.minLeft; // 352
  static const double _maxLeft = GenLayout.maxLeft; // 560
  static const double _defaultLeft = 420.0;
  static const double _minRight = GenLayout.minHistory; // 200
  static const double _maxRight = GenLayout.maxHistory; // 400
  static const double _defaultRight = 248.0;
  static const double _stripWidth = 40.0;
  static const double _minCanvas = GenerationPage.minCanvas; // 360
  static const double _dockWidth = GenerationPage.dockWidth; // 300
  static const int _maxRecentColors = 24;

  final _leftPreview = DragPreviewController();
  final _rightPreview = DragPreviewController();
  final _cameraNotifier = ValueNotifier<ChannelCamera>(
    const ChannelCamera(offset: Offset.zero, scale: 0.55),
  );
  UiPopoverAnchor? _channelPopoverAnchor;

  bool _leftOpen = true;
  double _leftWidth = _defaultLeft;
  bool _rightOpen = true;
  double _rightWidth = _defaultRight;
  bool _dockOpen = false;
  bool _guideCollapsed = false;
  List<int> _recentColors = const [];

  ComicRightDrawerTab _rightTab = ComicRightDrawerTab.layers;
  bool _isAdjustingImage = false;
  bool _snapEnabled = true;
  bool _showGrid = false;
  bool _showPanelBadges = true;
  double _brushOpacity = 1.0;
  ComicSpeechBubblePreset _activeBubblePreset = ComicSpeechBubblePreset.speech;
  ComicWritingMode _activeWritingMode = ComicWritingMode.verticalRl;
  ComicStickerViewItem? _activeSticker;
  bool _showCharacterMarkers = false;
  String? _lastPersistedProjectId;

  // 贴纸与外部素材站映射结果记忆化缓存（避免 157 枚贴纸在无关重建时反复 map 分配）
  Object? _cachedStickerItemsRef;
  Object? _cachedStickerFavsRef;
  bool? _cachedStickerShowMature;
  List<ComicStickerViewItem> _cachedMappedStickers = const [];
  Object? _cachedExternalSourceRef;
  List<ComicExternalStickerSource> _cachedMappedExternalSources = const [];

  // 图片预取防重复签名缓存
  String? _lastPrefetchProjectId;
  bool? _lastPrefetchOverview;
  Object? _lastPrefetchPageRef;
  Object? _lastPrefetchPagesRef;
  int? _lastPrefetchAssetRev;

  late final ComicDecodedImageCache _imageCache;

  @override
  void initState() {
    super.initState();
    _loadLayoutPreferences();
    _imageCache = ComicDecodedImageCache(
      projectRepository: ref.read(comicProjectRepositoryProvider),
      // 解码完成通过 `_imageCache.revisionListenable` 局部刷新画布与右抽屉，避免整页 setState 重建左栏
      onUpdated: () {},
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_bootstrapWorkspace());
    });
  }

  void _loadLayoutPreferences() {
    final storage = ref.read(localStorageServiceProvider);
    final savedLeft = storage.getSetting<num>(
      StorageKeys.comicWorkspaceLeftPanelWidth,
    );
    if (savedLeft != null && savedLeft.isFinite) {
      _leftWidth = savedLeft.toDouble().clamp(_minLeft, _maxLeft);
    }
    final savedRight = storage.getSetting<num>(
      StorageKeys.comicWorkspaceRightPanelWidth,
    );
    if (savedRight != null && savedRight.isFinite) {
      _rightWidth = savedRight.toDouble().clamp(_minRight, _maxRight);
    }
    _rightOpen =
        storage.getSetting<bool>(
          StorageKeys.comicWorkspaceRightPanelVisible,
          defaultValue: true,
        ) ??
        true;
    _guideCollapsed =
        storage.getSetting<bool>(
          StorageKeys.comicWorkspaceGuideCollapsed,
          defaultValue: false,
        ) ??
        false;
    final savedColors = storage.getSetting<List<dynamic>>(
      StorageKeys.comicWorkspaceRecentColors,
    );
    if (savedColors != null && savedColors.isNotEmpty) {
      final parsed = <int>[];
      for (final raw in savedColors) {
        final v = raw is int ? raw : (raw is num ? raw.toInt() : null);
        if (v != null && !parsed.contains(v)) {
          parsed.add(v);
          if (parsed.length >= _maxRecentColors) break;
        }
      }
      _recentColors = parsed;
    }
  }

  Future<void> _bootstrapWorkspace() async {
    final storage = ref.read(localStorageServiceProvider);
    final wsNotifier = ref.read(comicWorkspaceProvider.notifier);

    final mirrorRtl =
        storage.getSetting<bool>(
          StorageKeys.comicWorkspaceTemplateMirrorRtl,
          defaultValue: false,
        ) ??
        false;
    wsNotifier.setMirrorTemplateForRtl(mirrorRtl);

    await wsNotifier.initialize();
    if (!mounted) return;

    final lastProjectId = storage.getSetting<String>(
      StorageKeys.comicWorkspaceLastProjectId,
    );
    final ws = ref.read(comicWorkspaceProvider);
    if (lastProjectId != null &&
        lastProjectId.isNotEmpty &&
        ws.project?.id != lastProjectId &&
        ws.projects.any((p) => p.id == lastProjectId)) {
      await wsNotifier.openProject(lastProjectId);
    }
    _lastPersistedProjectId = ref.read(comicWorkspaceProvider).project?.id;
  }

  @override
  void dispose() {
    _leftPreview.dispose();
    _rightPreview.dispose();
    _cameraNotifier.dispose();
    _imageCache.dispose();
    ComicPagePainter.clearRenderCaches();
    ComicPageRenderEngine.clearTextRenderCache();
    super.dispose();
  }

  void _toggleChannelSettingsPopover(BuildContext anchorContext) {
    if (_channelPopoverAnchor != null) {
      setState(() => _channelPopoverAnchor = null);
      return;
    }
    setState(() => _channelPopoverAnchor = genAbove(anchorContext, dy: 10));
  }

  void _closeChannelPopover() {
    if (_channelPopoverAnchor != null) {
      setState(() => _channelPopoverAnchor = null);
    }
  }

  void _saveSetting<T>(String key, T value) {
    unawaited(
      ref.read(localStorageServiceProvider).setSetting<T>(key, value).onError(
        (_, _) {},
      ),
    );
  }

  void _run(Future<void> Function() task) {
    if (!mounted) return;
    unawaited(
      Future<void>.sync(task).catchError((Object error) {
        if (mounted) AppToast.error(context, error.toString());
      }),
    );
  }

  // ==================== 块库侧栏（安全插入到当前分镜 comic: scope） ====================

  Future<void> _insertBlockIntoComicScope(
    String blockId,
    String projectId,
    String pageId,
    ComicPanel panel,
  ) async {
    final activeTarget = ref.read(pillActiveEditorTargetProvider);
    final prefix = 'comic:$projectId:$pageId:${panel.id}:';
    final scope =
        (activeTarget != null && activeTarget.scope.startsWith(prefix))
        ? activeTarget.scope
        : ComicPanelPillScopes.main(projectId, pageId, panel.id);
    final lane = pillWorkspaceProvider(scope);
    final docLen = ref.read(lane).document.text.length;
    final offset =
        (activeTarget != null && activeTarget.scope == scope
                ? activeTarget.caret
                : docLen)
            .clamp(0, docLen);
    insertPromptBlockBundle(ref, scope: scope, offset: offset, blockId: blockId);
    await ref.read(blocksPreferencesProvider.notifier).recordUse(blockId);
  }

  // ==================== 生图报价与调度（零污染主生图状态） ====================

  int _estimateSinglePanelCost(ComicPanel panel) {
    final subscription = ref.read(subscriptionNotifierProvider).subscription;
    final cfg = panel.genConfig;
    final fakePrecise = [
      for (final p in cfg.preciseReferences)
        if (p.enabled)
          PreciseReference(
            image: Uint8List(1),
            type: p.type,
            preferSameOutfit: p.preferSameOutfit,
            strength: p.strength,
            fidelity: p.fidelity,
            enabled: p.enabled,
          ),
    ];
    final params = cfg.toRequestImageParams(
      sourceBytes: cfg.img2imgEnabled && cfg.sourceImagePath != null
          ? Uint8List(1)
          : null,
      maskBytes: cfg.img2imgEnabled && cfg.maskImagePath != null
          ? Uint8List(1)
          : null,
      vibeReferencesLoaded: cfg.vibeReferences
          .where((v) => v.reference.enabled)
          .map((v) => v.reference)
          .toList(),
      preciseReferencesLoaded: fakePrecise,
    );
    return generationRequestCost(
      params,
      const ImageWorkflowState(),
      subscription,
      1,
      batchCountOverride: cfg.batchCount,
    );
  }

  /// 对目标分镜格的全部 `comic:` 药丸 scope 执行独立随机 roll 并写回分镜配置。
  void _rollComicPanelScopes(
    String projectId,
    String pageId,
    ComicPanel panel,
  ) {
    final scopes = ComicPanelPillScopes.allForPanel(projectId, pageId, panel);
    final rolled = ref.read(pillRollCoordinatorProvider).rollScopes(scopes);
    if (rolled.isEmpty) return;

    final mainScope = ComicPanelPillScopes.main(projectId, pageId, panel.id);
    final negScope = ComicPanelPillScopes.neg(projectId, pageId, panel.id);
    ref.read(comicWorkspaceProvider.notifier).updatePanelGenConfig(
      panel.id,
      (current) {
        var next = current;
        if (rolled.containsKey(mainScope)) {
          next = next.copyWith(
            imageParams: next.imageParams.copyWith(prompt: rolled[mainScope]!),
            promptPillJson: ref
                .read(pillWorkspaceProvider(mainScope))
                .document
                .toJson(),
          );
        }
        if (rolled.containsKey(negScope)) {
          next = next.copyWith(
            imageParams: next.imageParams.copyWith(
              negativePrompt: rolled[negScope]!,
            ),
            negativePillJson: ref
                .read(pillWorkspaceProvider(negScope))
                .document
                .toJson(),
          );
        }
        var charConfig = next.characterConfig;
        final posJsons = Map<String, Map<String, dynamic>>.of(
          next.characterPromptPillJsons,
        );
        final negJsons = Map<String, Map<String, dynamic>>.of(
          next.characterNegativePillJsons,
        );
        for (final c in charConfig.characters) {
          final cp = ComicPanelPillScopes.charPos(
            projectId,
            pageId,
            panel.id,
            c.id,
          );
          if (rolled.containsKey(cp)) {
            charConfig = charConfig.updateCharacter(
              c.copyWith(prompt: rolled[cp]!),
            );
            posJsons[c.id] = ref
                .read(pillWorkspaceProvider(cp))
                .document
                .toJson();
          }
          final cn = ComicPanelPillScopes.charNeg(
            projectId,
            pageId,
            panel.id,
            c.id,
          );
          if (rolled.containsKey(cn)) {
            final latestC = charConfig.findCharacterById(c.id) ?? c;
            charConfig = charConfig.updateCharacter(
              latestC.copyWith(negativePrompt: rolled[cn]!),
            );
            negJsons[c.id] = ref
                .read(pillWorkspaceProvider(cn))
                .document
                .toJson();
          }
        }
        return next.copyWith(
          characterConfig: charConfig,
          characterPromptPillJsons: posJsons,
          characterNegativePillJsons: negJsons,
        );
      },
      projectId: projectId,
      pageId: pageId,
    );
  }

  Future<void> _generateSelectedPanel() async {
    final ws = ref.read(comicWorkspaceProvider);
    final project = ws.project;
    final page = ws.activePage;
    final panel = ws.selectedPanel;
    if (project == null || page == null || panel == null) return;

    final cost = _estimateSinglePanelCost(panel);
    final confirmed = await AssetProtectionGuard.confirmHighAnlasCost(
      context: context,
      ref: ref,
      cost: cost,
    );
    if (!confirmed || !mounted) return;

    _rollComicPanelScopes(project.id, page.id, panel);
    final ok = await ref
        .read(comicGenerationOrchestratorProvider.notifier)
        .generatePanel(
          projectId: project.id,
          pageId: page.id,
          panelId: panel.id,
        );
    if (!mounted) return;
    if (!ok) {
      final err = ref.read(comicGenerationOrchestratorProvider).lastError;
      if (err != null && err.isNotEmpty) {
        AppToast.error(context, err);
      }
    }
  }

  Future<void> _generateAllPanelsInPage() async {
    final ws = ref.read(comicWorkspaceProvider);
    final project = ws.project;
    final page = ws.activePage;
    if (project == null || page == null) return;

    final editableLayers = page.layers
        .where((l) => l.visible && !l.locked)
        .map((l) => l.id)
        .toSet();
    final targetPanels = page.panels
        .where((p) => editableLayers.contains(p.layerId))
        .toList();
    if (targetPanels.isEmpty) {
      AppToast.info(context, '当前页没有可生成的分镜格');
      return;
    }

    var totalCost = 0;
    for (final p in targetPanels) {
      totalCost += _estimateSinglePanelCost(p);
    }
    final confirmed = await AssetProtectionGuard.confirmHighAnlasCost(
      context: context,
      ref: ref,
      cost: totalCost,
    );
    if (!confirmed || !mounted) return;

    for (final p in targetPanels) {
      _rollComicPanelScopes(project.id, page.id, p);
    }

    await ref
        .read(comicGenerationOrchestratorProvider.notifier)
        .generateAllPanelsInActivePage();
    if (!mounted) return;
    final err = ref.read(comicGenerationOrchestratorProvider).lastError;
    if (err != null && err.isNotEmpty) {
      AppToast.error(context, err);
    }
  }

  // ==================== 选图 / 导入 / 导出 / 另存主画廊 ====================

  Future<void> _uploadPanelImageFromFile(String panelId) async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp'],
      allowMultiple: false,
      withData: true,
    );
    if (picked == null || picked.files.isEmpty || !mounted) return;
    final file = picked.files.first;
    final bytes = file.bytes ?? await File(file.path!).readAsBytes();
    final dims = NaiResolutionAdapter.readImageSize(bytes);
    final ext = (file.extension ?? 'png').toLowerCase();
    await ref
        .read(comicWorkspaceProvider.notifier)
        .importImageToPanel(
          panelId,
          bytes,
          naturalWidth: dims?.$1 ?? 1024,
          naturalHeight: dims?.$2 ?? 1024,
          extension: ext,
        );
  }

  Future<void> _pickPanelImageFromGallery(String panelId) async {
    final picked = await ComicGalleryPickerDialog.show(context);
    if (picked == null || !mounted) return;
    await ref
        .read(comicWorkspaceProvider.notifier)
        .importImageToPanel(
          panelId,
          picked.bytes,
          naturalWidth: picked.width,
          naturalHeight: picked.height,
        );
  }

  Future<void> _saveSelectedPanelToMainGallery() async {
    final ws = ref.read(comicWorkspaceProvider);
    final project = ws.project;
    final panel = ws.selectedPanel;
    if (project == null || panel == null || !panel.hasImage) return;
    final savedPath = await ref
        .read(comicGenerationOrchestratorProvider.notifier)
        .savePanelImageToMainGallery(
          projectId: project.id,
          relativeAssetPath: panel.imagePath!,
          seed: panel.genConfig.lastGeneratedSeed,
        );
    if (!mounted) return;
    if (savedPath != null) {
      AppToast.success(context, '已另存分镜图到 WOF 主画廊');
    } else {
      AppToast.error(context, '另存分镜图失败');
    }
  }

  Future<void> _exportComic(ComicExportFormat format) async {
    final ws = ref.read(comicWorkspaceProvider);
    final project = ws.project;
    final page = ws.activePage;
    if (project == null || page == null) return;

    await ref.read(comicWorkspaceProvider.notifier).saveNow();
    if (!mounted) return;

    final exportService = ref.read(comicExportServiceProvider);
    final safeTitle = project.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');

    switch (format) {
      case ComicExportFormat.singlePagePng:
        final savePath = await FilePicker.platform.saveFile(
          dialogTitle: '导出当前漫画页 PNG',
          fileName: '${safeTitle}_p${page.order + 1}.png',
          type: FileType.custom,
          allowedExtensions: const ['png'],
        );
        if (savePath == null || !mounted) return;
        final pngs = await exportService.exportPageSplitPngs(project.id, page);
        if (pngs.length == 1) {
          final safe = await AssetProtectionGuard.resolveNonOverwritingPath(
            savePath,
          );
          await File(safe).writeAsBytes(pngs.first, flush: true);
        } else {
          final base = savePath.toLowerCase().endsWith('.png')
              ? savePath.substring(0, savePath.length - 4)
              : savePath;
          for (var i = 0; i < pngs.length; i++) {
            final safe = await AssetProtectionGuard.resolveNonOverwritingPath(
              '${base}_${i + 1}.png',
            );
            await File(safe).writeAsBytes(pngs[i], flush: true);
          }
        }
        if (mounted) AppToast.success(context, '已导出当前漫画页');

      case ComicExportFormat.allPagesZip:
        final savePath = await FilePicker.platform.saveFile(
          dialogTitle: '导出整本漫画图片 ZIP',
          fileName: '${safeTitle}_pages.zip',
          type: FileType.custom,
          allowedExtensions: const ['zip'],
        );
        if (savePath == null || !mounted) return;
        final bytes = await exportService.exportProjectImagesZip(project);
        final safe = await AssetProtectionGuard.resolveNonOverwritingPath(
          savePath,
        );
        await File(safe).writeAsBytes(bytes, flush: true);
        if (mounted) AppToast.success(context, '已导出整本漫画图片 ZIP');

      case ComicExportFormat.projectPackage:
        final savePath = await FilePicker.platform.saveFile(
          dialogTitle: '导出可编辑漫画工程包',
          fileName: '$safeTitle.wofcomic.zip',
          type: FileType.custom,
          allowedExtensions: const ['zip'],
        );
        if (savePath == null || !mounted) return;
        final bytes = await exportService.exportEditableProjectZip(
          project,
          customTemplates: ws.customTemplates,
        );
        final safe = await AssetProtectionGuard.resolveNonOverwritingPath(
          savePath,
        );
        await File(safe).writeAsBytes(bytes, flush: true);
        if (mounted) AppToast.success(context, '已导出漫画工程包');
    }
  }

  Future<void> _importProjectPackage() async {
    final picked = await FilePicker.platform.pickFiles(
      dialogTitle: '导入漫画工程包 (.wofcomic.zip)',
      type: FileType.custom,
      allowedExtensions: const ['zip'],
      allowMultiple: false,
      withData: true,
    );
    if (picked == null || picked.files.isEmpty || !mounted) return;
    final file = picked.files.first;
    final bytes = file.bytes ?? await File(file.path!).readAsBytes();
    await ref
        .read(comicWorkspaceProvider.notifier)
        .importEditableProjectZip(bytes);
    if (mounted) AppToast.success(context, '已导入漫画工程包');
  }

  Future<void> _openExternalUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
        mounted) {
      AppToast.error(context, '无法打开链接：$url');
    }
  }

  // ==================== 2.0 调色历史 / 字体导入 / 模板包导入导出与管理中心 ====================

  void _recordRecentColor(int argb) {
    final next = <int>[
      argb,
      for (final existing in _recentColors)
        if (existing != argb) existing,
    ];
    if (next.length > _maxRecentColors) {
      next.removeRange(_maxRecentColors, next.length);
    }
    setState(() => _recentColors = next);
    _saveSetting<List<int>>(StorageKeys.comicWorkspaceRecentColors, next);
  }

  Future<void> _importCustomFonts() async {
    final picked = await FilePicker.platform.pickFiles(
      dialogTitle: '导入自定义漫画字体 (.ttf / .otf)',
      type: FileType.custom,
      allowedExtensions: const ['ttf', 'otf'],
      allowMultiple: true,
    );
    if (picked == null || picked.files.isEmpty || !mounted) return;
    final fontNotifier = ref.read(comicFontProvider.notifier);
    var importedCount = 0;
    String? lastName;
    for (final file in picked.files) {
      final path = file.path;
      if (path == null || path.trim().isEmpty) continue;
      final opt = await fontNotifier.importFontFile(path);
      if (opt != null) {
        importedCount++;
        lastName = opt.displayNameZh;
      }
    }
    if (!mounted) return;
    if (importedCount == 1 && lastName != null) {
      AppToast.success(context, '已导入并注册自定义字体「$lastName」');
    } else if (importedCount > 1) {
      AppToast.success(context, '已成功导入并注册 $importedCount 款自定义字体');
    } else {
      AppToast.info(context, '未导入有效字体文件');
    }
  }

  Future<void> _refreshCustomFonts() async {
    await ref.read(comicFontProvider.notifier).refreshCustomFonts();
    if (mounted) {
      AppToast.info(context, '已刷新自定义漫画字体');
    }
  }

  Future<void> _deleteCustomFont(ComicFontOption font) async {
    final ok = await ref.read(comicFontProvider.notifier).deleteCustomFont(font);
    if (mounted && ok) {
      AppToast.info(context, '已删除自定义字体「${font.displayNameZh}」');
    }
  }

  Future<void> _saveCustomTextPreset(ComicTextStylePreset preset) async {
    final saved = await ref
        .read(comicFontProvider.notifier)
        .saveCustomPreset(preset);
    if (mounted) {
      AppToast.success(context, '已保存文字样式预设「${saved.name}」');
    }
  }

  Future<void> _deleteCustomTextPreset(String presetId) async {
    final ok = await ref
        .read(comicFontProvider.notifier)
        .deleteCustomPreset(presetId);
    if (mounted && ok) {
      AppToast.info(context, '已删除自定义文字样式预设');
    }
  }

  Future<void> _exportTemplatesBundle(List<String> templateIds) async {
    if (templateIds.isEmpty) {
      AppToast.info(context, '请先选择要导出的分镜模板');
      return;
    }
    final jsonStr = ref
        .read(comicWorkspaceProvider.notifier)
        .exportTemplatesBundle(templateIds);
    final savePath = await FilePicker.platform.saveFile(
      dialogTitle: '导出分镜模板包 (.json)',
      fileName: 'wof_comic_templates_${templateIds.length}.json',
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (savePath == null || !mounted) return;
    final safe = await AssetProtectionGuard.resolveNonOverwritingPath(savePath);
    await File(safe).writeAsString(jsonStr, flush: true);
    if (mounted) {
      AppToast.success(context, '已导出 ${templateIds.length} 套分镜模板');
    }
  }

  Future<void> _importTemplatesBundle() async {
    final picked = await FilePicker.platform.pickFiles(
      dialogTitle: '导入分镜模板包 (.json)',
      type: FileType.custom,
      allowedExtensions: const ['json'],
      allowMultiple: false,
      withData: true,
    );
    if (picked == null || picked.files.isEmpty || !mounted) return;
    final file = picked.files.first;
    final rawJson = file.bytes != null
        ? utf8.decode(file.bytes!)
        : await File(file.path!).readAsString();
    await ref
        .read(comicWorkspaceProvider.notifier)
        .importTemplatesBundle(rawJson);
  }

  void _openTemplateManagerDialog() {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.36),
      builder: (dialogCtx) => Center(
        child: Material(
          type: MaterialType.transparency,
          child: Consumer(
            builder: (context, dialogRef, _) {
              final liveWs = dialogRef.watch(comicWorkspaceProvider);
              final liveProject = liveWs.project;
              final livePage = liveWs.displayPage;
              if (liveProject == null || livePage == null) {
                return const SizedBox.shrink();
              }
              final liveWsNotifier = dialogRef.read(
                comicWorkspaceProvider.notifier,
              );
              final liveStickerNotifier = dialogRef.read(
                comicStickerProvider.notifier,
              );
              return ComicTemplateManagerDialog(
                state: ComicRightDrawerState(
                  activeTab: ComicRightDrawerTab.templates,
                  project: liveProject,
                  activePage: livePage,
                  projectSummaries: liveWs.projects,
                  activePanelId: liveWs.selectedPanelId,
                  activeElementId: liveWs.selectedElementId,
                  activeLayerId: liveWs.activeLayerId,
                  templates: builtinComicTemplates,
                  customTemplates: liveWs.customTemplates,
                  templateOverrides: liveWs.templateOverrides,
                  resolvedCategories: liveWs.resolvedCategories,
                  mirrorTemplateForRtl: liveWs.mirrorTemplateForRtl,
                  recentColors: _recentColors,
                ),
                callbacks: _buildRightDrawerCallbacks(
                  ws: liveWs,
                  wsNotifier: liveWsNotifier,
                  stickerNotifier: liveStickerNotifier,
                  page: livePage,
                ),
                onClose: () => Navigator.of(dialogCtx).pop(),
              );
            },
          ),
        ),
      ),
    );
  }

  ComicRightDrawerCallbacks _buildRightDrawerCallbacks({
    required ComicWorkspaceState ws,
    required ComicWorkspaceNotifier wsNotifier,
    required ComicStickerNotifier stickerNotifier,
    required ComicPage page,
  }) {
    return ComicRightDrawerCallbacks(
      onTabChanged: (tab) => setState(() => _rightTab = tab),
      onCollapse: () {
        setState(() => _rightOpen = false);
        _saveSetting(
          StorageKeys.comicWorkspaceRightPanelVisible,
          false,
        );
      },
      // Tab 1: 分镜 & 图层
      onSelectPanel: wsNotifier.selectPanel,
      onTogglePanelType: (panelId) {
        final target = page.panels
            .where((p) => p.id == panelId)
            .firstOrNull;
        if (target == null) return;
        wsNotifier.convertPanelType(
          panelId,
          target.type == ComicPanelType.overlay
              ? ComicPanelType.normal
              : ComicPanelType.overlay,
        );
      },
      onReorderPanel: (panelId, delta) {
        wsNotifier.selectPanel(panelId);
        wsNotifier.moveSelectionOrder(delta);
      },
      onDeletePanel: _handleDeletePanel,
      onAddPanel: (type) => _handleAddQuickPanel(type: type),
      onSelectLayer: wsNotifier.selectLayer,
      onToggleLayerVisible: wsNotifier.toggleLayerVisibility,
      onToggleLayerLocked: wsNotifier.toggleLayerLocked,
      onLayerOpacityChanged: wsNotifier.setLayerOpacity,
      onReorderLayer: wsNotifier.reorderLayer,
      onAddLayer: (kind) => wsNotifier.addLayer(
        '图层 ${page.layers.length + 1}',
        kind: kind,
      ),
      onDeleteLayer: wsNotifier.deleteEmptyLayer,
      onRenameLayer: wsNotifier.renameLayer,
      // Tab 2: 模板库 & 模板管理中心
      onToggleMirrorRtl: (value) {
        wsNotifier.setMirrorTemplateForRtl(value);
        _saveSetting(
          StorageKeys.comicWorkspaceTemplateMirrorRtl,
          value,
        );
      },
      onApplyTemplate: (tpl) {
        final liveWs = ref.read(comicWorkspaceProvider);
        final livePage = liveWs.displayPage ?? page;
        if (liveWs.isOverviewMode) {
          wsNotifier.addPageFromTemplate(tpl);
        } else if (livePage.panels.any(
          (p) => p.hasImage || p.genConfig.hasConfiguredTask,
        )) {
          wsNotifier.replacePageWithTemplate(livePage.id, tpl);
        } else {
          wsNotifier.applyTemplate(tpl);
        }
      },
      onAddPageFromTemplate: (tpl) => wsNotifier.addPageFromTemplate(tpl),
      onReplacePageWithTemplate: (pageId, tpl) =>
          wsNotifier.replacePageWithTemplate(pageId, tpl),
      onAddTemplateAsOverlayLayer: (pageId, tpl) =>
          wsNotifier.addTemplateAsOverlayLayer(pageId, tpl),
      onSaveCurrentPageAsTemplate: (name) => _run(
        () => wsNotifier.saveActivePageAsCustomTemplate(name),
      ),
      onDeleteCustomTemplate: (id) =>
          _run(() => wsNotifier.deleteCustomTemplate(id)),
      onOpenTemplateManager: _openTemplateManagerDialog,
      onMoveTemplatesToCategory: (ids, targetCatId) => _run(
        () => wsNotifier.moveTemplatesToCategory(ids, targetCatId),
      ),
      onReorderTemplatesInCategory: (catId, oldIdx, newIdx) => _run(
        () => wsNotifier.reorderTemplatesInCategory(catId, oldIdx, newIdx),
      ),
      onCreateCustomTemplateCategory: (name) => _run(
        () => wsNotifier.createCustomTemplateCategory(name),
      ),
      onRenameCustomTemplateCategory: (id, name) => _run(
        () => wsNotifier.renameCustomTemplateCategory(id, name),
      ),
      onDeleteCustomTemplateCategory: (id) => _run(
        () => wsNotifier.deleteCustomTemplateCategory(id),
      ),
      onToggleTemplateFavorite: (id) =>
          _run(() => wsNotifier.toggleTemplateFavorite(id)),
      onToggleTemplateHidden: (id) =>
          _run(() => wsNotifier.toggleTemplateHidden(id)),
      onRenameTemplate: (id, newName) =>
          _run(() => wsNotifier.renameTemplate(id, newName)),
      onOverwriteCustomTemplateFromActivePage: (id) => _run(
        () => wsNotifier.overwriteCustomTemplateFromActivePage(id),
      ),
      onResetTemplateCatalogOverrides: () =>
          _run(wsNotifier.resetTemplateCatalogOverrides),
      onExportTemplatesBundle: (ids) =>
          _run(() => _exportTemplatesBundle(ids)),
      onImportTemplatesBundle: () => _run(_importTemplatesBundle),
      onColorCommitted: _recordRecentColor,
      // Tab 3: 贴纸库
      onInsertSticker: (sticker) {
        setState(() => _activeSticker = sticker);
        _handleInsertSticker(sticker);
      },
      onToggleStickerFavorite: (id) =>
          _run(() => stickerNotifier.toggleFavorite(id)),
      onRefreshStickers: () => _run(() async {
        _imageCache.clearFailures();
        await stickerNotifier.refreshCustomStickers();
      }),
      onOpenCustomStickersDir: () =>
          _run(stickerNotifier.openCustomFolder),
      onOpenExternalSourceUrl: (url) =>
          _run(() => _openExternalUrl(url)),
      onApplyStickerStyleToSelected: ({
        tintColorValue,
        clearTint = false,
        blendMode,
        tileable,
      }) {
        final sel = ws.selectedElement;
        if (sel == null || sel.kind != ComicElementKind.sticker) {
          return;
        }
        final isDiscreteToggle =
            blendMode != null || tileable != null || clearTint;
        wsNotifier.updateElement(
          sel.id,
          (cur) => cur.copyWith(
            tintColorValue: tintColorValue,
            clearTintColor: clearTint,
            blendMode: blendMode,
            tileable: tileable,
          ),
          coalesceUndo: !isDiscreteToggle,
        );
      },
      // Tab 4: 页面 & 工程
      onSelectProject: (id) => _run(() => wsNotifier.openProject(id)),
      onCreateProject: (title) => _run(
        () => wsNotifier.createProject(title: title),
      ),
      onRenameProject: (title) =>
          _run(() => wsNotifier.renameProject(title)),
      onDeleteProject: (id) =>
          _run(() => wsNotifier.deleteProject(id)),
      onSelectPage: (pageId) {
        if (ref.read(comicWorkspaceProvider).isOverviewMode) {
          wsNotifier.enterPageEditMode(pageId);
        } else {
          wsNotifier.selectPage(pageId);
        }
      },
      onAddPage: (layout) => wsNotifier.addPage(layout: layout),
      onDuplicatePage: wsNotifier.duplicatePage,
      onRenamePage: wsNotifier.renamePage,
      onReorderPage: wsNotifier.reorderPage,
      onDeletePage: wsNotifier.deletePage,
      onExport: (fmt) => _run(() => _exportComic(fmt)),
      onImportProjectPackage: () => _run(_importProjectPackage),
    );
  }

  // ==================== 贴纸模型映射 ====================

  ComicStickerSection _mapStickerPack(String packId) {
    return switch (packId) {
      '01_manga_general' || 'general' => ComicStickerSection.general,
      '02_manga_monochrome' || 'doujin_bw' => ComicStickerSection.doujinBw,
      '03_mature_effects' || 'adult_fx' => ComicStickerSection.adultFx,
      'custom' => ComicStickerSection.custom,
      _ => ComicStickerSection.general,
    };
  }

  List<ComicStickerViewItem> _mapStickers(ComicStickerLibraryState st) {
    final sourceItems = st.allItems;
    if (identical(_cachedStickerItemsRef, sourceItems) &&
        identical(_cachedStickerFavsRef, st.favoriteIds) &&
        _cachedStickerShowMature == st.showMatureEffects) {
      return _cachedMappedStickers;
    }
    final mapped = List<ComicStickerViewItem>.unmodifiable([
      for (final item in sourceItems)
        if (st.showMatureEffects || !item.isMature)
          ComicStickerViewItem(
            id: item.id,
            nameZh: item.nameZh,
            nameEn: item.nameEn,
            section: _mapStickerPack(item.pack),
            category: item.category,
            categoryLabelZh: item.categoryZh,
            assetPath: item.assetPath,
            isBuiltin: item.isBuiltin,
            isSvg: item.isSvg,
            isCustom: !item.isBuiltin,
            tileable: item.tileable,
            tintable: item.tintable,
            defaultBlendMode: item.blendMode,
            defaultWidth: item.width > 0 ? item.width.toDouble() : 220.0,
            defaultHeight: item.height > 0 ? item.height.toDouble() : 220.0,
            tags: item.tags,
            isFavorite: st.isFavorite(item.id),
          ),
    ]);
    _cachedStickerItemsRef = sourceItems;
    _cachedStickerFavsRef = st.favoriteIds;
    _cachedStickerShowMature = st.showMatureEffects;
    _cachedMappedStickers = mapped;
    return mapped;
  }

  List<ComicExternalStickerSource> _mapExternalSources(
    ComicStickerLibraryState st,
  ) {
    final sourceList = st.allExternalSources;
    if (identical(_cachedExternalSourceRef, sourceList)) {
      return _cachedMappedExternalSources;
    }
    final mapped = List<ComicExternalStickerSource>.unmodifiable([
      for (final src in sourceList)
        ComicExternalStickerSource(
          id: src.id,
          name: src.name,
          url: src.url,
          descriptionZh: src.descriptionZh,
          license: src.license,
          tags: src.tags,
        ),
    ]);
    _cachedExternalSourceRef = sourceList;
    _cachedMappedExternalSources = mapped;
    return mapped;
  }

  void _prefetchImagesIfNeeded({
    required String projectId,
    required bool isOverviewMode,
    required ComicPage page,
    required List<ComicPage> pages,
    required int assetRevision,
  }) {
    if (_lastPrefetchProjectId == projectId &&
        _lastPrefetchOverview == isOverviewMode &&
        _lastPrefetchAssetRev == assetRevision &&
        (isOverviewMode
            ? identical(_lastPrefetchPagesRef, pages)
            : identical(_lastPrefetchPageRef, page))) {
      return;
    }
    _lastPrefetchProjectId = projectId;
    _lastPrefetchOverview = isOverviewMode;
    _lastPrefetchPageRef = page;
    _lastPrefetchPagesRef = pages;
    _lastPrefetchAssetRev = assetRevision;
    if (isOverviewMode) {
      _imageCache.prefetchForPages(projectId, pages);
    } else {
      _imageCache.prefetchForPage(projectId, page);
    }
  }

  // ==================== 画布回调实现 ====================

  void _handlePanelUpdated(ComicPanel panel, {bool commit = true}) {
    final ws = ref.read(comicWorkspaceProvider);
    final wsNotifier = ref.read(comicWorkspaceProvider.notifier);
    final currentPage = ws.displayPage;
    if (currentPage == null) return;

    ComicPage replaceIn(ComicPage page) => page.copyWith(
      panels: [
        for (final p in page.panels) p.id == panel.id ? panel : p,
      ],
    );

    if (!commit) {
      if (ws.ephemeralPage == null) {
        wsNotifier.beginPageDrag();
      }
      wsNotifier.updateEphemeralPage(replaceIn(currentPage));
      return;
    }

    if (ws.ephemeralPage != null) {
      wsNotifier.updateEphemeralPage(replaceIn(currentPage));
      wsNotifier.commitPageDrag();
    } else {
      wsNotifier.beginPageDrag();
      wsNotifier.updateEphemeralPage(replaceIn(currentPage));
      wsNotifier.commitPageDrag();
    }
  }

  void _handleElementUpdated(ComicElement element, {bool commit = true}) {
    final ws = ref.read(comicWorkspaceProvider);
    final wsNotifier = ref.read(comicWorkspaceProvider.notifier);
    final currentPage = ws.displayPage;
    if (currentPage == null) return;

    ComicPage replaceIn(ComicPage page) => page.copyWith(
      elements: [
        for (final e in page.elements) e.id == element.id ? element : e,
      ],
    );

    if (!commit) {
      if (ws.ephemeralPage == null) {
        wsNotifier.beginPageDrag();
      }
      wsNotifier.updateEphemeralPage(replaceIn(currentPage));
      return;
    }

    if (ws.ephemeralPage != null) {
      wsNotifier.updateEphemeralPage(replaceIn(currentPage));
      wsNotifier.commitPageDrag();
    } else {
      final prev = currentPage.elements
          .where((e) => e.id == element.id)
          .firstOrNull;
      final isDiscreteChange =
          prev != null &&
          (prev.flipX != element.flipX ||
              prev.flipY != element.flipY ||
              prev.writingMode != element.writingMode ||
              prev.tateChuYoko != element.tateChuYoko ||
              prev.italic != element.italic ||
              prev.bold != element.bold ||
              prev.glowEnabled != element.glowEnabled ||
              prev.fontFamily != element.fontFamily ||
              prev.bubble?.preset != element.bubble?.preset ||
              prev.blendMode != element.blendMode ||
              prev.tileable != element.tileable);
      wsNotifier.updateElement(
        element.id,
        (_) => element,
        coalesceUndo: !isDiscreteChange,
      );
    }
  }

  void _handleDeletePanel(String panelId) {
    final ws = ref.read(comicWorkspaceProvider);
    final project = ws.project;
    final page = ws.activePage;
    final target = page?.panels.where((p) => p.id == panelId).firstOrNull;
    final wsNotifier = ref.read(comicWorkspaceProvider.notifier);
    wsNotifier.selectPanel(panelId);
    wsNotifier.deleteSelection();
    if (project != null && page != null && target != null) {
      final scopes = ComicPanelPillScopes.allForPanel(
        project.id,
        page.id,
        target,
      );
      unawaited(ComicPanelPillScopes.forgetScopes(ref, scopes));
    }
  }

  void _handleInsertSticker(
    ComicStickerViewItem sticker, {
    Offset? center,
  }) {
    final ws = ref.read(comicWorkspaceProvider);
    final project = ws.project;
    if (project == null) return;
    ref
        .read(comicWorkspaceProvider.notifier)
        .addStickerElement(
          assetPath: sticker.assetPath,
          isBuiltin: sticker.isBuiltin,
          naturalSize: Size(sticker.defaultWidth, sticker.defaultHeight),
          stickerId: sticker.id,
          name: sticker.nameZh,
          center: center,
          blendMode: sticker.defaultBlendMode,
          tileable: sticker.tileable,
        );
    unawaited(
      ref.read(comicStickerProvider.notifier).recordRecentUse(sticker.id),
    );
    _imageCache.ensureStickerImage(
      projectId: project.id,
      assetPath: sticker.assetPath,
      isBuiltin: sticker.isBuiltin,
    );
  }

  void _handleAddQuickPanel({ComicPanelType type = ComicPanelType.normal}) {
    final ws = ref.read(comicWorkspaceProvider);
    final page = ws.activePage;
    if (page == null) return;
    final bounds = sectionBounds(
      page,
      type == ComicPanelType.overlay ? -1 : ws.activeSection,
    );
    final w = bounds.width * 0.48;
    final h = bounds.height * 0.34;
    final start = Offset(
      bounds.center.dx - w / 2,
      bounds.center.dy - h / 2,
    );
    ref
        .read(comicWorkspaceProvider.notifier)
        .addRectanglePanel(
          start,
          start + Offset(w, h),
          isOverlay: type == ComicPanelType.overlay,
        );
  }

  // ==================== 几何布局计算（与 GenerationPage 对齐） ====================

  ({double left, double right, double dock, bool leftOpen, bool rightOpen})
  _computeGeometry(double totalWidth) {
    var dock = _dockOpen && _leftOpen ? _dockWidth : 0.0;
    final leftOpen = _leftOpen;
    var left = leftOpen
        ? _leftWidth.clamp(_minLeft, _maxLeft)
        : _stripWidth;
    var rightOpen = _rightOpen;
    var right = rightOpen
        ? _rightWidth.clamp(_minRight, _maxRight)
        : _stripWidth;

    if (totalWidth - left - dock - right < _minCanvas && dock > 0) {
      dock = 0;
    }
    if (totalWidth - left - dock - right < _minCanvas && rightOpen) {
      rightOpen = false;
      right = _stripWidth;
    }
    if (totalWidth - left - dock - right < _minCanvas && leftOpen) {
      left = math.max(_minLeft, totalWidth - dock - right - _minCanvas);
    }
    return (
      left: left,
      right: right,
      dock: dock,
      leftOpen: leftOpen,
      rightOpen: rightOpen,
    );
  }

  // ==================== Build（三栏独立 Consumer + 细粒度 select 隔离） ====================

  List<ComicCharacterMarker> _buildCharacterMarkers(ComicPanel? selectedPanel) {
    if (selectedPanel == null ||
        selectedPanel.genConfig.characterConfig.globalAiChoice) {
      return const <ComicCharacterMarker>[];
    }
    final chars = selectedPanel.genConfig.characterConfig.characters;
    if (chars.isEmpty) return const <ComicCharacterMarker>[];
    return [
      for (var i = 0; i < chars.length; i++)
        () {
          final role = chars[i];
          final pos = selectedPanel.genConfig.characterConfig.resolvePosition(
            role,
          );
          return ComicCharacterMarker(
            id: role.id,
            index: i,
            label: role.customName.isNotEmpty ? role.customName : '角色 ${i + 1}',
            position: Offset(pos.column, pos.row),
            enabled: role.enabled,
            gender: role.gender.name,
          );
        }(),
    ];
  }

  Widget _buildLeftPanelColumn({
    required double width,
    required bool channelActive,
  }) {
    return Consumer(
      builder: (context, cRef, _) {
        final c = context.ui;
        final leftSlice = cRef.watch(
          comicWorkspaceProvider.select(
            (s) => (
              projectId: s.project?.id,
              pageId: s.displayPage?.id,
              panels: s.displayPage?.panels,
              layers: s.displayPage?.layers,
              selectedPanel: s.selectedPanel,
              selectedPanelNumber: s.selectedPanelNumber,
            ),
          ),
        );
        final projectId = leftSlice.projectId;
        final pageId = leftSlice.pageId;
        final panels = leftSlice.panels;
        final layers = leftSlice.layers;
        if (projectId == null ||
            pageId == null ||
            panels == null ||
            layers == null) {
          return SizedBox(width: width);
        }

        final wsNotifier = cRef.read(comicWorkspaceProvider.notifier);
        final genState = cRef.watch(comicGenerationOrchestratorProvider);
        final genNotifier = cRef.read(
          comicGenerationOrchestratorProvider.notifier,
        );
        final subscription = cRef.watch(
          subscriptionNotifierProvider.select((s) => s.subscription),
        );
        final isAuthenticated = cRef.watch(
          authNotifierProvider.select((a) => a.isAuthenticated),
        );
        final mainGenBusy = cRef.watch(
          imageGenerationNotifierProvider.select((s) => s.isGenerating),
        );

        final selectedPanel = leftSlice.selectedPanel;
        final activePanelNumber = leftSlice.selectedPanelNumber;
        final isOpus = subscription?.isOpus ?? false;
        final opusExhausted = subscription?.isOpusUsageExhausted ?? false;
        final anlasBalance = subscription?.anlasBalance;

        ComicResolutionRecommendation? recommendation;
        if (selectedPanel != null) {
          recommendation = recommendPanelResolution(
            panelBounds(selectedPanel.points),
            model: selectedPanel.genConfig.imageParams.model,
            preferOpusFree: isOpus,
            isOpus: isOpus,
            opusUsageExhausted: opusExhausted,
            steps: selectedPanel.genConfig.imageParams.steps,
            smea: selectedPanel.genConfig.imageParams.smea,
            smeaDyn: selectedPanel.genConfig.imageParams.smeaDyn,
          );
        }

        final contextBarData = ComicPanelContextBarData(
          panels: panels,
          activePanelId: selectedPanel?.id,
          activePanelNumber: activePanelNumber,
          recommendation: recommendation,
          currentWidth: selectedPanel?.genConfig.imageParams.width ?? 832,
          currentHeight: selectedPanel?.genConfig.imageParams.height ?? 1216,
          isOpus: isOpus,
          generatingPanelId: genState.activeTask?.panelId,
        );

        final singleCost = selectedPanel != null
            ? _estimateSinglePanelCost(selectedPanel)
            : null;
        final editableLayers = layers
            .where((l) => l.visible && !l.locked)
            .map((l) => l.id)
            .toSet();
        final pageQueuePanels = panels
            .where((p) => editableLayers.contains(p.layerId))
            .toList();
        final pageEstimatedCost = pageQueuePanels.fold<int>(
          0,
          (sum, p) => sum + _estimateSinglePanelCost(p),
        );

        ComicGenerateRunState runState;
        String? blockedReason;
        if (genState.status == ComicGenerationStatus.runningSingle) {
          runState = ComicGenerateRunState.generatingPanel;
        } else if (genState.status == ComicGenerationStatus.runningPage ||
            genState.status == ComicGenerationStatus.cancelling) {
          runState = ComicGenerateRunState.generatingPage;
        } else if (genState.status == ComicGenerationStatus.waitingCooldown) {
          runState = ComicGenerateRunState.cooldown;
        } else if (mainGenBusy) {
          runState = ComicGenerateRunState.blocked;
          blockedReason = '主生图运行中';
        } else if (!isAuthenticated) {
          runState = ComicGenerateRunState.blocked;
          blockedReason = '请先登录 NovelAI';
        } else if (selectedPanel == null) {
          runState = ComicGenerateRunState.blocked;
          blockedReason = '请先选择分镜格';
        } else if (selectedPanel.genConfig.imageParams.prompt.trim().isEmpty &&
            !selectedPanel.genConfig.characterConfig.characters.any(
              (ch) => ch.enabled && ch.prompt.trim().isNotEmpty,
            )) {
          runState = ComicGenerateRunState.blocked;
          blockedReason = '请输入分镜提示词';
        } else {
          runState = ComicGenerateRunState.ready;
        }

        final bottomBarData = ComicGenerateBottomBarData(
          state: runState,
          activePanelNumber: activePanelNumber,
          singlePanelCost: singleCost,
          singlePanelInsufficient:
              singleCost != null &&
              anlasBalance != null &&
              anlasBalance < singleCost,
          blockedReason: blockedReason,
          cooldownSeconds: genState.cooldownRemainingSeconds,
          singleProgress: genState.activeTask?.progress,
          pageQueueCount: pageQueuePanels.length,
          pageEstimatedTotalCost: pageEstimatedCost,
          pageProgress: genState.isPageSequence
              ? ComicPageGenerationProgress(
                  currentIndex: math.max(0, genState.queueIndex - 1),
                  totalPanels: genState.queueTotal,
                  currentPanelNumber: genState.activeTask?.panelNumber ?? 1,
                  currentPanelId: genState.activeTask?.panelId,
                  completedPanelIds: List<String>.generate(
                    genState.completedCount,
                    (i) => 'done_$i',
                  ),
                )
              : null,
        );

        final bottomBar = ComicGenerateBottomBar(
          data: bottomBarData,
          onGeneratePanel: () => _run(_generateSelectedPanel),
          onStopPanel: genNotifier.cancel,
          onGenerateAllPage: () => _run(_generateAllPanelsInPage),
          onStopAllPage: genNotifier.cancel,
        );

        final hasCustomCharPositions =
            selectedPanel != null &&
            !selectedPanel.genConfig.characterConfig.globalAiChoice &&
            selectedPanel.genConfig.characterConfig.characters.isNotEmpty;

        return GenPanelSurface(
          key: const Key('comic-left-panel'),
          width: width,
          enabled: channelActive,
          border: Border(right: BorderSide(color: c.line)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ComicPanelContextBar(
                data: contextBarData,
                onSelectPanel: wsNotifier.selectPanel,
                onApplyRecommendedResolution: selectedPanel == null
                    ? null
                    : (rw, rh) => wsNotifier.updatePanelGenConfig(
                        selectedPanel.id,
                        (cfg) => cfg.copyWith(
                          imageParams: cfg.imageParams.copyWith(
                            width: rw,
                            height: rh,
                          ),
                        ),
                      ),
                onAddPanel: _handleAddQuickPanel,
              ),
              if (selectedPanel != null && selectedPanel.hasImage)
                _PanelQuickActionStrip(
                  saveCopyToMainGallery: genState.saveCopyToMainGallery,
                  onToggleAutoCopy: genNotifier.setSaveCopyToMainGallery,
                  onSaveToMainGallery: () =>
                      _run(_saveSelectedPanelToMainGallery),
                  showCharacterMarkers: _showCharacterMarkers,
                  hasCustomCharPositions: hasCustomCharPositions,
                  onToggleCharacterMarkers: () => setState(
                    () => _showCharacterMarkers = !_showCharacterMarkers,
                  ),
                ),
              Expanded(
                child: selectedPanel != null
                    ? ComicPanelEditorWiring(
                        projectId: projectId,
                        pageId: pageId,
                        panel: selectedPanel,
                        projectRepository: cRef.read(
                          comicProjectRepositoryProvider,
                        ),
                        onUpdateConfig: (updater) =>
                            wsNotifier.updatePanelGenConfig(
                              selectedPanel.id,
                              updater,
                              projectId: projectId,
                              pageId: pageId,
                            ),
                        onCollapseLeft: () => setState(() => _leftOpen = false),
                        dockOpen: _dockOpen,
                        onDockOpenChanged: (open) =>
                            setState(() => _dockOpen = open),
                        bottom: bottomBar,
                        onGenerateSingle: () => _run(_generateSelectedPanel),
                        onStopGeneration: genNotifier.cancel,
                        isGenerating: genState.isRunning,
                        generationProgress: genState.activeTask?.progress,
                      )
                    : Column(
                        children: [
                          Expanded(
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                spacing: 10,
                                children: [
                                  Text(
                                    '在画布上选择或新建一个分镜格',
                                    style: UiText.sans(13, color: c.muted),
                                  ),
                                  UiPressable(
                                    onTap: _handleAddQuickPanel,
                                    builder: (ctx, hover) => Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        color: hover ? c.hover : c.control,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: c.line),
                                      ),
                                      child: Text(
                                        '+ 新建分镜格',
                                        style: UiText.sans(
                                          12.5,
                                          weight: FontWeight.w600,
                                          color: c.ink,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          bottomBar,
                        ],
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBlocksDockColumn({
    required double width,
    required bool channelActive,
  }) {
    return Consumer(
      builder: (context, cRef, _) {
        final c = context.ui;
        final dockSlice = cRef.watch(
          comicWorkspaceProvider.select(
            (s) => (
              projectId: s.project?.id,
              pageId: s.displayPage?.id,
              selectedPanel: s.selectedPanel,
            ),
          ),
        );
        final projectId = dockSlice.projectId;
        final pageId = dockSlice.pageId;
        final selectedPanel = dockSlice.selectedPanel;
        if (projectId == null || pageId == null || selectedPanel == null) {
          return const SizedBox.shrink();
        }
        return GenPanelSurface(
          key: const Key('comic-blocks-dock'),
          width: width,
          enabled: channelActive,
          border: Border(right: BorderSide(color: c.line)),
          child: BlocksDockWiring(
            fallbackScope: ComicPanelPillScopes.main(
              projectId,
              pageId,
              selectedPanel.id,
            ),
            onInsert: (id) => _insertBlockIntoComicScope(
              id,
              projectId,
              pageId,
              selectedPanel,
            ),
          ),
        );
      },
    );
  }

  Widget _buildCenterCanvasColumn({
    required double outsideRightWidth,
    required bool channelActive,
    required String? activeChannelLabel,
  }) {
    return Expanded(
      key: const Key('comic-canvas-host'),
      child: Consumer(
        builder: (context, cRef, _) {
          final canvasSlice = cRef.watch(
            comicWorkspaceProvider.select(
              (s) => (
                projectId: s.project?.id,
                pages: s.project?.pages,
                page: s.displayPage,
                viewMode: s.viewMode,
                overviewColumns: s.overviewColumns,
                selectedPanelId: s.selectedPanelId,
                selectedElementId: s.selectedElementId,
                selectedPanel: s.selectedPanel,
                activeLayerId: s.activeLayerId,
                activeSection: s.activeSection,
                activeTool: s.activeTool,
                cutGutter: s.cutGutter,
                brushColorValue: s.brushColorValue,
                brushWidth: s.brushWidth,
                mirrorTemplateForRtl: s.mirrorTemplateForRtl,
                canUndo: s.canUndo,
                canRedo: s.canRedo,
                isSaving: s.isSaving,
                isDirty: s.isDirty,
                assetRevision: s.assetRevision,
              ),
            ),
          );
          final projectId = canvasSlice.projectId;
          final pages = canvasSlice.pages;
          final page = canvasSlice.page;
          if (projectId == null || pages == null || page == null) {
            return const SizedBox.shrink();
          }

          final wsNotifier = cRef.read(comicWorkspaceProvider.notifier);
          final fontNotifier = cRef.read(comicFontProvider.notifier);
          final generatingPanelId = cRef.watch(
            comicGenerationOrchestratorProvider.select(
              (s) => s.activeTask?.panelId,
            ),
          );
          final fontSlice = cRef.watch(
            comicFontProvider.select(
              (s) => (fonts: s.allFonts, presets: s.allPresets),
            ),
          );

          final isOverviewMode = canvasSlice.viewMode == ComicViewMode.overview;
          _prefetchImagesIfNeeded(
            projectId: projectId,
            isOverviewMode: isOverviewMode,
            page: page,
            pages: pages,
            assetRevision: canvasSlice.assetRevision,
          );

          final selectedPanel = canvasSlice.selectedPanel;
          final characterMarkers = _buildCharacterMarkers(selectedPanel);
          final pageIndex = math.max(
            0,
            pages.indexWhere((p) => p.id == page.id),
          );
          final saveStatus = canvasSlice.isSaving
              ? ComicSaveStatus.saving
              : (canvasSlice.isDirty
                    ? ComicSaveStatus.dirty
                    : ComicSaveStatus.saved);

          return ValueListenableBuilder<int>(
            valueListenable: _imageCache.revisionListenable,
            builder: (_, _, _) => ComicCanvasView(
              cameraNotifier: _cameraNotifier,
              state: ComicCanvasUiState(
                page: page,
                pages: pages,
                viewMode: canvasSlice.viewMode,
                overviewColumns: canvasSlice.overviewColumns,
                channelBackdropActive: channelActive,
                activeChannelLabel: activeChannelLabel,
                showGuideCard: !_guideCollapsed,
                recentColors: _recentColors,
                fonts: fontSlice.fonts,
                textPresets: fontSlice.presets,
                mirrorTemplateForRtl: canvasSlice.mirrorTemplateForRtl,
                activePanelId: canvasSlice.selectedPanelId,
                activeElementId: canvasSlice.selectedElementId,
                activeLayerId: canvasSlice.activeLayerId,
                activeSection: canvasSlice.activeSection,
                activeTool: canvasSlice.activeTool,
                isAdjustingImage: _isAdjustingImage,
                snapEnabled: _snapEnabled,
                showGrid: _showGrid,
                showPanelBadges: _showPanelBadges,
                gutter: canvasSlice.cutGutter,
                brushColorValue: canvasSlice.brushColorValue,
                brushWidth: canvasSlice.brushWidth,
                brushOpacity: _brushOpacity,
                activeBubblePreset: _activeBubblePreset,
                activeWritingMode: _activeWritingMode,
                activeSticker: _activeSticker,
                canUndo: canvasSlice.canUndo,
                canRedo: canvasSlice.canRedo,
                saveStatus: saveStatus,
                pageIndex: pageIndex,
                pageCount: pages.length,
                generatingPanelId: generatingPanelId,
                characterMarkers: characterMarkers,
                showCharacterMarkers:
                    _showCharacterMarkers && characterMarkers.isNotEmpty,
                decodedImages: _imageCache.snapshot,
                decodedImagesRevision: _imageCache.revision,
                outsideRightWidth: outsideRightWidth,
              ),
              callbacks: ComicCanvasCallbacks(
                onSelectPanel: (id) {
                  wsNotifier.selectPanel(id);
                  if (id == null && _isAdjustingImage) {
                    setState(() => _isAdjustingImage = false);
                  }
                },
                onSelectElement: (id) {
                  wsNotifier.selectElement(id);
                  if (_isAdjustingImage) {
                    setState(() => _isAdjustingImage = false);
                  }
                },
                onSelectSection: wsNotifier.setActiveSection,
                onToolChanged: (tool) {
                  wsNotifier.setActiveTool(tool);
                  if (tool != ComicTool.select && _isAdjustingImage) {
                    setState(() => _isAdjustingImage = false);
                  }
                },
                onToggleSnap: (v) => setState(() => _snapEnabled = v),
                onToggleGrid: (v) => setState(() => _showGrid = v),
                onTogglePanelBadges: (v) =>
                    setState(() => _showPanelBadges = v),
                onToggleAdjustImage: (v) =>
                    setState(() => _isAdjustingImage = v),
                onGutterChanged: wsNotifier.setCutGutter,
                onBrushChanged: ({colorValue, width, opacity}) {
                  if (colorValue != null) {
                    wsNotifier.setBrushColor(colorValue);
                  }
                  if (width != null) wsNotifier.setBrushWidth(width);
                  if (opacity != null) {
                    setState(() => _brushOpacity = opacity.clamp(0.05, 1.0));
                  }
                },
                onBubblePresetChanged: (preset) =>
                    setState(() => _activeBubblePreset = preset),
                onWritingModeChanged: (mode) =>
                    setState(() => _activeWritingMode = mode),
                onLayoutChanged: wsNotifier.changeActivePageLayout,
                onReadingDirectionChanged: wsNotifier.setReadingDirection,
                onPageSizeChanged: wsNotifier.resizeActivePage,
                onPanelUpdated: _handlePanelUpdated,
                onAddPanel: (panel) {
                  final rect = panelBounds(panel.points);
                  wsNotifier.addRectanglePanel(
                    rect.topLeft,
                    rect.bottomRight,
                    isOverlay: panel.type == ComicPanelType.overlay,
                  );
                },
                onSplitPanel: wsNotifier.splitPanel,
                onDeletePanel: _handleDeletePanel,
                onUploadPanelImage: (id) =>
                    _run(() => _uploadPanelImageFromFile(id)),
                onPickPanelImageFromGallery: (id) =>
                    _run(() => _pickPanelImageFromGallery(id)),
                onClearPanelImage: wsNotifier.clearPanelImage,
                onFitPanelImage: (panelId, fit) {
                  final target = page.panels
                      .where((p) => p.id == panelId)
                      .firstOrNull;
                  final natural = target?.imageNaturalSize;
                  if (target == null || natural == null) return;
                  final placement = fitPanelImage(
                    target.points,
                    natural,
                    fit: fit,
                  );
                  wsNotifier.updatePanelImageTransform(
                    panelId,
                    offset: placement.offset,
                    scale: placement.scale,
                    rotationDeg: 0.0,
                  );
                },
                onAddElement: (el) {
                  switch (el.kind) {
                    case ComicElementKind.bubble:
                      final created = wsNotifier.addSpeechBubble(
                        el.bubble?.preset ?? _activeBubblePreset,
                        center: el.rect.center,
                        text: el.text,
                      );
                      if (created != null) {
                        wsNotifier.updateElement(
                          created.id,
                          (cur) => cur.copyWith(
                            x: el.x,
                            y: el.y,
                            width: el.width,
                            height: el.height,
                            writingMode: el.writingMode,
                          ),
                        );
                      }
                    case ComicElementKind.text:
                      wsNotifier.addTextElement(
                        el.rect,
                        text: el.text,
                        writingMode: el.writingMode,
                      );
                    case ComicElementKind.sticker:
                      if (el.stickerAssetPath != null) {
                        wsNotifier.addStickerElement(
                          assetPath: el.stickerAssetPath!,
                          isBuiltin: el.stickerIsBuiltin,
                          naturalSize: Size(el.width, el.height),
                          stickerId: el.stickerId,
                          name: el.name,
                          center: el.rect.center,
                          blendMode: el.blendMode,
                          tintColorValue: el.tintColorValue,
                          tileable: el.tileable,
                        );
                      }
                  }
                },
                onElementUpdated: _handleElementUpdated,
                onDeleteElement: (id) {
                  wsNotifier.selectElement(id);
                  wsNotifier.deleteSelection();
                },
                onDropStickerAt: (sticker, pagePt) =>
                    _handleInsertSticker(sticker, center: pagePt),
                onAddStroke: (stroke) => wsNotifier.addStroke(
                  stroke.points,
                  isEraser: stroke.isEraser,
                ),
                onCharacterPositionChanged: (charId, norm) {
                  if (selectedPanel == null) return;
                  wsNotifier.updatePanelGenConfig(selectedPanel.id, (cfg) {
                    final role = cfg.characterConfig.findCharacterById(charId);
                    if (role == null) return cfg;
                    return cfg.copyWith(
                      characterConfig: cfg.characterConfig
                          .copyWith(globalAiChoice: false)
                          .updateCharacter(
                            role.copyWith(
                              positionMode:
                                  char_model.CharacterPositionMode.custom,
                              customPosition: char_model.CharacterPosition(
                                mode: char_model.CharacterPositionMode.custom,
                                column: norm.dx.clamp(0.0, 1.0),
                                row: norm.dy.clamp(0.0, 1.0),
                              ),
                            ),
                          ),
                    );
                  });
                },
                onUndo: wsNotifier.undo,
                onRedo: wsNotifier.redo,
                onPrevPage: pageIndex > 0
                    ? () => wsNotifier.selectPage(pages[pageIndex - 1].id)
                    : null,
                onNextPage: pageIndex < pages.length - 1
                    ? () => wsNotifier.selectPage(pages[pageIndex + 1].id)
                    : null,
                onOpenTemplatesTab: () => setState(() {
                  _rightOpen = true;
                  _rightTab = ComicRightDrawerTab.templates;
                  _saveSetting(
                    StorageKeys.comicWorkspaceRightPanelVisible,
                    true,
                  );
                }),
                onOpenStickersTab: () => setState(() {
                  _rightOpen = true;
                  _rightTab = ComicRightDrawerTab.stickers;
                  _saveSetting(
                    StorageKeys.comicWorkspaceRightPanelVisible,
                    true,
                  );
                }),
                onExport: (fmt) => _run(() => _exportComic(fmt)),
                onImportProjectPackage: () => _run(_importProjectPackage),
                onEnterPageEditMode: wsNotifier.enterPageEditMode,
                onExitToOverviewMode: wsNotifier.exitToOverviewMode,
                onExitToOverviewKeepingCamera: wsNotifier.exitToOverviewMode,
                onOverviewColumnsChanged: wsNotifier.setOverviewColumns,
                onMovePageOnOverviewCanvas: wsNotifier.movePageOnOverviewCanvas,
                onReorderPageFromOverview: wsNotifier.reorderPageFromOverview,
                onResetAllPageOverviewPositions:
                    wsNotifier.resetAllPageOverviewPositions,
                onAddPageFromOverview: () => wsNotifier.addPage(),
                onOpenChannelSettings: _toggleChannelSettingsPopover,
                onToggleGuideCard: (expanded) {
                  setState(() => _guideCollapsed = !expanded);
                  _saveSetting<bool>(
                    StorageKeys.comicWorkspaceGuideCollapsed,
                    !expanded,
                  );
                },
                onColorCommitted: _recordRecentColor,
                onDropTemplateOnOverview:
                    (tpl, {worldPosition, insertIndex}) =>
                        wsNotifier.addPageFromTemplate(
                          tpl,
                          worldPosition: worldPosition,
                          insertIndex: insertIndex,
                        ),
                onImportCustomFont: () => _run(_importCustomFonts),
                onOpenCustomFontsFolder: () =>
                    _run(fontNotifier.openCustomFontsFolder),
                onRefreshFonts: () => _run(_refreshCustomFonts),
                onDeleteCustomFont: (font) =>
                    _run(() => _deleteCustomFont(font)),
                onSaveCustomTextPreset: (preset) =>
                    _run(() => _saveCustomTextPreset(preset)),
                onDeleteCustomTextPreset: (presetId) =>
                    _run(() => _deleteCustomTextPreset(presetId)),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildRightDrawerColumn({
    required double width,
    required bool channelActive,
  }) {
    return Consumer(
      builder: (context, cRef, _) {
        final drawerSlice = cRef.watch(
          comicWorkspaceProvider.select(
            (s) => (
              project: s.project,
              page: s.displayPage,
              projects: s.projects,
              viewMode: s.viewMode,
              selectedPanelId: s.selectedPanelId,
              selectedElementId: s.selectedElementId,
              activeLayerId: s.activeLayerId,
              customTemplates: s.customTemplates,
              templateOverrides: s.templateOverrides,
              resolvedCategories: s.resolvedCategories,
              mirrorTemplateForRtl: s.mirrorTemplateForRtl,
            ),
          ),
        );
        final project = drawerSlice.project;
        final page = drawerSlice.page;
        if (project == null || page == null) {
          return SizedBox(width: width);
        }

        final ws = cRef.read(comicWorkspaceProvider);
        final wsNotifier = cRef.read(comicWorkspaceProvider.notifier);
        final generatingPanelId = cRef.watch(
          comicGenerationOrchestratorProvider.select(
            (s) => s.activeTask?.panelId,
          ),
        );
        final stickerState = cRef.watch(comicStickerProvider);
        final stickerNotifier = cRef.read(comicStickerProvider.notifier);
        final stickersList = _mapStickers(stickerState);
        final externalSources = _mapExternalSources(stickerState);

        return ValueListenableBuilder<int>(
          valueListenable: _imageCache.revisionListenable,
          builder: (_, _, _) => ComicRightDrawer(
            width: width,
            state: ComicRightDrawerState(
              activeTab: _rightTab,
              project: project,
              activePage: page,
              projectSummaries: drawerSlice.projects,
              activePanelId: drawerSlice.selectedPanelId,
              activeElementId: drawerSlice.selectedElementId,
              activeLayerId: drawerSlice.activeLayerId,
              generatingPanelId: generatingPanelId,
              templates: builtinComicTemplates,
              customTemplates: drawerSlice.customTemplates,
              templateOverrides: drawerSlice.templateOverrides,
              resolvedCategories: drawerSlice.resolvedCategories,
              mirrorTemplateForRtl: drawerSlice.mirrorTemplateForRtl,
              recentColors: _recentColors,
              stickers: stickersList,
              externalStickerSources: externalSources,
              customStickersDirectory: stickerState.customFolderPath,
              stickersLoading: stickerState.isLoading,
              decodedImages: _imageCache.snapshot,
              captionInset: true,
              panelBackdrop: channelActive,
            ),
            callbacks: _buildRightDrawerCallbacks(
              ws: ws,
              wsNotifier: wsNotifier,
              stickerNotifier: stickerNotifier,
              page: page,
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final hasWorkspace = ref.watch(
      comicWorkspaceProvider.select(
        (s) => s.project != null && s.displayPage != null,
      ),
    );
    final activeProjectId = ref.watch(
      comicWorkspaceProvider.select((s) => s.project?.id),
    );
    final emptyCanvas = ref.watch(
      comicWorkspaceProvider.select((s) => s.project?.pages.isEmpty ?? true),
    );
    final genRunning = ref.watch(
      comicGenerationOrchestratorProvider.select((s) => s.isRunning),
    );
    final channelSettings = ref.watch(canvasChannelNotifierProvider);
    final channelActive = channelSettings.mode != ChannelMode.off;
    final activeChannelLabel = channelActive
        ? ChannelFormat.name(context, ChannelEnv.of(channelSettings).activeTheme)
        : null;

    // 同步持久记录最近打开工程
    if (activeProjectId != null && activeProjectId != _lastPersistedProjectId) {
      _lastPersistedProjectId = activeProjectId;
      _saveSetting(StorageKeys.comicWorkspaceLastProjectId, activeProjectId);
    }

    // 监听工作台提示消息与字库加载异常
    ref.listen<String?>(
      comicWorkspaceProvider.select((s) => s.noticeMessage),
      (_, next) {
        if (next != null && next.isNotEmpty && mounted) {
          AppToast.info(context, next);
          ref.read(comicWorkspaceProvider.notifier).clearNotice();
        }
      },
    );
    ref.listen<String?>(
      comicFontProvider.select((s) => s.errorMessage),
      (_, next) {
        if (next != null && next.isNotEmpty && mounted) {
          AppToast.error(context, next);
        }
      },
    );

    if (!hasWorkspace) {
      return ColoredBox(
        color: c.bg,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 10,
            children: [
              const UiSpinner(size: 20),
              Text(
                '正在加载漫画工作台…',
                style: UiText.sans(13, color: c.muted),
              ),
            ],
          ),
        ),
      );
    }

    return UiPopover(
      anchor: _channelPopoverAnchor,
      onDismiss: _closeChannelPopover,
      builder: (_) => ComicChannelSettingsPopover(generating: genRunning),
      child: ChannelHostBackdropScope(
        active: channelActive,
        child: ColoredBox(
          color: c.bg,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth;
              final geom = _computeGeometry(w);

              return Stack(
                children: [
                  if (channelActive)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: ComicPanelBackdropWiring(
                          canvasViewport: Rect.fromLTWH(
                            geom.left + geom.dock,
                            0,
                            math.max(0.0, w - geom.left - geom.dock - geom.right),
                            constraints.maxHeight,
                          ),
                          cameraListenable: _cameraNotifier,
                          emptyCanvas: emptyCanvas,
                          generating: genRunning,
                        ),
                      ),
                    ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // ========== 1. 左侧：原版 WOF 生图分镜编辑列 ==========
                      if (geom.leftOpen)
                        _buildLeftPanelColumn(
                          width: geom.left,
                          channelActive: channelActive,
                        )
                      else
                        _ComicSideStrip(
                          key: const Key('comic-left-strip'),
                          glyph: GenGlyphs.editNote,
                          label: '分镜参数',
                          expandGlyph: UiGlyphs.chevronRight,
                          side: _ComicStripSide.left,
                          panelBackdrop: channelActive,
                          onExpand: () => setState(() => _leftOpen = true),
                        ),

                      // ========== 可选：块库侧栏 ==========
                      if (geom.dock > 0)
                        _buildBlocksDockColumn(
                          width: geom.dock,
                          channelActive: channelActive,
                        ),

                      // ========== 2. 中间：无限漫画画布（总览 + 分页精编同底座） ==========
                      _buildCenterCanvasColumn(
                        outsideRightWidth: geom.right,
                        channelActive: channelActive,
                        activeChannelLabel: activeChannelLabel,
                      ),

                      // ========== 3. 右侧：四标签多功能抽屉 ==========
                      if (geom.rightOpen)
                        _buildRightDrawerColumn(
                          width: geom.right,
                          channelActive: channelActive,
                        )
                      else
                        Consumer(
                          builder: (_, cRef, _) {
                            final panelCount = cRef.watch(
                              comicWorkspaceProvider.select(
                                (s) => s.displayPage?.panels.length ?? 0,
                              ),
                            );
                            return _ComicSideStrip(
                              key: const Key('comic-right-strip'),
                              glyph: ComicGlyphs.templateGrid,
                              label: '面板',
                              count: panelCount,
                              expandGlyph: UiGlyphs.chevronLeft,
                              side: _ComicStripSide.right,
                              panelBackdrop: channelActive,
                              onExpand: () {
                                setState(() => _rightOpen = true);
                                _saveSetting(
                                  StorageKeys.comicWorkspaceRightPanelVisible,
                                  true,
                                );
                              },
                            );
                          },
                        ),
                    ],
                  ),

                  // 左栏拖拽条（支持 v2.8.0 同款左拖过阈值收起左栏）
                  if (geom.leftOpen)
                    Positioned(
                      left: geom.left - 4,
                      top: 0,
                      bottom: 0,
                      width: 8,
                      child: _ComicResizeHandle(
                        key: const Key('comic-left-resize'),
                        onStart: () => _leftPreview.start(geom.left, geom.left),
                        onDrag: (dx) => _leftPreview.move(
                          dx,
                          resolve: (v) => v.clamp(_minLeft, _maxLeft),
                          position: (v) => v,
                          collapseThreshold:
                              GenerationPage.leftCollapseThreshold,
                          collapseHysteresis:
                              GenerationPage.leftCollapseHysteresis,
                        ),
                        onCancel: _leftPreview.cancel,
                        onEnd: () {
                          final collapsing = _leftPreview.willCollapse;
                          final v = _leftPreview.finish();
                          if (collapsing) {
                            setState(() => _leftOpen = false);
                          } else if (v != null) {
                            setState(() => _leftWidth = v);
                            _saveSetting(
                              StorageKeys.comicWorkspaceLeftPanelWidth,
                              v,
                            );
                          }
                        },
                      ),
                    ),

                  // 右栏拖拽条
                  if (geom.rightOpen)
                    Positioned(
                      right: geom.right - 4,
                      top: 0,
                      bottom: 0,
                      width: 8,
                      child: _ComicResizeHandle(
                        key: const Key('comic-right-resize'),
                        onStart: () =>
                            _rightPreview.start(geom.right, w - geom.right),
                        onDrag: (dx) => _rightPreview.move(
                          -dx,
                          resolve: (v) => v.clamp(_minRight, _maxRight),
                          position: (v) => w - v,
                        ),
                        onCancel: _rightPreview.cancel,
                        onEnd: () {
                          final v = _rightPreview.finish();
                          if (v != null) {
                            setState(() => _rightWidth = v);
                            _saveSetting(
                              StorageKeys.comicWorkspaceRightPanelWidth,
                              v,
                            );
                          }
                        },
                      ),
                    ),

                  DragPreviewDivider(
                    key: const Key('comic-left-resize-preview'),
                    controller: _leftPreview,
                    color: c.accent,
                    collapseLabel: '松手收起左栏',
                  ),
                  DragPreviewDivider(
                    key: const Key('comic-right-resize-preview'),
                    controller: _rightPreview,
                    color: c.accent,
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// 分镜出图后的紧凑工具行：另存主画廊 + 自动同步主画廊开关 + 画布角色落点显示开关。
class _PanelQuickActionStrip extends StatelessWidget {
  const _PanelQuickActionStrip({
    required this.saveCopyToMainGallery,
    required this.onToggleAutoCopy,
    required this.onSaveToMainGallery,
    required this.showCharacterMarkers,
    required this.hasCustomCharPositions,
    required this.onToggleCharacterMarkers,
  });

  final bool saveCopyToMainGallery;
  final ValueChanged<bool> onToggleAutoCopy;
  final VoidCallback onSaveToMainGallery;
  final bool showCharacterMarkers;
  final bool hasCustomCharPositions;
  final VoidCallback onToggleCharacterMarkers;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: GenPanelSurface.activeOf(context)
            ? Colors.transparent
            : c.bg.withValues(alpha: 0.45),
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Row(
        spacing: 8,
        children: [
          UiPressable(
            onTap: onSaveToMainGallery,
            builder: (_, hover) => Container(
              height: 20,
              padding: const EdgeInsets.symmetric(horizontal: 7),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: hover ? c.hover : c.control,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                '另存到 WOF 主画廊',
                style: UiText.sans(11, color: c.ink, height: 1.0),
              ),
            ),
          ),
          UiPressable(
            onTap: () => onToggleAutoCopy(!saveCopyToMainGallery),
            builder: (_, hover) => Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                UiGlyph(
                  saveCopyToMainGallery ? UiGlyphs.check : UiGlyphs.plus,
                  size: 11,
                  color: saveCopyToMainGallery ? c.ok : c.muted,
                ),
                Text(
                  '出图同步画廊',
                  style: UiText.sans(
                    11,
                    color: saveCopyToMainGallery ? c.ink : c.muted,
                    height: 1.0,
                  ),
                ),
              ],
            ),
          ),
          const Spacer(),
          if (hasCustomCharPositions)
            UiPressable(
              onTap: onToggleCharacterMarkers,
              builder: (_, hover) => Container(
                height: 20,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: showCharacterMarkers
                      ? c.accent.withValues(alpha: 0.14)
                      : (hover ? c.hover : Colors.transparent),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  '画布角色点',
                  style: UiText.sans(
                    11,
                    color: showCharacterMarkers ? c.accent : c.muted,
                    height: 1.0,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

enum _ComicStripSide { left, right }

/// 复刻 `GenerationPage._Strip` 的 40px 折叠竖条。
class _ComicSideStrip extends StatelessWidget {
  const _ComicSideStrip({
    super.key,
    required this.glyph,
    required this.label,
    required this.expandGlyph,
    required this.onExpand,
    required this.side,
    this.count,
    this.panelBackdrop = false,
  });

  final String glyph;
  final String label;
  final String expandGlyph;
  final VoidCallback onExpand;
  final _ComicStripSide side;
  final int? count;
  final bool panelBackdrop;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final top =
        side == _ComicStripSide.right && WindowChromeScope.activeOf(context)
        ? WindowChromeScope.heightOf(context)
        : 0.0;
    return GenPanelSurface(
      width: _ComicWorkspacePageState._stripWidth,
      enabled: panelBackdrop,
      border: side == _ComicStripSide.left
          ? Border(right: BorderSide(color: c.line))
          : Border(left: BorderSide(color: c.line)),
      padding: EdgeInsets.only(top: top + 6),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onExpand,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Column(
            spacing: 10,
            children: [
              GenIb(
                glyph: expandGlyph,
                glyphSize: 14,
                onTap: onExpand,
                tooltip: '展开',
              ),
              UiGlyph(glyph, size: 16, color: c.muted),
              RotatedBox(
                quarterTurns: 1,
                child: Text(
                  label,
                  style: UiText.sans(
                    12.5,
                    weight: FontWeight.w600,
                    color: c.muted,
                  ),
                ),
              ),
              if (count != null && count! > 0) GenCount('$count'),
            ],
          ),
        ),
      ),
    );
  }
}

/// 复刻 `GenerationPage._ResizeHandle` 的 8px 栏目边缘拖动条。
class _ComicResizeHandle extends StatefulWidget {
  const _ComicResizeHandle({
    super.key,
    required this.onDrag,
    required this.onEnd,
    required this.onStart,
    required this.onCancel,
  });

  final ValueChanged<double> onDrag;
  final VoidCallback onStart;
  final VoidCallback onEnd;
  final VoidCallback onCancel;

  @override
  State<_ComicResizeHandle> createState() => _ComicResizeHandleState();
}

class _ComicResizeHandleState extends State<_ComicResizeHandle> {
  var _hover = false;
  var _drag = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Listener(
      onPointerCancel: (_) => widget.onCancel(),
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragStart: (_) {
            setState(() => _drag = true);
            widget.onStart();
          },
          onHorizontalDragCancel: () {
            setState(() => _drag = false);
            widget.onCancel();
          },
          onHorizontalDragUpdate: (d) => widget.onDrag(d.delta.dx),
          onHorizontalDragEnd: (_) {
            setState(() => _drag = false);
            widget.onEnd();
          },
          child: Center(
            child: Container(
              width: 2,
              color: _hover || _drag
                  ? c.accent.withValues(alpha: 0.6)
                  : Colors.transparent,
            ),
          ),
        ),
      ),
    );
  }
}
