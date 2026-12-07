import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../../core/comic/comic_overview_layout.dart';
import '../../../core/comic/comic_resolution.dart';
import '../../../data/models/comic/comic_models.dart';
import '../../../data/services/comic/comic_font_repository.dart';

/// 右侧漫画工作台功能抽屉的四项分页。
enum ComicRightDrawerTab {
  layers('分镜', 'Panels'),
  templates('模板', 'Templates'),
  stickers('贴纸', 'Stickers'),
  pages('页面', 'Pages');

  const ComicRightDrawerTab(this.labelZh, this.labelEn);
  final String labelZh;
  final String labelEn;
}

/// 工程保存状态指示。
enum ComicSaveStatus { saved, dirty, saving, error }

/// 漫画导出格式。
enum ComicExportFormat {
  singlePagePng('导出当前页 PNG', 'Export page PNG'),
  allPagesZip('导出整本 ZIP', 'Export book ZIP'),
  projectPackage('导出工程包 (.zip)', 'Export project package');

  const ComicExportFormat(this.labelZh, this.labelEn);
  final String labelZh;
  final String labelEn;
}

/// 贴纸库分区（对齐内置三分区 + 用户自定义目录）。
enum ComicStickerSection {
  general('general', '日漫通用', 'General'),
  doujinBw('doujin_bw', '黑白本子', 'Doujin B&W'),
  adultFx('adult_fx', '演出特效', 'Special FX'),
  custom('custom', '自定义', 'Custom');

  const ComicStickerSection(this.id, this.labelZh, this.labelEn);
  final String id;
  final String labelZh;
  final String labelEn;

  static ComicStickerSection fromId(String? value) {
    return switch (value) {
      '01_manga_general' || 'general' => ComicStickerSection.general,
      '02_manga_monochrome' || 'doujin_bw' => ComicStickerSection.doujinBw,
      '03_mature_effects' || 'adult_fx' => ComicStickerSection.adultFx,
      'custom' => ComicStickerSection.custom,
      _ => ComicStickerSection.values.asNameMap()[value] ??
          ComicStickerSection.general,
    };
  }
}

/// 分镜与整页生成运行态。
enum ComicGenerateRunState {
  ready,
  generatingPanel,
  generatingPage,
  cooldown,
  blocked,
}

/// 画布上单个 V5/自定义角色坐标落点（相对当前选中分镜包围盒的 0..1 归一化坐标）。
@immutable
class ComicCharacterMarker {
  const ComicCharacterMarker({
    required this.id,
    required this.index,
    required this.label,
    required this.position,
    this.enabled = true,
    this.gender = 'female',
  });

  final String id;
  final int index;
  final String label;

  /// 相对分镜包围盒的归一化坐标 `(0..1, 0..1)`。
  final Offset position;
  final bool enabled;

  /// `'female' | 'male' | 'other'`
  final String gender;
}

/// 贴纸库轻量视图项（解耦贴纸仓库具体实现，方便接线层无缝映射）。
@immutable
class ComicStickerViewItem {
  const ComicStickerViewItem({
    required this.id,
    required this.nameZh,
    this.nameEn = '',
    required this.section,
    required this.category,
    this.categoryLabelZh = '',
    required this.assetPath,
    this.isBuiltin = true,
    this.isSvg = false,
    this.isCustom = false,
    this.tileable = false,
    this.tintable = false,
    this.defaultBlendMode = BlendMode.srcOver,
    this.defaultWidth = 220.0,
    this.defaultHeight = 220.0,
    this.tags = const [],
    this.isFavorite = false,
  });

  final String id;
  final String nameZh;
  final String nameEn;
  final ComicStickerSection section;
  final String category;
  final String categoryLabelZh;

  /// 内置资产为 Flutter asset 路径；自定义贴纸为本机磁盘绝对路径或相对路径。
  final String assetPath;
  final bool isBuiltin;
  final bool isSvg;
  final bool isCustom;
  final bool tileable;
  final bool tintable;
  final BlendMode defaultBlendMode;
  final double defaultWidth;
  final double defaultHeight;
  final List<String> tags;
  final bool isFavorite;

  String get effectiveCategoryLabel =>
      categoryLabelZh.isNotEmpty ? categoryLabelZh : category;
}

/// 外部免费开源漫画素材站推荐项。
@immutable
class ComicExternalStickerSource {
  const ComicExternalStickerSource({
    required this.id,
    required this.name,
    required this.url,
    required this.descriptionZh,
    this.license = 'Free / CC0',
    this.tags = const [],
  });

  final String id;
  final String name;
  final String url;
  final String descriptionZh;
  final String license;
  final List<String> tags;
}

/// 整页顺序批量生成进度视图。
@immutable
class ComicPageGenerationProgress {
  const ComicPageGenerationProgress({
    required this.currentIndex,
    required this.totalPanels,
    required this.currentPanelNumber,
    this.currentPanelId,
    this.completedPanelIds = const [],
    this.failedPanelIds = const [],
  });

  /// 当前正在生成的序号（0 起）。
  final int currentIndex;
  final int totalPanels;

  /// 当前分镜编号（1 起）。
  final int currentPanelNumber;
  final String? currentPanelId;
  final List<String> completedPanelIds;
  final List<String> failedPanelIds;

  double get fraction => totalPanels <= 0
      ? 0.0
      : ((completedPanelIds.length + failedPanelIds.length) / totalPanels)
            .clamp(0.0, 1.0);
}

/// 嵌入左侧 `GenEditorColumn` 的分镜上下文条视图数据。
@immutable
class ComicPanelContextBarData {
  const ComicPanelContextBarData({
    required this.panels,
    this.activePanelId,
    this.activePanelNumber = 0,
    this.recommendation,
    this.currentWidth = 832,
    this.currentHeight = 1216,
    this.isOpus = true,
    this.generatingPanelId,
  });

  /// 当前页按阅读序排列后的分镜列表。
  final List<ComicPanel> panels;
  final String? activePanelId;

  /// 当前选中分镜 1-based 编号（未选中或无分镜为 0）。
  final int activePanelNumber;
  final ComicResolutionRecommendation? recommendation;
  final int currentWidth;
  final int currentHeight;
  final bool isOpus;
  final String? generatingPanelId;

  ComicPanel? get activePanel {
    if (activePanelId == null) return null;
    for (final p in panels) {
      if (p.id == activePanelId) return p;
    }
    return null;
  }

  bool get isResolutionMatched {
    final rec = recommendation?.primary;
    if (rec == null) return false;
    return rec.width == currentWidth && rec.height == currentHeight;
  }
}

/// 嵌入左侧 `GenEditorColumn(bottom: ...)` 的漫画生成底栏视图数据。
@immutable
class ComicGenerateBottomBarData {
  const ComicGenerateBottomBarData({
    this.state = ComicGenerateRunState.ready,
    this.activePanelNumber = 1,
    this.singlePanelCost,
    this.singlePanelInsufficient = false,
    this.blockedReason,
    this.cooldownSeconds = 0,
    this.singleProgress,
    this.pageQueueCount = 0,
    this.pageEstimatedTotalCost,
    this.pageProgress,
  });

  final ComicGenerateRunState state;
  final int activePanelNumber;
  final int? singlePanelCost;
  final bool singlePanelInsufficient;
  final String? blockedReason;
  final int cooldownSeconds;
  final double? singleProgress;

  /// 点击「依次生成全页」时将执行的待生成分镜格数量。
  final int pageQueueCount;
  final int? pageEstimatedTotalCost;
  final ComicPageGenerationProgress? pageProgress;

  bool get isBatchRunning => state == ComicGenerateRunState.generatingPage;
  bool get isSingleRunning => state == ComicGenerateRunState.generatingPanel;
}

/// 漫画画布视图状态契约。
@immutable
class ComicCanvasUiState {
  const ComicCanvasUiState({
    required this.page,
    this.pages = const [],
    this.viewMode = ComicViewMode.pageEdit,
    this.overviewColumns = comicOverviewDefaultColumns,
    this.channelBackdropActive = false,
    this.activeChannelLabel,
    this.showGuideCard = true,
    this.recentColors = const [],
    this.fonts = const [],
    this.textPresets = const [],
    this.mirrorTemplateForRtl = false,
    this.activePanelId,
    this.activeElementId,
    this.activeLayerId,
    this.activeSection = 0,
    this.activeTool = ComicTool.select,
    this.isAdjustingImage = false,
    this.snapEnabled = true,
    this.showGrid = false,
    this.showPanelBadges = true,
    this.gutter = 14.0,
    this.brushColorValue = 0xFF111111,
    this.brushWidth = 6.0,
    this.brushOpacity = 1.0,
    this.activeBubblePreset = ComicSpeechBubblePreset.speech,
    this.activeWritingMode = ComicWritingMode.verticalRl,
    this.activeSticker,
    this.canUndo = false,
    this.canRedo = false,
    this.saveStatus = ComicSaveStatus.saved,
    this.pageIndex = 0,
    this.pageCount = 1,
    this.generatingPanelId,
    this.characterMarkers = const [],
    this.showCharacterMarkers = false,
    this.decodedImages = const {},
    this.decodedImagesRevision,
    this.outsideRightWidth = 248.0,
  });

  final ComicPage page;

  /// 工程内全部页面列表（用于无限画布多页总览模式；为空时自动回退为 `[page]`）。
  final List<ComicPage> pages;

  /// 画布当前模式：无限画布多页总览（`overview`）或单页精编（`pageEdit`）。
  final ComicViewMode viewMode;

  /// 总览模式横向逐排每排页数（默认 10，范围 4..12）。
  final int overviewColumns;

  /// 是否已启用 WOF 全窗口视觉通道（为 true 时画布底完全透明透出 `ChannelBackdrop`；
  /// 为 false 时绘制与生图页同款的 `CanvasPixelBackgroundPainter` 世界像素底纹）。
  final bool channelBackdropActive;

  /// 当前激活的视觉通道名称提示（供底栏视觉通道按钮 tooltip 展示）。
  final String? activeChannelLabel;

  /// 右下角快捷键操作指南微卡是否展开（折叠后显示角落 `?` 小圆钮）。
  final bool showGuideCard;

  /// 最近使用的自定义颜色历史（ARGB32），供全局磨砂大色轮共享。
  final List<int> recentColors;

  /// 全量可选漫画字体列表（WOF 原生 + 仿 Claude + 日漫/本子 + 系统 + 自定义）。
  final List<ComicFontOption> fonts;

  /// 一键漫画文字样式预设（内置 16 套 + 用户自定义）。
  final List<ComicTextStylePreset> textPresets;

  /// 当前是否开启 RTL 模板镜像（用于模板拖拽落到总览画布时的预览提示）。
  final bool mirrorTemplateForRtl;

  final String? activePanelId;
  final String? activeElementId;
  final String? activeLayerId;
  final int activeSection;
  final ComicTool activeTool;
  final bool isAdjustingImage;
  final bool snapEnabled;
  final bool showGrid;
  final bool showPanelBadges;
  final double gutter;
  final int brushColorValue;
  final double brushWidth;
  final double brushOpacity;
  final ComicSpeechBubblePreset activeBubblePreset;
  final ComicWritingMode activeWritingMode;
  final ComicStickerViewItem? activeSticker;
  final bool canUndo;
  final bool canRedo;
  final ComicSaveStatus saveStatus;
  final int pageIndex;
  final int pageCount;
  final String? generatingPanelId;
  final List<ComicCharacterMarker> characterMarkers;
  final bool showCharacterMarkers;

  /// 已解码图像缓存（key 为 `panel.imagePath`、`element.stickerAssetPath` 或 `sticker.id`）。
  final Map<String, ui.Image> decodedImages;

  /// 已解码图像缓存修订号（由 `ComicDecodedImageCache.revision` 提供，供 `ComicPagePainter` O(1) 比对）。
  final int? decodedImagesRevision;

  /// 右侧抽屉当前占用宽度（用于无边框窗口标题栏三键安全避让）。
  final double outsideRightWidth;

  /// 供总览布局与统一世界坐标使用的有效页面列表。
  List<ComicPage> get effectivePages => pages.isNotEmpty ? pages : [page];
}

/// 漫画画布交互回调契约。
class ComicCanvasCallbacks {
  const ComicCanvasCallbacks({
    this.onEnterPageEditMode,
    this.onExitToOverviewMode,
    this.onExitToOverviewKeepingCamera,
    this.onOverviewColumnsChanged,
    this.onMovePageOnOverviewCanvas,
    this.onReorderPageFromOverview,
    this.onResetAllPageOverviewPositions,
    this.onAddPageFromOverview,
    this.onOpenChannelSettings,
    this.onToggleGuideCard,
    this.onColorCommitted,
    this.onDropTemplateOnOverview,
    this.onImportCustomFont,
    this.onOpenCustomFontsFolder,
    this.onRefreshFonts,
    this.onDeleteCustomFont,
    this.onSaveCustomTextPreset,
    this.onDeleteCustomTextPreset,
    this.onSelectPanel,
    this.onSelectElement,
    this.onSelectSection,
    this.onToolChanged,
    this.onToggleSnap,
    this.onToggleGrid,
    this.onTogglePanelBadges,
    this.onToggleAdjustImage,
    this.onGutterChanged,
    this.onBrushChanged,
    this.onBubblePresetChanged,
    this.onWritingModeChanged,
    this.onLayoutChanged,
    this.onReadingDirectionChanged,
    this.onPageSizeChanged,
    this.onPanelUpdated,
    this.onAddPanel,
    this.onSplitPanel,
    this.onDeletePanel,
    this.onUploadPanelImage,
    this.onPickPanelImageFromGallery,
    this.onClearPanelImage,
    this.onFitPanelImage,
    this.onAddElement,
    this.onElementUpdated,
    this.onDeleteElement,
    this.onDropStickerAt,
    this.onAddStroke,
    this.onCharacterPositionChanged,
    this.onUndo,
    this.onRedo,
    this.onPrevPage,
    this.onNextPage,
    this.onOpenTemplatesTab,
    this.onOpenStickersTab,
    this.onExport,
    this.onImportProjectPackage,
  });

  // 无限画布多页总览 & 视觉通道回调
  final ValueChanged<String>? onEnterPageEditMode;
  final VoidCallback? onExitToOverviewMode;

  /// 分页工作模式下 `Ctrl+滚轮` 缩至 `<= 35%` 阈值无缝退回总览时触发（保持当前相机不弹回）。
  /// 为 null 时自动回退到 [onExitToOverviewMode]（画布内部仍会锁定承接当前相机）。
  final VoidCallback? onExitToOverviewKeepingCamera;

  final ValueChanged<int>? onOverviewColumnsChanged;
  final void Function(String pageId, Offset worldPosition)?
  onMovePageOnOverviewCanvas;
  final void Function(String pageId, int targetIndex)?
  onReorderPageFromOverview;
  final VoidCallback? onResetAllPageOverviewPositions;
  final VoidCallback? onAddPageFromOverview;

  /// 点击画布底栏「视觉通道」快捷图标按钮时触发（传入按钮 `BuildContext` 供定位弹层）。
  final void Function(BuildContext anchorContext)? onOpenChannelSettings;

  /// 展开/收起右下角快捷键操作指南微卡。
  final ValueChanged<bool>? onToggleGuideCard;

  /// 用户在大色轮/预设确认某颜色时回调，供持久化最近使用色历史。
  final ValueChanged<int>? onColorCommitted;

  /// 总览模式下从右侧模板库直接左键拖放模板到画布新建一页时触发。
  final void Function(
    ComicTemplate template, {
    Offset? worldPosition,
    int? insertIndex,
  })?
  onDropTemplateOnOverview;

  // 字体与文字样式预设回调
  final VoidCallback? onImportCustomFont;
  final VoidCallback? onOpenCustomFontsFolder;
  final VoidCallback? onRefreshFonts;
  final ValueChanged<ComicFontOption>? onDeleteCustomFont;
  final ValueChanged<ComicTextStylePreset>? onSaveCustomTextPreset;
  final ValueChanged<String>? onDeleteCustomTextPreset;

  final ValueChanged<String?>? onSelectPanel;
  final ValueChanged<String?>? onSelectElement;
  final ValueChanged<int>? onSelectSection;

  final ValueChanged<ComicTool>? onToolChanged;
  final ValueChanged<bool>? onToggleSnap;
  final ValueChanged<bool>? onToggleGrid;
  final ValueChanged<bool>? onTogglePanelBadges;
  final ValueChanged<bool>? onToggleAdjustImage;
  final ValueChanged<double>? onGutterChanged;
  final void Function({int? colorValue, double? width, double? opacity})?
  onBrushChanged;
  final ValueChanged<ComicSpeechBubblePreset>? onBubblePresetChanged;
  final ValueChanged<ComicWritingMode>? onWritingModeChanged;

  final ValueChanged<ComicLayoutType>? onLayoutChanged;
  final ValueChanged<ComicReadingDirection>? onReadingDirectionChanged;
  final void Function(int width, int height)? onPageSizeChanged;

  /// 更新画框几何或属性；[commit] 为 false 表示拖拽中实时预览，为 true 表示入撤销栈落盘。
  final void Function(ComicPanel panel, {bool commit})? onPanelUpdated;
  final ValueChanged<ComicPanel>? onAddPanel;
  final void Function(String panelId, List<Offset> cutPath)? onSplitPanel;
  final ValueChanged<String>? onDeletePanel;

  final ValueChanged<String>? onUploadPanelImage;
  final ValueChanged<String>? onPickPanelImageFromGallery;
  final ValueChanged<String>? onClearPanelImage;
  final void Function(String panelId, ComicImageFit fit)? onFitPanelImage;

  final ValueChanged<ComicElement>? onAddElement;
  final void Function(ComicElement element, {bool commit})? onElementUpdated;
  final ValueChanged<String>? onDeleteElement;
  final void Function(ComicStickerViewItem sticker, Offset pagePoint)?
  onDropStickerAt;

  final ValueChanged<ComicStroke>? onAddStroke;

  /// 拖拽 V5 角色自由坐标圆点时回调（归一化到当前分镜包围盒 0..1）。
  final void Function(String characterId, Offset normalizedInPanel)?
  onCharacterPositionChanged;

  final VoidCallback? onUndo;
  final VoidCallback? onRedo;
  final VoidCallback? onPrevPage;
  final VoidCallback? onNextPage;
  final VoidCallback? onOpenTemplatesTab;
  final VoidCallback? onOpenStickersTab;
  final ValueChanged<ComicExportFormat>? onExport;
  final VoidCallback? onImportProjectPackage;
}

/// 右侧多功能抽屉视图状态契约。
@immutable
class ComicRightDrawerState {
  const ComicRightDrawerState({
    required this.activeTab,
    required this.project,
    required this.activePage,
    this.projectSummaries = const [],
    this.activePanelId,
    this.activeElementId,
    this.activeLayerId,
    this.generatingPanelId,
    this.templates = const [],
    this.customTemplates = const [],
    this.templateOverrides = ComicTemplateOverrides.empty,
    this.resolvedCategories = const [],
    this.mirrorTemplateForRtl = false,
    this.recentColors = const [],
    this.stickers = const [],
    this.externalStickerSources = const [],
    this.customStickersDirectory,
    this.stickersLoading = false,
    this.decodedImages = const {},
    this.captionInset = true,
    this.panelBackdrop = false,
  });

  final ComicRightDrawerTab activeTab;
  final ComicProject project;
  final ComicPage activePage;
  final List<ComicProjectSummary> projectSummaries;
  final String? activePanelId;
  final String? activeElementId;
  final String? activeLayerId;
  final String? generatingPanelId;

  /// 内置模板列表（为空时组件自动回退到 `builtinComicTemplates`）。
  final List<ComicTemplate> templates;
  final List<ComicTemplate> customTemplates;

  /// 默认 + 自定义模板统一管理覆盖配置（自定义分类、分类覆写、排序、收藏、隐藏、重命名）。
  final ComicTemplateOverrides templateOverrides;

  /// 解析后的完整模板分类列表（10 内置分类 + 用户自定义分类组）。
  final List<ComicResolvedTemplateCategory> resolvedCategories;

  final bool mirrorTemplateForRtl;

  /// 最近使用颜色历史（供右侧贴纸调色与大色轮共享）。
  final List<int> recentColors;

  final List<ComicStickerViewItem> stickers;
  final List<ComicExternalStickerSource> externalStickerSources;
  final String? customStickersDirectory;
  final bool stickersLoading;
  final Map<String, ui.Image> decodedImages;

  /// 是否自动避让顶部无边框窗口控制按钮（默认 true，与 `GenHistoryPanel` 一致）。
  final bool captionInset;
  final bool panelBackdrop;
}

/// 右侧多功能抽屉交互回调契约。
class ComicRightDrawerCallbacks {
  const ComicRightDrawerCallbacks({
    this.onTabChanged,
    this.onCollapse,
    this.onSelectPanel,
    this.onTogglePanelType,
    this.onReorderPanel,
    this.onDeletePanel,
    this.onAddPanel,
    this.onSelectLayer,
    this.onToggleLayerVisible,
    this.onToggleLayerLocked,
    this.onLayerOpacityChanged,
    this.onReorderLayer,
    this.onAddLayer,
    this.onDeleteLayer,
    this.onRenameLayer,
    this.onToggleMirrorRtl,
    this.onApplyTemplate,
    this.onAddPageFromTemplate,
    this.onReplacePageWithTemplate,
    this.onAddTemplateAsOverlayLayer,
    this.onSaveCurrentPageAsTemplate,
    this.onDeleteCustomTemplate,
    this.onOpenTemplateManager,
    this.onMoveTemplatesToCategory,
    this.onReorderTemplatesInCategory,
    this.onCreateCustomTemplateCategory,
    this.onRenameCustomTemplateCategory,
    this.onDeleteCustomTemplateCategory,
    this.onToggleTemplateFavorite,
    this.onToggleTemplateHidden,
    this.onRenameTemplate,
    this.onOverwriteCustomTemplateFromActivePage,
    this.onResetTemplateCatalogOverrides,
    this.onExportTemplatesBundle,
    this.onImportTemplatesBundle,
    this.onColorCommitted,
    this.onInsertSticker,
    this.onToggleStickerFavorite,
    this.onRefreshStickers,
    this.onOpenCustomStickersDir,
    this.onOpenExternalSourceUrl,
    this.onApplyStickerStyleToSelected,
    this.onSelectProject,
    this.onCreateProject,
    this.onRenameProject,
    this.onDeleteProject,
    this.onSelectPage,
    this.onAddPage,
    this.onDuplicatePage,
    this.onRenamePage,
    this.onReorderPage,
    this.onDeletePage,
    this.onExport,
    this.onImportProjectPackage,
  });

  final ValueChanged<ComicRightDrawerTab>? onTabChanged;
  final VoidCallback? onCollapse;

  // Tab 1: 分镜 & 图层
  final ValueChanged<String>? onSelectPanel;
  final ValueChanged<String>? onTogglePanelType;
  final void Function(String panelId, int delta)? onReorderPanel;
  final ValueChanged<String>? onDeletePanel;
  final ValueChanged<ComicPanelType>? onAddPanel;

  final ValueChanged<String>? onSelectLayer;
  final ValueChanged<String>? onToggleLayerVisible;
  final ValueChanged<String>? onToggleLayerLocked;
  final void Function(String layerId, double opacity)? onLayerOpacityChanged;
  final void Function(String layerId, int delta)? onReorderLayer;
  final ValueChanged<ComicLayerKind>? onAddLayer;
  final ValueChanged<String>? onDeleteLayer;
  final void Function(String layerId, String name)? onRenameLayer;

  // Tab 2: 模板库 & 模板管理中心
  final ValueChanged<bool>? onToggleMirrorRtl;
  final ValueChanged<ComicTemplate>? onApplyTemplate;
  final ValueChanged<ComicTemplate>? onAddPageFromTemplate;
  final void Function(String pageId, ComicTemplate template)?
  onReplacePageWithTemplate;
  final void Function(String pageId, ComicTemplate template)?
  onAddTemplateAsOverlayLayer;
  final ValueChanged<String>? onSaveCurrentPageAsTemplate;
  final ValueChanged<String>? onDeleteCustomTemplate;
  final VoidCallback? onOpenTemplateManager;
  final void Function(List<String> templateIds, String targetCategoryId)?
  onMoveTemplatesToCategory;
  final void Function(String categoryId, int oldIndex, int newIndex)?
  onReorderTemplatesInCategory;
  final ValueChanged<String>? onCreateCustomTemplateCategory;
  final void Function(String id, String name)? onRenameCustomTemplateCategory;
  final ValueChanged<String>? onDeleteCustomTemplateCategory;
  final ValueChanged<String>? onToggleTemplateFavorite;
  final ValueChanged<String>? onToggleTemplateHidden;
  final void Function(String templateId, String newName)? onRenameTemplate;
  final ValueChanged<String>? onOverwriteCustomTemplateFromActivePage;
  final VoidCallback? onResetTemplateCatalogOverrides;
  final ValueChanged<List<String>>? onExportTemplatesBundle;
  final VoidCallback? onImportTemplatesBundle;
  final ValueChanged<int>? onColorCommitted;

  // Tab 3: 贴纸库
  final ValueChanged<ComicStickerViewItem>? onInsertSticker;
  final ValueChanged<String>? onToggleStickerFavorite;
  final VoidCallback? onRefreshStickers;
  final VoidCallback? onOpenCustomStickersDir;
  final ValueChanged<String>? onOpenExternalSourceUrl;
  final void Function({
    int? tintColorValue,
    bool clearTint,
    BlendMode? blendMode,
    bool? tileable,
  })?
  onApplyStickerStyleToSelected;

  // Tab 4: 页面与工程
  final ValueChanged<String>? onSelectProject;
  final ValueChanged<String>? onCreateProject;
  final ValueChanged<String>? onRenameProject;
  final ValueChanged<String>? onDeleteProject;

  final ValueChanged<String>? onSelectPage;
  final ValueChanged<ComicLayoutType>? onAddPage;
  final ValueChanged<String>? onDuplicatePage;
  final void Function(String pageId, String title)? onRenamePage;
  final void Function(String pageId, int delta)? onReorderPage;
  final ValueChanged<String>? onDeletePage;

  final ValueChanged<ComicExportFormat>? onExport;
  final VoidCallback? onImportProjectPackage;
}
