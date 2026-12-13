import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/comic/comic_geometry.dart';
import '../../../core/comic/comic_overview_layout.dart';
import '../../../core/comic/comic_templates.dart';
import '../../../core/constants/storage_keys.dart';
import '../../../core/storage/local_storage_service.dart';
import '../../../core/utils/app_logger.dart';
import '../../../data/models/comic/comic_models.dart';
import '../../../data/services/comic/comic_export_service.dart';
import '../../../data/services/comic/comic_project_repository.dart';
import '../../../data/services/comic/comic_template_repository.dart';
import '../pill_workspace_provider.dart';

final comicProjectRepositoryProvider = Provider<ComicProjectRepository>(
  (ref) => ComicProjectRepository(),
);

final comicTemplateRepositoryProvider = Provider<ComicTemplateRepository>(
  (ref) => ComicTemplateRepository(),
);

final comicExportServiceProvider = Provider<ComicExportService>(
  (ref) => ComicExportService(
    projectRepository: ref.watch(comicProjectRepositoryProvider),
  ),
);

/// 漫画工作台聚合 UI 与编辑态。
class ComicWorkspaceState {
  const ComicWorkspaceState({
    this.isInitialized = false,
    this.isLoading = false,
    this.projects = const [],
    this.project,
    this.customTemplates = const [],
    this.templateOverrides = ComicTemplateOverrides.empty,
    this.viewMode = ComicViewMode.overview,
    this.overviewColumns = comicOverviewDefaultColumns,
    this.activeSection = 0,
    this.activeLayerId = 'panels',
    this.selectedPanelId,
    this.selectedElementId,
    this.selectedStrokeId,
    this.activeTool = ComicTool.select,
    this.cutGutter = comicDefaultGutter,
    this.brushWidth = 5.0,
    this.brushColorValue = 0xFF111111,
    this.mirrorTemplateForRtl = false,
    this.ephemeralPage,
    this.canUndo = false,
    this.canRedo = false,
    this.isDirty = false,
    this.isSaving = false,
    this.lastSavedAt,
    this.noticeMessage,
    this.assetRevision = 0,
  });

  final bool isInitialized;
  final bool isLoading;
  final List<ComicProjectSummary> projects;
  final ComicProject? project;
  final List<ComicTemplate> customTemplates;
  final ComicTemplateOverrides templateOverrides;

  /// 画布视图模式：无限画布多页总览 vs 单页精编工作模式。
  final ComicViewMode viewMode;

  /// 多页总览横向逐排的每排页数（默认 10，支持 4..12）。
  final int overviewColumns;

  /// 双页版式当前操作的半页索引（0 或 1）。
  final int activeSection;
  final String activeLayerId;
  final String? selectedPanelId;
  final String? selectedElementId;
  final String? selectedStrokeId;

  final ComicTool activeTool;
  final double cutGutter;
  final double brushWidth;
  final int brushColorValue;
  final bool mirrorTemplateForRtl;

  /// 拖拽或手绘进行中的临时页面快照（松手后统一落入正式状态与单步 Undo）。
  final ComicPage? ephemeralPage;

  final bool canUndo;
  final bool canRedo;
  final bool isDirty;
  final bool isSaving;
  final DateTime? lastSavedAt;
  final String? noticeMessage;

  /// 每次新图片写入或替换时递增，用于通知画布图片缓存刷新。
  final int assetRevision;

  bool get isOverviewMode => viewMode == ComicViewMode.overview;
  bool get isPageEditMode => viewMode == ComicViewMode.pageEdit;

  ComicPage? get activePage => project?.activePage;

  /// 画布优先显示拖拽临时态，无拖拽时显示正式当前页。
  ComicPage? get displayPage => ephemeralPage ?? activePage;

  ComicPanel? get selectedPanel {
    final page = displayPage;
    if (page == null || selectedPanelId == null) return null;
    for (final p in page.panels) {
      if (p.id == selectedPanelId) return p;
    }
    return null;
  }

  int get selectedPanelNumber {
    final page = displayPage;
    if (page == null || selectedPanelId == null) return 0;
    final idx = page.panels.indexWhere((p) => p.id == selectedPanelId);
    return idx >= 0 ? idx + 1 : 0;
  }

  ComicElement? get selectedElement {
    final page = displayPage;
    if (page == null || selectedElementId == null) return null;
    for (final e in page.elements) {
      if (e.id == selectedElementId) return e;
    }
    return null;
  }

  ComicStroke? get selectedStroke {
    final page = displayPage;
    if (page == null || selectedStrokeId == null) return null;
    for (final s in page.strokes) {
      if (s.id == selectedStrokeId) return s;
    }
    return null;
  }

  static final Expando<List<ComicTemplate>> _allTemplatesCache =
      Expando<List<ComicTemplate>>('comicAllTemplates');
  static final Expando<List<ComicResolvedTemplateCategory>>
  _resolvedCategoriesCache = Expando<List<ComicResolvedTemplateCategory>>(
    'comicResolvedCategories',
  );

  /// 全量模板列表（以 `customTemplates` 实例为键记忆化，无关状态 `copyWith` 后仍保持 `identical` 引用）。
  List<ComicTemplate> get allTemplates => _allTemplatesCache[customTemplates] ??=
      List<ComicTemplate>.unmodifiable([
        ...customTemplates,
        ...builtinComicTemplates,
      ]);

  /// 聚合内置 10+1 分类与用户新建自定义分类（以 `templateOverrides` 实例为键记忆化，确保 `.select` 零假阳性通知）。
  List<ComicResolvedTemplateCategory> get resolvedCategories =>
      _resolvedCategoriesCache[templateOverrides] ??=
          _buildResolvedCategories();

  List<ComicResolvedTemplateCategory> _buildResolvedCategories() {
    final result = <ComicResolvedTemplateCategory>[];
    var order = 0;
    for (final cat in ComicTemplateCategory.values) {
      result.add(
        ComicResolvedTemplateCategory(
          id: cat.id,
          labelZh: cat.labelZh,
          labelEn: cat.labelEn,
          isCustomCategory: false,
          builtinCategory: cat,
          order: order++,
        ),
      );
    }
    final sortedCustom = [...templateOverrides.customCategories]
      ..sort((a, b) => a.order.compareTo(b.order));
    for (final customCat in sortedCustom) {
      result.add(
        ComicResolvedTemplateCategory(
          id: customCat.id,
          labelZh: customCat.name,
          labelEn: customCat.name,
          isCustomCategory: true,
          order: order++,
        ),
      );
    }
    return List<ComicResolvedTemplateCategory>.unmodifiable(result);
  }

  /// 计算模板当前实际归属分类 ID（覆盖配置优先于模板默认分类）。
  String effectiveTemplateCategoryId(ComicTemplate template) {
    final overridden = templateOverrides.categoryOverrides[template.id];
    if (overridden != null && overridden.isNotEmpty) {
      final exists = resolvedCategories.any((c) => c.id == overridden);
      if (exists) return overridden;
    }
    return template.category.id;
  }

  /// 计算模板当前展示名称（支持对内置和自定义模板统一改名）。
  String effectiveTemplateName(ComicTemplate template) {
    return templateOverrides.nameOverrides[template.id] ?? template.nameZh;
  }

  bool isTemplateFavorite(String templateId) =>
      templateOverrides.favoriteIds.contains(templateId);

  bool isTemplateHidden(String templateId) =>
      templateOverrides.hiddenIds.contains(templateId);

  /// 按分类 ID（支持 `'all'`、`'favorites'`、内置分类 ID、用户自定义分类 ID）聚合模板列表，
  /// 自动应用改名覆盖、隐藏过滤与分类内自定义顺序。
  List<ComicTemplate> templatesForCategory(
    String categoryId, {
    bool includeHidden = false,
  }) {
    final filtered = <ComicTemplate>[];
    for (final raw in allTemplates) {
      if (!includeHidden && templateOverrides.hiddenIds.contains(raw.id)) {
        continue;
      }
      final matches = switch (categoryId) {
        'all' => true,
        'favorites' => templateOverrides.favoriteIds.contains(raw.id),
        _ => effectiveTemplateCategoryId(raw) == categoryId,
      };
      if (!matches) continue;
      final renamed = templateOverrides.nameOverrides[raw.id];
      filtered.add(
        renamed != null && renamed != raw.nameZh
            ? raw.copyWith(nameZh: renamed)
            : raw,
      );
    }

    final customOrder = templateOverrides.orderByCategory[categoryId];
    if (customOrder == null || customOrder.isEmpty) {
      return filtered;
    }

    final rank = <String, int>{
      for (var i = 0; i < customOrder.length; i++) customOrder[i]: i,
    };
    final indexed = [
      for (var i = 0; i < filtered.length; i++) (tpl: filtered[i], idx: i),
    ];
    indexed.sort((a, b) {
      final ra = rank[a.tpl.id];
      final rb = rank[b.tpl.id];
      if (ra != null && rb != null) return ra.compareTo(rb);
      if (ra != null) return -1;
      if (rb != null) return 1;
      return a.idx.compareTo(b.idx);
    });
    return [for (final item in indexed) item.tpl];
  }

  ComicWorkspaceState copyWith({
    bool? isInitialized,
    bool? isLoading,
    List<ComicProjectSummary>? projects,
    ComicProject? project,
    bool clearProject = false,
    List<ComicTemplate>? customTemplates,
    ComicTemplateOverrides? templateOverrides,
    ComicViewMode? viewMode,
    int? overviewColumns,
    int? activeSection,
    String? activeLayerId,
    String? selectedPanelId,
    bool clearSelectedPanel = false,
    String? selectedElementId,
    bool clearSelectedElement = false,
    String? selectedStrokeId,
    bool clearSelectedStroke = false,
    ComicTool? activeTool,
    double? cutGutter,
    double? brushWidth,
    int? brushColorValue,
    bool? mirrorTemplateForRtl,
    ComicPage? ephemeralPage,
    bool clearEphemeralPage = false,
    bool? canUndo,
    bool? canRedo,
    bool? isDirty,
    bool? isSaving,
    DateTime? lastSavedAt,
    String? noticeMessage,
    bool clearNotice = false,
    int? assetRevision,
  }) {
    return ComicWorkspaceState(
      isInitialized: isInitialized ?? this.isInitialized,
      isLoading: isLoading ?? this.isLoading,
      projects: projects ?? this.projects,
      project: clearProject ? null : (project ?? this.project),
      customTemplates: customTemplates ?? this.customTemplates,
      templateOverrides: templateOverrides ?? this.templateOverrides,
      viewMode: viewMode ?? this.viewMode,
      overviewColumns: overviewColumns ?? this.overviewColumns,
      activeSection: activeSection ?? this.activeSection,
      activeLayerId: activeLayerId ?? this.activeLayerId,
      selectedPanelId: clearSelectedPanel
          ? null
          : (selectedPanelId ?? this.selectedPanelId),
      selectedElementId: clearSelectedElement
          ? null
          : (selectedElementId ?? this.selectedElementId),
      selectedStrokeId: clearSelectedStroke
          ? null
          : (selectedStrokeId ?? this.selectedStrokeId),
      activeTool: activeTool ?? this.activeTool,
      cutGutter: cutGutter ?? this.cutGutter,
      brushWidth: brushWidth ?? this.brushWidth,
      brushColorValue: brushColorValue ?? this.brushColorValue,
      mirrorTemplateForRtl: mirrorTemplateForRtl ?? this.mirrorTemplateForRtl,
      ephemeralPage: clearEphemeralPage
          ? null
          : (ephemeralPage ?? this.ephemeralPage),
      canUndo: canUndo ?? this.canUndo,
      canRedo: canRedo ?? this.canRedo,
      isDirty: isDirty ?? this.isDirty,
      isSaving: isSaving ?? this.isSaving,
      lastSavedAt: lastSavedAt ?? this.lastSavedAt,
      noticeMessage: clearNotice ? null : (noticeMessage ?? this.noticeMessage),
      assetRevision: assetRevision ?? this.assetRevision,
    );
  }
}

class _ComicHistorySnapshot {
  const _ComicHistorySnapshot({
    required this.pages,
    required this.activePageId,
  });

  final List<ComicPage> pages;
  final String? activePageId;
}

/// 漫画工作台状态管理器（50 步 Undo/Redo、拖拽临时态、防抖自动保存、无限画布多页总览与全套编辑操作）。
class ComicWorkspaceNotifier extends Notifier<ComicWorkspaceState> {
  static const int maxHistoryDepth = 50;
  static const Duration autoSaveDelay = Duration(milliseconds: 800);
  static const Duration undoCoalesceWindow = Duration(milliseconds: 450);
  static const _uuid = Uuid();
  static final RegExp _defaultPageTitlePattern = RegExp(r'^第\s*(\d+)\s*页$');

  final List<_ComicHistorySnapshot> _undoStack = [];
  final List<_ComicHistorySnapshot> _redoStack = [];
  ComicPage? _dragStartPage;
  bool _dragMutated = false;
  String? _lastUndoCoalesceKey;
  DateTime? _lastUndoCoalesceAt;
  Timer? _autoSaveTimer;
  Future<void>? _savingFuture;
  Future<void>? _initFuture;

  /// 当前 Undo 栈深度（供性能与防刷爆单测断言）。
  int get undoHistoryLength => _undoStack.length;

  /// 当前 Redo 栈深度。
  int get redoHistoryLength => _redoStack.length;

  ComicProjectRepository get _projectRepo =>
      ref.read(comicProjectRepositoryProvider);
  ComicTemplateRepository get _templateRepo =>
      ref.read(comicTemplateRepositoryProvider);

  @override
  ComicWorkspaceState build() {
    ref.onDispose(() {
      _autoSaveTimer?.cancel();
    });
    return const ComicWorkspaceState();
  }

  /// 并发安全冷启动初始化：共享在途 `_initFuture`，并在首次初始化后自动恢复最近打开的工程。
  Future<void> ensureInitialized() async {
    if (state.isInitialized) return;
    final inFlight = _initFuture;
    if (inFlight != null) {
      await inFlight;
      return;
    }
    final future = () async {
      await initialize();
      try {
        final storage = ref.read(localStorageServiceProvider);
        final lastProjectId = storage.getSetting<String>(
          StorageKeys.comicWorkspaceLastProjectId,
        );
        if (lastProjectId != null &&
            lastProjectId.isNotEmpty &&
            state.project?.id != lastProjectId &&
            state.projects.any((p) => p.id == lastProjectId)) {
          await openProject(lastProjectId);
        }
      } catch (_) {
        // 离线单测未打开 Hive settingsBox 时静默回退到默认加载工程。
      }
    }();
    _initFuture = future;
    try {
      await future;
    } finally {
      if (identical(_initFuture, future)) {
        _initFuture = null;
      }
    }
  }

  /// 初始化漫画工作台：读取工程索引、用户自定义模板，并自动打开最近工程或新建默认工程。
  Future<void> initialize() async {
    if (state.isInitialized) return;
    if (state.isLoading) {
      await _initFuture;
      return;
    }
    state = state.copyWith(isLoading: true);
    try {
      final summaries = await _projectRepo.listProjects();
      final customTemplates = await _templateRepo.listCustomTemplates();
      final templateOverrides = await _templateRepo.loadOverrides();
      ComicProject? active;
      if (summaries.isNotEmpty) {
        active = await _projectRepo.loadProject(summaries.first.id);
      }
      active ??= await _projectRepo.createProject(
        title: '未命名漫画 1',
        initialTemplateId: 'hero-top',
      );
      final refreshedSummaries = await _projectRepo.listProjects();
      _clearHistory();
      final firstPage = active.activePage;
      final firstPanelId = firstPage?.panels.firstOrNull?.id;
      state = state.copyWith(
        isInitialized: true,
        isLoading: false,
        projects: refreshedSummaries,
        project: active,
        customTemplates: customTemplates,
        templateOverrides: templateOverrides,
        activeSection: 0,
        activeLayerId: firstPage?.layers.firstOrNull?.id ?? 'panels',
        selectedPanelId: firstPanelId,
        clearSelectedElement: true,
        clearSelectedStroke: true,
        clearEphemeralPage: true,
        canUndo: false,
        canRedo: false,
        isDirty: false,
        lastSavedAt: active.updatedAt,
      );
    } catch (e) {
      AppLogger.e('初始化漫画工作台失败: $e', 'ComicWorkspace');
      state = state.copyWith(
        isInitialized: true,
        isLoading: false,
        noticeMessage: '漫画工作台初始化失败：$e',
      );
    }
  }

  void clearNotice() {
    if (state.noticeMessage != null) {
      state = state.copyWith(clearNotice: true);
    }
  }

  void _clearHistory() {
    _undoStack.clear();
    _redoStack.clear();
    _dragStartPage = null;
    _dragMutated = false;
    _lastUndoCoalesceKey = null;
    _lastUndoCoalesceAt = null;
  }

  void _resetUndoCoalesce() {
    _lastUndoCoalesceKey = null;
    _lastUndoCoalesceAt = null;
  }

  void _scheduleAutoSave() {
    _autoSaveTimer?.cancel();
    _autoSaveTimer = Timer(autoSaveDelay, () {
      unawaited(saveNow());
    });
  }

  /// 立即将当前工程原子落盘（写入期间若有尾随编辑则循环刷盘至最新同 ID 快照落盘，
  /// 确保 `openProject` / `createProject` 等切工程前零尾随编辑丢失）。
  Future<void> saveNow() async {
    _autoSaveTimer?.cancel();
    if (state.project == null) return;
    if (_savingFuture != null) {
      await _savingFuture;
      if (!state.isDirty) return;
    }
    if (state.project == null) return;
    if (!state.isSaving) {
      state = state.copyWith(isSaving: true);
    }
    final future = () async {
      try {
        while (true) {
          final target = state.project;
          if (target == null) {
            state = state.copyWith(isSaving: false);
            break;
          }
          final summaries = await _projectRepo.saveProject(target);
          final current = state.project;
          final sameProject = current?.id == target.id;
          final hasTrailingEdits = sameProject && !identical(current, target);
          if (hasTrailingEdits) {
            state = state.copyWith(projects: summaries);
            continue;
          }
          state = state.copyWith(
            projects: summaries,
            isSaving: false,
            isDirty: sameProject ? false : state.isDirty,
            lastSavedAt: sameProject ? DateTime.now() : state.lastSavedAt,
          );
          break;
        }
      } catch (e) {
        AppLogger.e('保存漫画工程失败: $e', 'ComicWorkspace');
        state = state.copyWith(isSaving: false, noticeMessage: '保存失败：$e');
      } finally {
        _savingFuture = null;
      }
    }();
    _savingFuture = future;
    await future;
  }

  void _pushUndoSnapshot(
    List<ComicPage> pages,
    String? activePageId, {
    bool clearRedo = true,
  }) {
    _undoStack.add(
      _ComicHistorySnapshot(
        pages: List<ComicPage>.unmodifiable(pages),
        activePageId: activePageId,
      ),
    );
    if (_undoStack.length > maxHistoryDepth) {
      _undoStack.removeAt(0);
    }
    if (clearRedo) {
      _redoStack.clear();
    }
  }

  void _pushProjectUndo(ComicProject project) {
    _pushUndoSnapshot(project.pages, project.activePageId);
  }

  void _commitProjectPages(
    List<ComicPage> nextPages, {
    String? activePageId,
    bool recordUndo = true,
    bool markDirty = true,
  }) {
    final project = state.project;
    if (project == null || nextPages.isEmpty) return;

    if (recordUndo) {
      _resetUndoCoalesce();
      _pushProjectUndo(project);
    }

    final resolvedActiveId =
        activePageId != null && nextPages.any((p) => p.id == activePageId)
        ? activePageId
        : (project.activePageId != null &&
                  nextPages.any((p) => p.id == project.activePageId)
              ? project.activePageId
              : nextPages.first.id);

    final nextProject = project.copyWith(
      pages: nextPages,
      activePageId: resolvedActiveId,
      updatedAt: DateTime.now(),
    );
    final active = nextProject.activePage;
    final hasSelectedPanel =
        active != null &&
        state.selectedPanelId != null &&
        active.panels.any((p) => p.id == state.selectedPanelId);
    final hasSelectedElement =
        active != null &&
        state.selectedElementId != null &&
        active.elements.any((e) => e.id == state.selectedElementId);
    final hasSelectedStroke =
        active != null &&
        state.selectedStrokeId != null &&
        active.strokes.any((s) => s.id == state.selectedStrokeId);
    final hasActiveLayer =
        active != null && active.layers.any((l) => l.id == state.activeLayerId);

    state = state.copyWith(
      project: nextProject,
      activeLayerId: hasActiveLayer
          ? state.activeLayerId
          : (active?.layers.firstOrNull?.id ?? 'panels'),
      selectedPanelId: hasSelectedPanel
          ? state.selectedPanelId
          : active?.panels.firstOrNull?.id,
      clearSelectedPanel:
          !hasSelectedPanel && (active?.panels.isEmpty ?? true),
      clearSelectedElement: !hasSelectedElement,
      clearSelectedStroke: !hasSelectedStroke,
      clearEphemeralPage: true,
      canUndo: _undoStack.isNotEmpty,
      canRedo: _redoStack.isNotEmpty,
      isDirty: markDirty ? true : state.isDirty,
    );
    if (markDirty) _scheduleAutoSave();
  }

  void _commitActivePage(
    ComicPage nextPage, {
    bool recordUndo = true,
    bool markDirty = true,
    String? coalesceKey,
  }) {
    final project = state.project;
    final current = state.activePage;
    if (project == null || current == null) return;

    final now = DateTime.now();
    final normalized = nextPage
        .ensureLayers()
        .copyWith(updatedAt: now);
    if (recordUndo) {
      final shouldCoalesce =
          coalesceKey != null &&
          coalesceKey == _lastUndoCoalesceKey &&
          _lastUndoCoalesceAt != null &&
          now.difference(_lastUndoCoalesceAt!) <= undoCoalesceWindow &&
          _undoStack.isNotEmpty;
      if (!shouldCoalesce) {
        final baseline = _dragStartPage ?? current;
        final beforePages = [
          for (final p in project.pages) p.id == baseline.id ? baseline : p,
        ];
        _pushUndoSnapshot(beforePages, project.activePageId);
      }
      _lastUndoCoalesceKey = coalesceKey;
      _lastUndoCoalesceAt = coalesceKey != null ? now : null;
    }

    final updatedPages = [
      for (final p in project.pages) p.id == normalized.id ? normalized : p,
    ];
    final nextProject = project.copyWith(
      pages: updatedPages,
      updatedAt: now,
    );
    state = state.copyWith(
      project: nextProject,
      clearEphemeralPage: true,
      canUndo: _undoStack.isNotEmpty,
      canRedo: _redoStack.isNotEmpty,
      isDirty: markDirty ? true : state.isDirty,
    );
    if (markDirty) _scheduleAutoSave();
  }

  // ==========================================================================
  // 撤销与重做
  // ==========================================================================

  void undo() {
    final project = state.project;
    if (project == null || _undoStack.isEmpty) return;
    final previous = _undoStack.removeLast();
    _redoStack.add(
      _ComicHistorySnapshot(
        pages: List<ComicPage>.unmodifiable(project.pages),
        activePageId: project.activePageId,
      ),
    );
    if (_redoStack.length > maxHistoryDepth) {
      _redoStack.removeAt(0);
    }
    _dragStartPage = null;
    _dragMutated = false;
    _resetUndoCoalesce();
    _commitProjectPages(
      previous.pages,
      activePageId: previous.activePageId,
      recordUndo: false,
    );
  }

  void redo() {
    final project = state.project;
    if (project == null || _redoStack.isEmpty) return;
    final next = _redoStack.removeLast();
    _pushUndoSnapshot(project.pages, project.activePageId, clearRedo: false);
    _dragStartPage = null;
    _dragMutated = false;
    _resetUndoCoalesce();
    _commitProjectPages(
      next.pages,
      activePageId: next.activePageId,
      recordUndo: false,
    );
  }

  // ==========================================================================
  // 拖拽临时态管理（避免高频手势塞爆撤销栈）
  // ==========================================================================

  void beginPageDrag() {
    final page = state.activePage;
    if (page == null) return;
    _dragStartPage = page;
    _dragMutated = false;
    _resetUndoCoalesce();
    state = state.copyWith(ephemeralPage: page);
  }

  void updateEphemeralPage(ComicPage page) {
    if (identical(page, state.ephemeralPage)) return;
    _dragMutated = true;
    state = state.copyWith(ephemeralPage: page);
  }

  void commitPageDrag() {
    final project = state.project;
    final draft = state.ephemeralPage;
    final before = _dragStartPage;
    final mutated = _dragMutated;
    _dragStartPage = null;
    _dragMutated = false;
    if (draft == null) return;
    if (!mutated || (before != null && identical(draft, before)) || (before != null && draft == before)) {
      state = state.copyWith(clearEphemeralPage: true);
      return;
    }
    if (project != null && before != null) {
      final beforePages = [
        for (final p in project.pages) p.id == before.id ? before : p,
      ];
      _pushUndoSnapshot(beforePages, project.activePageId);
    }
    _commitActivePage(draft, recordUndo: false);
  }

  void cancelPageDrag() {
    _dragStartPage = null;
    _dragMutated = false;
    if (state.ephemeralPage != null) {
      state = state.copyWith(clearEphemeralPage: true);
    }
  }

  // ==========================================================================
  // 工程管理
  // ==========================================================================

  Future<void> createProject({
    String title = '未命名漫画',
    ComicLayoutType layout = ComicLayoutType.portrait,
    String templateId = 'hero-top',
    ComicReadingDirection readingDirection = ComicReadingDirection.rtl,
  }) async {
    await saveNow();
    final created = await _projectRepo.createProject(
      title: title,
      initialLayout: layout,
      initialTemplateId: templateId,
      readingDirection: readingDirection,
    );
    final summaries = await _projectRepo.listProjects();
    _clearHistory();
    final page = created.activePage;
    state = state.copyWith(
      projects: summaries,
      project: created,
      activeSection: 0,
      activeLayerId: page?.layers.firstOrNull?.id ?? 'panels',
      selectedPanelId: page?.panels.firstOrNull?.id,
      clearSelectedElement: true,
      clearSelectedStroke: true,
      clearEphemeralPage: true,
      canUndo: false,
      canRedo: false,
      isDirty: false,
      lastSavedAt: created.updatedAt,
    );
  }

  Future<void> openProject(String projectId) async {
    if (state.project?.id == projectId) return;
    await saveNow();
    final loaded = await _projectRepo.loadProject(projectId);
    if (loaded == null) {
      state = state.copyWith(noticeMessage: '无法打开该漫画工程');
      return;
    }
    _clearHistory();
    final page = loaded.activePage;
    state = state.copyWith(
      project: loaded,
      activeSection: 0,
      activeLayerId: page?.layers.firstOrNull?.id ?? 'panels',
      selectedPanelId: page?.panels.firstOrNull?.id,
      clearSelectedElement: true,
      clearSelectedStroke: true,
      clearEphemeralPage: true,
      canUndo: false,
      canRedo: false,
      isDirty: false,
      lastSavedAt: loaded.updatedAt,
    );
  }

  Future<void> renameProject(String newTitle) async {
    final project = state.project;
    final trimmed = newTitle.trim();
    if (project == null || trimmed.isEmpty) return;
    state = state.copyWith(
      project: project.copyWith(title: trimmed, updatedAt: DateTime.now()),
      isDirty: true,
    );
    await saveNow();
  }

  /// 更新工程级元数据（标题、阅读方向、默认单页宽高）并原子落盘。
  Future<void> updateProjectSettings({
    String? title,
    ComicReadingDirection? readingDirection,
    int? defaultSinglePageWidth,
    int? defaultSinglePageHeight,
  }) async {
    final project = state.project;
    if (project == null) return;
    final trimmedTitle = title?.trim();
    final nextTitle =
        (trimmedTitle != null && trimmedTitle.isNotEmpty)
            ? trimmedTitle
            : project.title;
    final nextDir = readingDirection ?? project.readingDirection;
    final nextW =
        defaultSinglePageWidth?.clamp(64, 16384) ??
        project.defaultSinglePageWidth;
    final nextH =
        defaultSinglePageHeight?.clamp(64, 16384) ??
        project.defaultSinglePageHeight;
    final nextPages = readingDirection != null
        ? [
            for (final p in project.pages)
              p.copyWith(readingDirection: nextDir),
          ]
        : project.pages;
    state = state.copyWith(
      project: project.copyWith(
        title: nextTitle,
        readingDirection: nextDir,
        defaultSinglePageWidth: nextW,
        defaultSinglePageHeight: nextH,
        pages: nextPages,
        updatedAt: DateTime.now(),
      ),
      isDirty: true,
    );
    await saveNow();
  }

  /// 更新指定页面的标题、底色、跨页拆分、阅读方向或总览坐标（纳入撤销栈）。
  void updatePageProperties(
    String pageId, {
    String? title,
    int? backgroundColorValue,
    bool? splitSpreadOnExport,
    ComicReadingDirection? readingDirection,
    Offset? canvasPosition,
    bool clearCanvasPosition = false,
  }) {
    final project = state.project;
    if (project == null) return;
    final idx = project.pages.indexWhere((p) => p.id == pageId);
    if (idx < 0) return;
    final current = project.pages[idx];
    final trimmedTitle = title?.trim();
    final nextPage = current.copyWith(
      title: (trimmedTitle != null && trimmedTitle.isNotEmpty)
          ? trimmedTitle
          : current.title,
      backgroundColorValue: backgroundColorValue ?? current.backgroundColorValue,
      splitSpreadOnExport: splitSpreadOnExport ?? current.splitSpreadOnExport,
      readingDirection: readingDirection ?? current.readingDirection,
      canvasPosition: canvasPosition,
      clearCanvasPosition: clearCanvasPosition,
      updatedAt: DateTime.now(),
    );
    if (nextPage == current) return;
    final nextPages = [
      for (var i = 0; i < project.pages.length; i++)
        i == idx ? nextPage : project.pages[i],
    ];
    _commitProjectPages(nextPages, recordUndo: true);
  }

  /// 递增资源缓存版本号（外部写入贴纸/图片资源后驱动画布解码刷新）。
  void bumpAssetRevision() {
    state = state.copyWith(assetRevision: state.assetRevision + 1);
  }

  Future<void> deleteProject(String projectId) async {
    if (state.project?.id == projectId) {
      _autoSaveTimer?.cancel();
      if (_savingFuture != null) {
        await _savingFuture;
      }
    }
    await _projectRepo.deleteProject(projectId);
    final summaries = await _projectRepo.listProjects();
    if (state.project?.id == projectId) {
      if (summaries.isNotEmpty) {
        final next = await _projectRepo.loadProject(summaries.first.id);
        if (next != null) {
          _clearHistory();
          final page = next.activePage;
          state = state.copyWith(
            projects: summaries,
            project: next,
            selectedPanelId: page?.panels.firstOrNull?.id,
            clearSelectedElement: true,
            clearSelectedStroke: true,
            clearEphemeralPage: true,
            canUndo: false,
            canRedo: false,
            isDirty: false,
          );
          return;
        }
      }
      await createProject(title: '未命名漫画 1');
      return;
    }
    state = state.copyWith(projects: summaries);
  }

  Future<void> importEditableProjectZip(Uint8List zipBytes) async {
    await saveNow();
    final exportService = ref.read(comicExportServiceProvider);
    final imported = await exportService.importEditableProjectZip(zipBytes);
    for (final tpl in imported.customTemplates) {
      await _templateRepo.saveCustomTemplate(tpl);
    }
    final summaries = await _projectRepo.listProjects();
    final templates = await _templateRepo.listCustomTemplates();
    _clearHistory();
    final page = imported.project.activePage;
    state = state.copyWith(
      projects: summaries,
      project: imported.project,
      customTemplates: templates,
      selectedPanelId: page?.panels.firstOrNull?.id,
      clearSelectedElement: true,
      clearSelectedStroke: true,
      clearEphemeralPage: true,
      canUndo: false,
      canRedo: false,
      isDirty: false,
      noticeMessage: '已导入漫画工程《${imported.project.title}》',
    );
  }

  void setReadingDirection(ComicReadingDirection direction) {
    final project = state.project;
    if (project == null) return;
    final pages = project.pages
        .map((p) => p.copyWith(readingDirection: direction))
        .toList();
    state = state.copyWith(
      project: project.copyWith(
        readingDirection: direction,
        pages: pages,
        updatedAt: DateTime.now(),
      ),
      isDirty: true,
    );
    _scheduleAutoSave();
  }

  // ==========================================================================
  // 无限画布多页总览与视图模式切换
  // ==========================================================================

  /// 单击分页模块进入分页精编模式：自动选中该页，并在该页尚无选中分镜时默认选中第 1 格。
  void enterPageEditMode(String pageId) {
    final project = state.project;
    if (project == null) return;
    final target = project.pages.where((p) => p.id == pageId).firstOrNull;
    if (target == null) return;

    _dragStartPage = null;
    _dragMutated = false;
    _resetUndoCoalesce();
    final switchingPage = project.activePageId != target.id;
    final hasValidSelectedPanel =
        !switchingPage &&
        state.selectedPanelId != null &&
        target.panels.any((p) => p.id == state.selectedPanelId);
    final nextPanelId = hasValidSelectedPanel
        ? state.selectedPanelId
        : target.panels.firstOrNull?.id;
    final hasValidLayer =
        !switchingPage && target.layers.any((l) => l.id == state.activeLayerId);

    state = state.copyWith(
      project: switchingPage
          ? project.copyWith(activePageId: target.id)
          : project,
      viewMode: ComicViewMode.pageEdit,
      activeSection: 0,
      activeLayerId: hasValidLayer
          ? state.activeLayerId
          : (target.layers.firstOrNull?.id ?? 'panels'),
      selectedPanelId: nextPanelId,
      clearSelectedPanel: nextPanelId == null,
      clearSelectedElement: true,
      clearSelectedStroke: true,
      clearEphemeralPage: true,
    );
  }

  /// 退出分页精编模式回到无限画布多页总览（同时清理未提交的临时拖拽状态）。
  void exitToOverviewMode() {
    _dragStartPage = null;
    _dragMutated = false;
    _resetUndoCoalesce();
    if (state.viewMode == ComicViewMode.overview &&
        state.ephemeralPage == null) {
      return;
    }
    state = state.copyWith(
      viewMode: ComicViewMode.overview,
      clearEphemeralPage: true,
    );
  }

  /// 调整多页总览横向逐排每排页数（自动约束在 `4..12`）。
  void setOverviewColumns(int columns) {
    final clamped = columns.clamp(
      comicOverviewMinColumns,
      comicOverviewMaxColumns,
    );
    if (state.overviewColumns == clamped) return;
    state = state.copyWith(overviewColumns: clamped);
  }

  /// 长按拖拽分页模块到无限画布自由世界坐标（持久化并纳入撤销栈）。
  void movePageOnOverviewCanvas(String pageId, Offset worldPosition) {
    final project = state.project;
    if (project == null) return;
    final idx = project.pages.indexWhere((p) => p.id == pageId);
    if (idx < 0) return;
    final target = project.pages[idx];
    if (target.canvasPosition == worldPosition) return;

    final now = DateTime.now();
    final updatedPages = [
      for (var i = 0; i < project.pages.length; i++)
        i == idx
            ? project.pages[i].copyWith(
                canvasPosition: worldPosition,
                updatedAt: now,
              )
            : project.pages[i],
    ];
    _commitProjectPages(updatedPages, recordUndo: true);
  }

  /// 在多页总览中拖拽排序分页模块至 [targetIndex]（0-based 最终索引），
  /// 并清除该页自定义坐标使其整齐归入横向逐排网格（纳入撤销栈）。
  void reorderPageFromOverview(String pageId, int targetIndex) {
    final project = state.project;
    if (project == null || project.pages.isEmpty) return;
    final idx = project.pages.indexWhere((p) => p.id == pageId);
    if (idx < 0) return;
    final clampedTarget = targetIndex.clamp(0, project.pages.length - 1);
    final current = project.pages[idx];
    if (idx == clampedTarget && current.canvasPosition == null) return;

    final now = DateTime.now();
    final list = [...project.pages];
    final moved = list
        .removeAt(idx)
        .copyWith(clearCanvasPosition: true, updatedAt: now);
    list.insert(clampedTarget, moved);
    final reindexed = [
      for (var i = 0; i < list.length; i++) list[i].copyWith(order: i),
    ];
    _commitProjectPages(reindexed, recordUndo: true);
  }

  /// 清除所有页面的自定义画布坐标，一键整齐归回横向逐排布局（纳入撤销栈）。
  void resetAllPageOverviewPositions() {
    final project = state.project;
    if (project == null) return;
    final hasCustom = project.pages.any((p) => p.canvasPosition != null);
    if (!hasCustom) return;

    final now = DateTime.now();
    final resetPages = [
      for (var i = 0; i < project.pages.length; i++)
        project.pages[i].canvasPosition != null
            ? project.pages[i].copyWith(
                order: i,
                clearCanvasPosition: true,
                updatedAt: now,
              )
            : project.pages[i].copyWith(order: i),
    ];
    _commitProjectPages(resetPages, recordUndo: true);
  }

  // ==========================================================================
  // 多页管理
  // ==========================================================================

  void selectPage(String pageId) {
    final project = state.project;
    if (project == null || project.activePageId == pageId) return;
    final target = project.pages.where((p) => p.id == pageId).firstOrNull;
    if (target == null) return;
    _dragStartPage = null;
    _dragMutated = false;
    _resetUndoCoalesce();
    state = state.copyWith(
      project: project.copyWith(activePageId: target.id),
      activeSection: 0,
      activeLayerId: target.layers.firstOrNull?.id ?? 'panels',
      selectedPanelId: target.panels.firstOrNull?.id,
      clearSelectedPanel: target.panels.isEmpty,
      clearSelectedElement: true,
      clearSelectedStroke: true,
      clearEphemeralPage: true,
    );
  }

  String _nextDefaultPageTitle(List<ComicPage> existingPages) {
    var maxNum = existingPages.length;
    for (final p in existingPages) {
      final m = _defaultPageTitlePattern.firstMatch(p.title.trim());
      if (m != null) {
        final parsed = int.tryParse(m.group(1) ?? '');
        if (parsed != null && parsed > maxNum) {
          maxNum = parsed;
        }
      }
    }
    return '第 ${maxNum + 1} 页';
  }

  void addPage({
    ComicLayoutType? layout,
    String templateId = 'blank',
    String? title,
    Offset? canvasPosition,
  }) {
    final project = state.project;
    if (project == null) return;
    final effectiveLayout =
        layout ?? project.activePage?.layout ?? ComicLayoutType.portrait;
    final page = createBlankComicPage(
      layout: effectiveLayout,
      templateId: templateId,
      readingDirection: project.readingDirection,
      singlePageDefaults: project.defaultSinglePageSize,
      title: (title != null && title.trim().isNotEmpty)
          ? title.trim()
          : _nextDefaultPageTitle(project.pages),
      order: project.pages.length,
    ).copyWith(canvasPosition: canvasPosition);

    final nextPages = [
      for (var i = 0; i < project.pages.length; i++)
        project.pages[i].copyWith(order: i),
      page.copyWith(order: project.pages.length),
    ];

    _dragStartPage = null;
    _pushProjectUndo(project);
    state = state.copyWith(
      project: project.copyWith(
        pages: nextPages,
        activePageId: page.id,
        updatedAt: DateTime.now(),
      ),
      activeSection: 0,
      activeLayerId: page.layers.firstOrNull?.id ?? 'panels',
      selectedPanelId: page.panels.firstOrNull?.id,
      clearSelectedPanel: page.panels.isEmpty,
      clearSelectedElement: true,
      clearSelectedStroke: true,
      clearEphemeralPage: true,
      canUndo: _undoStack.isNotEmpty,
      canRedo: _redoStack.isNotEmpty,
      isDirty: true,
    );
    _scheduleAutoSave();
  }

  void duplicatePage(String pageId) {
    final project = state.project;
    if (project == null) return;
    final source = project.pages.where((p) => p.id == pageId).firstOrNull;
    if (source == null) return;
    final now = DateTime.now();
    final copy = source.copyWith(
      id: _uuid.v4(),
      title: '${source.title.isEmpty ? '漫画页' : source.title} 副本',
      order: source.order + 1,
      clearCanvasPosition: true,
      panels: source.panels.map((p) => p.copyWith(id: _uuid.v4())).toList(),
      elements: source.elements.map((e) => e.copyWith(id: _uuid.v4())).toList(),
      strokes: source.strokes.map((s) => s.copyWith(id: _uuid.v4())).toList(),
      createdAt: now,
      updatedAt: now,
    );
    final idx = project.pages.indexOf(source);
    final nextPages = [...project.pages]..insert(idx + 1, copy);
    final reindexed = [
      for (var i = 0; i < nextPages.length; i++) nextPages[i].copyWith(order: i),
    ];
    _dragStartPage = null;
    _pushProjectUndo(project);
    state = state.copyWith(
      project: project.copyWith(
        pages: reindexed,
        activePageId: copy.id,
        updatedAt: now,
      ),
      activeSection: 0,
      selectedPanelId: copy.panels.firstOrNull?.id,
      clearSelectedPanel: copy.panels.isEmpty,
      clearSelectedElement: true,
      clearSelectedStroke: true,
      clearEphemeralPage: true,
      canUndo: _undoStack.isNotEmpty,
      canRedo: _redoStack.isNotEmpty,
      isDirty: true,
    );
    _scheduleAutoSave();
  }

  void renamePage(String pageId, String title) {
    final project = state.project;
    final trimmed = title.trim();
    if (project == null || trimmed.isEmpty) return;
    final pages = [
      for (final p in project.pages)
        p.id == pageId ? p.copyWith(title: trimmed, updatedAt: DateTime.now()) : p,
    ];
    state = state.copyWith(
      project: project.copyWith(pages: pages, updatedAt: DateTime.now()),
      isDirty: true,
    );
    _scheduleAutoSave();
  }

  void reorderPage(String pageId, int delta) {
    final project = state.project;
    if (project == null) return;
    final list = [...project.pages];
    final idx = list.indexWhere((p) => p.id == pageId);
    final target = idx + delta;
    if (idx < 0 || target < 0 || target >= list.length) return;
    final item = list.removeAt(idx);
    list.insert(target, item);
    final reindexed = [
      for (var i = 0; i < list.length; i++) list[i].copyWith(order: i),
    ];
    _commitProjectPages(reindexed, recordUndo: true);
  }

  void deletePage(String pageId) {
    final project = state.project;
    if (project == null || project.pages.length <= 1) return;
    final remaining = project.pages.where((p) => p.id != pageId).toList();
    final reindexed = [
      for (var i = 0; i < remaining.length; i++) remaining[i].copyWith(order: i),
    ];
    final nextActiveId = project.activePageId == pageId
        ? reindexed.first.id
        : project.activePageId;
    final nextActive = reindexed.firstWhere((p) => p.id == nextActiveId);
    _dragStartPage = null;
    _pushProjectUndo(project);
    state = state.copyWith(
      project: project.copyWith(
        pages: reindexed,
        activePageId: nextActiveId,
        updatedAt: DateTime.now(),
      ),
      activeSection: 0,
      selectedPanelId: nextActive.panels.firstOrNull?.id,
      clearSelectedPanel: nextActive.panels.isEmpty,
      clearSelectedElement: true,
      clearSelectedStroke: true,
      clearEphemeralPage: true,
      canUndo: _undoStack.isNotEmpty,
      canRedo: _redoStack.isNotEmpty,
      isDirty: true,
    );
    _scheduleAutoSave();
  }

  /// 调整当前页画布像素尺寸（未编辑的初始单空框等比缩放，其余保持原位；同时记住单页默认尺寸）。
  void resizeActivePage(int width, int height) {
    final project = state.project;
    final page = state.activePage;
    if (project == null || page == null || width < 64 || height < 64) return;
    var next = page.copyWith(width: width, height: height);
    if (!page.layout.isSpread &&
        page.panels.length == 1 &&
        page.elements.isEmpty &&
        page.strokes.isEmpty) {
      final p0 = page.panels.first;
      if (p0.initialPoints != null && !p0.hasImage && !p0.genConfig.hasConfiguredTask) {
        final scaled = p0.points
            .map(
              (pt) => Offset(
                pt.dx * width / page.width,
                pt.dy * height / page.height,
              ),
            )
            .toList();
        next = next.copyWith(
          panels: [
            p0.copyWith(
              points: scaled,
              initialPoints: List<Offset>.from(scaled),
            ),
          ],
        );
      }
    }
    final sec = sectionBounds(next, 0);
    final updatedProject = project.copyWith(
      defaultSinglePageWidth: math.min(sec.width, sec.height).round(),
      defaultSinglePageHeight: math.max(sec.width, sec.height).round(),
    );
    state = state.copyWith(project: updatedProject);
    _commitActivePage(next);
  }

  /// 切换当前页版式（竖版/横版/双列/双行）。
  void changeActivePageLayout(ComicLayoutType layout) {
    final project = state.project;
    final page = state.activePage;
    if (project == null || page == null || page.layout == layout) return;
    final dims = layout.resolveDimensions(project.defaultSinglePageSize);
    final next = page.copyWith(
      layout: layout,
      width: dims.width.round(),
      height: dims.height.round(),
      splitSpreadOnExport: layout.isSpread,
    );
    state = state.copyWith(activeSection: 0);
    _commitActivePage(next);
  }

  // ==========================================================================
  // 工具与选择状态
  // ==========================================================================

  void setActiveTool(ComicTool tool) {
    cancelPageDrag();
    state = state.copyWith(activeTool: tool);
  }

  void setActiveSection(int section) {
    state = state.copyWith(activeSection: section);
  }

  void setCutGutter(double gutter) {
    state = state.copyWith(cutGutter: gutter.clamp(0.0, 48.0));
  }

  void setBrushWidth(double width) {
    state = state.copyWith(brushWidth: width.clamp(1.0, 64.0));
  }

  void setBrushColor(int colorValue) {
    state = state.copyWith(brushColorValue: colorValue);
  }

  void setMirrorTemplateForRtl(bool value) {
    state = state.copyWith(mirrorTemplateForRtl: value);
  }

  void selectPanel(String? panelId) {
    final page = state.displayPage;
    final panel = panelId == null || page == null
        ? null
        : page.panels.where((p) => p.id == panelId).firstOrNull;
    state = state.copyWith(
      selectedPanelId: panel?.id,
      clearSelectedPanel: panel == null,
      clearSelectedElement: true,
      clearSelectedStroke: true,
      activeLayerId: panel?.layerId ?? state.activeLayerId,
      activeSection: panel != null && panel.section >= 0
          ? panel.section
          : state.activeSection,
    );
  }

  void selectElement(String? elementId) {
    final page = state.displayPage;
    final element = elementId == null || page == null
        ? null
        : page.elements.where((e) => e.id == elementId).firstOrNull;
    state = state.copyWith(
      selectedElementId: element?.id,
      clearSelectedElement: element == null,
      clearSelectedPanel: true,
      clearSelectedStroke: true,
      activeLayerId: element?.layerId ?? state.activeLayerId,
    );
  }

  void selectStroke(String? strokeId) {
    final page = state.displayPage;
    final stroke = strokeId == null || page == null
        ? null
        : page.strokes.where((s) => s.id == strokeId).firstOrNull;
    state = state.copyWith(
      selectedStrokeId: stroke?.id,
      clearSelectedStroke: stroke == null,
      clearSelectedPanel: true,
      clearSelectedElement: true,
      activeLayerId: stroke?.layerId ?? state.activeLayerId,
    );
  }

  void clearSelection() {
    state = state.copyWith(
      clearSelectedPanel: true,
      clearSelectedElement: true,
      clearSelectedStroke: true,
    );
  }

  // ==========================================================================
  // 模板套用（三种方式 + 溢出转叠格）与模板管理中心
  // ==========================================================================

  /// 聚合后的全部分类列表（10+1 内置 + 用户自定义分类）。
  List<ComicResolvedTemplateCategory> get resolvedCategories =>
      state.resolvedCategories;

  /// 按分类 ID 聚合模板（支持 `'all'`、`'favorites'`、内置分类、用户自定义分类）。
  List<ComicTemplate> templatesForCategory(
    String categoryId, {
    bool includeHidden = false,
  }) => state.templatesForCategory(categoryId, includeHidden: includeHidden);

  void applyTemplate(
    ComicTemplate template, {
    double? gutterOverride,
    bool? mirrorForRtl,
    int? sectionOverride,
  }) {
    final page = state.activePage;
    if (page == null) return;
    final next = applyTemplateToPage(
      page,
      template,
      section: sectionOverride ?? state.activeSection,
      gutterOverride: gutterOverride,
      mirrorForRtl: mirrorForRtl ?? state.mirrorTemplateForRtl,
    );
    _commitActivePage(next);
    state = state.copyWith(
      selectedPanelId: next.panels.firstOrNull?.id,
      clearSelectedElement: true,
      clearSelectedStroke: true,
    );
  }

  /// 套用方式 1：用指定模板新建一页并加入工程（支持总览画布拖拽落点或指定插入顺序，纳入撤销栈）。
  ComicPage? addPageFromTemplate(
    ComicTemplate template, {
    bool? mirrorForRtl,
    Offset? worldPosition,
    int? insertIndex,
    String? title,
  }) {
    final project = state.project;
    if (project == null) return null;

    final activeLayout = project.activePage?.layout ?? ComicLayoutType.portrait;
    final ComicLayoutType layout;
    if (template.isSpread) {
      layout = ComicLayoutType.spreadPortrait;
    } else if (template.aspectRatio > 1.08) {
      layout = ComicLayoutType.landscape;
    } else if (!activeLayout.isSpread) {
      layout = activeLayout;
    } else {
      layout = ComicLayoutType.portrait;
    }

    final now = DateTime.now();
    final dims = layout.resolveDimensions(project.defaultSinglePageSize);
    var page = ComicPage(
      id: _uuid.v4(),
      title: (title != null && title.trim().isNotEmpty)
          ? title.trim()
          : _nextDefaultPageTitle(project.pages),
      layout: layout,
      width: dims.width.round(),
      height: dims.height.round(),
      order: project.pages.length,
      readingDirection: project.readingDirection,
      splitSpreadOnExport: layout.isSpread,
      canvasPosition: worldPosition,
      layers: ComicLayer.defaultLayers(),
      createdAt: now,
      updatedAt: now,
    );

    final mirror = mirrorForRtl ?? state.mirrorTemplateForRtl;
    if (template.isSpread && layout.isSpread) {
      page = applyTemplateToPage(
        page,
        template,
        section: -1,
        mirrorForRtl: mirror,
      );
    } else {
      for (var s = 0; s < layout.sections; s++) {
        page = applyTemplateToPage(
          page,
          template,
          section: s,
          mirrorForRtl: mirror,
        );
      }
    }

    final nextPages = [...project.pages];
    if (insertIndex != null) {
      nextPages.insert(insertIndex.clamp(0, nextPages.length), page);
    } else {
      nextPages.add(page);
    }
    final reindexed = [
      for (var i = 0; i < nextPages.length; i++) nextPages[i].copyWith(order: i),
    ];

    _dragStartPage = null;
    _commitProjectPages(reindexed, activePageId: page.id, recordUndo: true);
    state = state.copyWith(
      activeSection: 0,
      activeLayerId: page.layers.firstOrNull?.id ?? 'panels',
      selectedPanelId: page.panels.firstOrNull?.id,
      clearSelectedPanel: page.panels.isEmpty,
      clearSelectedElement: true,
      clearSelectedStroke: true,
      noticeMessage: '已用模板「${state.effectiveTemplateName(template)}」新建页面',
    );
    return page;
  }

  /// 套用方式 2：用新模板替换目标页分镜结构，并按阅读顺序 1:1 迁移全部已生成图与 `ComicPanelGenConfig`；
  /// 若原页分镜数多于新模板格数，多余分镜自动转为 `ComicPanelType.overlay` 叠格整齐保留（绝不丢图/丢提示词），纳入 50 步撤销栈。
  ComicTemplateReplaceResult? replacePageWithTemplate(
    String pageId,
    ComicTemplate template, {
    bool? mirrorForRtl,
  }) {
    final project = state.project;
    if (project == null) return null;
    final pageIdx = project.pages.indexWhere((p) => p.id == pageId);
    if (pageIdx < 0) return null;

    final targetPage = project.pages[pageIdx].ensureLayers();
    final existingPanels = sortPanelsByReadingOrder(
      targetPage.panels,
      targetPage.readingDirection,
    );

    final mirror = mirrorForRtl ?? state.mirrorTemplateForRtl;
    final cleanBase = targetPage.copyWith(panels: const []);
    final effectiveSection = template.isSpread && cleanBase.layout.isSpread
        ? -1
        : 0;
    var applied = applyTemplateToPage(
      cleanBase,
      template,
      section: effectiveSection,
      mirrorForRtl: mirror,
    );
    if (!template.isSpread && cleanBase.layout.sections > 1) {
      for (var s = 1; s < cleanBase.layout.sections; s++) {
        applied = applyTemplateToPage(
          applied,
          template,
          section: s,
          mirrorForRtl: mirror,
        );
      }
    }

    final newOrdered = sortPanelsByReadingOrder(
      applied.panels,
      applied.readingDirection,
    );
    final migratedCount = math.min(existingPanels.length, newOrdered.length);
    final migratedPanels = <ComicPanel>[];
    for (var i = 0; i < newOrdered.length; i++) {
      final dst = newOrdered[i];
      if (i < migratedCount) {
        final src = existingPanels[i];
        migratedPanels.add(
          dst.copyWith(
            name: src.name,
            imagePath: src.imagePath,
            imageNaturalWidth: src.imageNaturalWidth,
            imageNaturalHeight: src.imageNaturalHeight,
            imageHistoryPaths: src.imageHistoryPaths,
            imageOffset: src.imageOffset,
            imageScale: src.imageScale,
            imageRotationDeg: src.imageRotationDeg,
            genConfig: src.genConfig,
          ),
        );
      } else {
        migratedPanels.add(dst);
      }
    }

    final layers = List<ComicLayer>.from(applied.layers);
    final overflowPanels = <ComicPanel>[];
    if (existingPanels.length > newOrdered.length) {
      ComicLayer? overlayLayer = layers
          .where((l) => l.kind == ComicLayerKind.overlay)
          .firstOrNull;
      if (overlayLayer == null) {
        overlayLayer = ComicLayer(
          id: 'overlays_${_uuid.v4().substring(0, 8)}',
          name: '溢出叠格层',
          kind: ComicLayerKind.overlay,
        );
        final insertPos = layers.indexWhere(
          (l) =>
              l.kind == ComicLayerKind.bubble ||
              l.kind == ComicLayerKind.text ||
              l.kind == ComicLayerKind.sticker ||
              l.kind == ComicLayerKind.drawing,
        );
        if (insertPos >= 0) {
          layers.insert(insertPos, overlayLayer);
        } else {
          layers.add(overlayLayer);
        }
      } else if (!overlayLayer.visible || overlayLayer.locked) {
        final ovIdx = layers.indexOf(overlayLayer);
        overlayLayer = overlayLayer.copyWith(visible: true, locked: false);
        layers[ovIdx] = overlayLayer;
      }

      var nextOrder = migratedPanels.length.toDouble();
      final pageW = applied.width.toDouble();
      final pageH = applied.height.toDouble();
      for (var j = 0; j < existingPanels.length - newOrdered.length; j++) {
        final src = existingPanels[newOrdered.length + j];
        final srcBounds = panelBounds(src.points);
        final srcAspect = srcBounds.height > 1
            ? (srcBounds.width / srcBounds.height).clamp(0.55, 1.85)
            : 1.0;
        final boxW = (pageW * 0.34).clamp(160.0, pageW * 0.48);
        final boxH = (boxW / srcAspect).clamp(pageH * 0.20, pageH * 0.38);

        final col = j % 4;
        final row = j ~/ 4;
        final left = (pageW * 0.12 + col * (pageW * 0.12))
            .clamp(
              comicPageMargin,
              math.max(comicPageMargin, pageW - comicPageMargin - boxW),
            )
            .toDouble();
        final top =
            (pageH * 0.08 + row * (pageH * 0.14) + col * (pageH * 0.055))
                .clamp(
                  comicPageMargin,
                  math.max(comicPageMargin, pageH - comicPageMargin - boxH),
                )
                .toDouble();

        overflowPanels.add(
          src.copyWith(
            id: _uuid.v4(),
            type: ComicPanelType.overlay,
            layerId: overlayLayer.id,
            section: -1,
            order: nextOrder++,
            points: rectPolygon(left, top, boxW, boxH),
            clearInitialPoints: true,
          ),
        );
      }
    }

    final finalPage = applied.copyWith(
      layers: layers,
      panels: [...migratedPanels, ...overflowPanels],
      updatedAt: DateTime.now(),
    );
    final updatedPages = [
      for (var i = 0; i < project.pages.length; i++)
        i == pageIdx ? finalPage : project.pages[i],
    ];

    _dragStartPage = null;
    _commitProjectPages(updatedPages, activePageId: pageId, recordUndo: true);

    final overflowCount = overflowPanels.length;
    final tplName = state.effectiveTemplateName(template);
    state = state.copyWith(
      selectedPanelId: finalPage.panels.firstOrNull?.id,
      clearSelectedPanel: finalPage.panels.isEmpty,
      clearSelectedElement: true,
      clearSelectedStroke: true,
      noticeMessage: overflowCount > 0
          ? '已替换为「$tplName」：迁移 $migratedCount 格，多余 $overflowCount 格已转为叠格保留'
          : '已替换为「$tplName」（已无损迁移 $migratedCount 格内容）',
    );

    return ComicTemplateReplaceResult(
      pageId: pageId,
      migratedCount: migratedCount,
      overflowOverlayCount: overflowCount,
      newPanelCount: newOrdered.length,
    );
  }

  /// 套用方式 3：不改动目标页原有分镜与图层，新建独立 `ComicLayerKind.overlay` 图层并将模板全部格
  /// 以 `ComicPanelType.overlay` 叠加在页面上方，自动选中新叠层，纳入 50 步撤销栈。
  ComicLayer? addTemplateAsOverlayLayer(
    String pageId,
    ComicTemplate template, {
    bool? mirrorForRtl,
  }) {
    final project = state.project;
    if (project == null || template.panels.isEmpty) return null;
    final pageIdx = project.pages.indexWhere((p) => p.id == pageId);
    if (pageIdx < 0) return null;

    final targetPage = project.pages[pageIdx].ensureLayers();
    final tplName = state.effectiveTemplateName(template);
    final newLayer = ComicLayer(
      id: 'overlay_${_uuid.v4().substring(0, 8)}',
      name: '叠层 · $tplName',
      kind: ComicLayerKind.overlay,
    );

    final layers = List<ComicLayer>.from(targetPage.layers);
    final insertPos = layers.indexWhere(
      (l) =>
          l.kind == ComicLayerKind.bubble ||
          l.kind == ComicLayerKind.text ||
          l.kind == ComicLayerKind.sticker ||
          l.kind == ComicLayerKind.drawing,
    );
    if (insertPos >= 0) {
      layers.insert(insertPos, newLayer);
    } else {
      layers.add(newLayer);
    }

    final effectiveSection = template.isSpread && targetPage.layout.isSpread
        ? -1
        : (targetPage.id == project.activePageId ? state.activeSection : 0);
    final bounds = sectionBounds(targetPage, effectiveSection);
    final content = effectiveSection == -1
        ? Rect.fromLTWH(
            comicPageMargin,
            comicPageMargin,
            math.max(1, targetPage.width - comicPageMargin * 2),
            math.max(1, targetPage.height - comicPageMargin * 2),
          )
        : comicContentBounds(targetPage, effectiveSection);
    final mirror = mirrorForRtl ?? state.mirrorTemplateForRtl;

    final overlayPanels = <ComicPanel>[];
    for (var i = 0; i < template.panels.length; i++) {
      final tplPanel = template.panels[i];
      var normalizedPts = tplPanel.points;
      if (mirror) {
        normalizedPts = normalizedPts
            .map((p) => Offset(1.0 - p.dx, p.dy))
            .toList()
            .reversed
            .toList();
      }
      final mapped = normalizedPts
          .map(
            (p) => Offset(
              (content.left + p.dx * content.width).clamp(
                bounds.left,
                bounds.right,
              ),
              (content.top + p.dy * content.height).clamp(
                bounds.top,
                bounds.bottom,
              ),
            ),
          )
          .toList();
      overlayPanels.add(
        ComicPanel(
          id: _uuid.v4(),
          type: ComicPanelType.overlay,
          layerId: newLayer.id,
          order: i.toDouble(),
          section: -1,
          points: mapped,
          borderWidth: tplPanel.borderWidth,
          borderColorValue: tplPanel.borderColorValue,
          sourceTemplateId: template.id,
        ),
      );
    }

    final sortedOverlays = sortPanelsByReadingOrder(
      overlayPanels,
      targetPage.readingDirection,
    );
    final reorderedOverlays = [
      for (var i = 0; i < sortedOverlays.length; i++)
        sortedOverlays[i].copyWith(order: i.toDouble()),
    ];

    final updatedPage = targetPage.copyWith(
      layers: layers,
      panels: [...targetPage.panels, ...reorderedOverlays],
      updatedAt: DateTime.now(),
    );
    final updatedPages = [
      for (var i = 0; i < project.pages.length; i++)
        i == pageIdx ? updatedPage : project.pages[i],
    ];

    _dragStartPage = null;
    _commitProjectPages(updatedPages, activePageId: pageId, recordUndo: true);
    state = state.copyWith(
      activeLayerId: newLayer.id,
      selectedPanelId: reorderedOverlays.firstOrNull?.id,
      clearSelectedElement: true,
      clearSelectedStroke: true,
      noticeMessage: '已作为独立叠层「${newLayer.name}」叠加 ${reorderedOverlays.length} 格',
    );
    return newLayer;
  }

  Future<void> _persistTemplateOverrides(
    ComicTemplateOverrides next, {
    String? notice,
  }) async {
    state = state.copyWith(
      templateOverrides: next,
      noticeMessage: notice ?? state.noticeMessage,
    );
    try {
      await _templateRepo.saveOverrides(next);
    } catch (e) {
      AppLogger.e('保存模板管理配置失败: $e', 'ComicWorkspace');
      state = state.copyWith(noticeMessage: '保存模板管理配置失败：$e');
    }
  }

  /// 批量移动默认或自定义模板到目标分类（支持 10+1 内置分类及用户自定义分类）。
  Future<void> moveTemplatesToCategory(
    List<String> templateIds,
    String targetCategoryId,
  ) async {
    if (templateIds.isEmpty || targetCategoryId.trim().isEmpty) return;
    final target = targetCategoryId.trim();
    final cur = state.templateOverrides;
    final nextCatOverrides = Map<String, String>.from(cur.categoryOverrides);
    final nextOrderByCat = <String, List<String>>{
      for (final entry in cur.orderByCategory.entries)
        entry.key: List<String>.from(entry.value),
    };
    final tplById = {for (final t in state.allTemplates) t.id: t};

    for (final id in templateIds) {
      final tpl = tplById[id];
      if (tpl == null) continue;
      if (tpl.category.id == target) {
        nextCatOverrides.remove(id);
      } else {
        nextCatOverrides[id] = target;
      }
      for (final list in nextOrderByCat.values) {
        list.remove(id);
      }
      final targetOrder = nextOrderByCat[target];
      if (targetOrder != null && !targetOrder.contains(id)) {
        targetOrder.add(id);
      }
    }

    await _persistTemplateOverrides(
      cur.copyWith(
        categoryOverrides: nextCatOverrides,
        orderByCategory: nextOrderByCat,
      ),
      notice: '已移动 ${templateIds.length} 套模板',
    );
  }

  /// 在指定分类内调整模板显示顺序（供拖拽排序与管理中心上移/下移）。
  Future<void> reorderTemplatesInCategory(
    String categoryId,
    int oldIndex,
    int newIndex,
  ) async {
    final items = state.templatesForCategory(categoryId, includeHidden: true);
    if (items.length < 2 || oldIndex < 0 || oldIndex >= items.length) return;
    final ids = items.map((t) => t.id).toList();
    final clampedNew = newIndex.clamp(0, ids.length - 1);
    if (oldIndex == clampedNew) return;
    final moved = ids.removeAt(oldIndex);
    ids.insert(clampedNew, moved);

    final cur = state.templateOverrides;
    final nextOrder = Map<String, List<String>>.from(cur.orderByCategory)
      ..[categoryId] = ids;
    await _persistTemplateOverrides(cur.copyWith(orderByCategory: nextOrder));
  }

  /// 新建用户自定义模板分类。
  Future<ComicCustomCategory?> createCustomTemplateCategory(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;
    final cur = state.templateOverrides;
    final nextOrder = cur.customCategories.isEmpty
        ? 0
        : cur.customCategories.map((c) => c.order).reduce(math.max) + 1;
    final created = ComicCustomCategory(
      id: 'cat_${_uuid.v4().substring(0, 8)}',
      name: trimmed,
      order: nextOrder,
    );
    await _persistTemplateOverrides(
      cur.copyWith(customCategories: [...cur.customCategories, created]),
      notice: '已创建模板分类「$trimmed」',
    );
    return created;
  }

  /// 重命名用户自定义模板分类。
  Future<void> renameCustomTemplateCategory(String id, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    final cur = state.templateOverrides;
    final updated = [
      for (final c in cur.customCategories)
        c.id == id ? c.copyWith(name: trimmed) : c,
    ];
    await _persistTemplateOverrides(
      cur.copyWith(customCategories: updated),
      notice: '已重命名分类为「$trimmed」',
    );
  }

  /// 删除用户自定义模板分类（原归属该分类的模板自动安全回退至默认分类）。
  Future<void> deleteCustomTemplateCategory(String id) async {
    final cur = state.templateOverrides;
    final remaining = cur.customCategories.where((c) => c.id != id).toList();
    final nextCatOverrides = Map<String, String>.from(cur.categoryOverrides)
      ..removeWhere((_, catId) => catId == id);
    final nextOrder = Map<String, List<String>>.from(cur.orderByCategory)
      ..remove(id);
    await _persistTemplateOverrides(
      cur.copyWith(
        customCategories: remaining,
        categoryOverrides: nextCatOverrides,
        orderByCategory: nextOrder,
      ),
      notice: '已删除自定义分类，所属模板已回退默认分类',
    );
  }

  /// 切换模板收藏状态。
  Future<void> toggleTemplateFavorite(String templateId) async {
    final cur = state.templateOverrides;
    final nextFavs = Set<String>.from(cur.favoriteIds);
    if (!nextFavs.add(templateId)) {
      nextFavs.remove(templateId);
    }
    await _persistTemplateOverrides(cur.copyWith(favoriteIds: nextFavs));
  }

  /// 切换模板隐藏状态（隐藏后右侧常用模板栏不显示，管理中心可恢复）。
  Future<void> toggleTemplateHidden(String templateId) async {
    final cur = state.templateOverrides;
    final nextHidden = Set<String>.from(cur.hiddenIds);
    if (!nextHidden.add(templateId)) {
      nextHidden.remove(templateId);
    }
    await _persistTemplateOverrides(cur.copyWith(hiddenIds: nextHidden));
  }

  /// 重命名任意模板（自定义模板直接写盘更新，内置模板记录名称覆盖）。
  Future<void> renameTemplate(String templateId, String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return;
    final isCustom = state.customTemplates.any((t) => t.id == templateId);
    final cur = state.templateOverrides;
    final nextNames = Map<String, String>.from(cur.nameOverrides);
    if (isCustom) {
      await _templateRepo.renameCustomTemplate(templateId, trimmed);
      final all = await _templateRepo.listCustomTemplates();
      nextNames.remove(templateId);
      state = state.copyWith(customTemplates: all);
      await _persistTemplateOverrides(
        cur.copyWith(nameOverrides: nextNames),
        notice: '已重命名模板为「$trimmed」',
      );
      return;
    }

    final builtin = findComicTemplateById(templateId);
    if (builtin == null) return;
    if (builtin.nameZh == trimmed) {
      nextNames.remove(templateId);
    } else {
      nextNames[templateId] = trimmed;
    }
    await _persistTemplateOverrides(
      cur.copyWith(nameOverrides: nextNames),
      notice: '已重命名模板为「$trimmed」',
    );
  }

  /// 用当前活跃画布的画框几何覆写已有自定义模板（支持模板二次编辑）。
  Future<ComicTemplate?> overwriteCustomTemplateFromActivePage(
    String templateId,
  ) async {
    final page = state.activePage;
    final existing = state.customTemplates
        .where((t) => t.id == templateId)
        .firstOrNull;
    if (page == null || existing == null) return null;

    final extracted = createTemplateFromPage(
      page,
      name: existing.nameZh,
      section: state.activeSection,
      tags: existing.tags,
    );
    if (extracted.panels.isEmpty) {
      state = state.copyWith(noticeMessage: '当前半页没有可保存的可见分镜格');
      return null;
    }
    final updated = await _templateRepo.updateCustomTemplate(
      existing.copyWith(
        panels: extracted.panels,
        aspectRatio: extracted.aspectRatio,
        isSpread: extracted.isSpread,
        readingDirection: extracted.readingDirection,
      ),
    );
    final all = await _templateRepo.listCustomTemplates();
    state = state.copyWith(
      customTemplates: all,
      noticeMessage: '已用当前画布更新自定义模板「${updated.nameZh}」',
    );
    return updated;
  }

  /// 一键恢复全部默认模板分类、顺序、名称与隐藏状态。
  Future<void> resetTemplateCatalogOverrides() async {
    await _templateRepo.resetOverrides();
    state = state.copyWith(
      templateOverrides: ComicTemplateOverrides.empty,
      noticeMessage: '已恢复全部默认模板分类与顺序',
    );
  }

  /// 将选中模板 ID 列表导出为 `.json` 模板包字符串。
  String exportTemplatesBundle(List<String> templateIds) {
    final idSet = templateIds.toSet();
    final selected = <ComicTemplate>[
      for (final tpl in state.allTemplates)
        if (idSet.contains(tpl.id))
          tpl.copyWith(nameZh: state.effectiveTemplateName(tpl)),
    ];
    return _templateRepo.exportTemplateBundleJson(selected);
  }

  /// 导入单模板或整组模板包 `.json` 字符串，刷新自定义模板列表并返回导入结果。
  Future<List<ComicTemplate>> importTemplatesBundle(String rawJson) async {
    final imported = await _templateRepo.importTemplateBundleJson(rawJson);
    final all = await _templateRepo.listCustomTemplates();
    state = state.copyWith(
      customTemplates: all,
      noticeMessage: '已成功导入 ${imported.length} 套分镜模板',
    );
    return imported;
  }

  Future<ComicTemplate?> saveActivePageAsCustomTemplate(
    String name, {
    List<String> tags = const [],
  }) async {
    final page = state.activePage;
    if (page == null) return null;
    final tpl = createTemplateFromPage(
      page,
      name: name,
      section: state.activeSection,
      tags: tags,
    );
    if (tpl.panels.isEmpty) {
      state = state.copyWith(noticeMessage: '当前半页没有可保存的可见分镜格');
      return null;
    }
    final saved = await _templateRepo.saveCustomTemplate(tpl);
    final all = await _templateRepo.listCustomTemplates();
    state = state.copyWith(
      customTemplates: all,
      noticeMessage: '已保存自定义模板「${saved.nameZh}」',
    );
    return saved;
  }

  Future<void> renameCustomTemplate(String templateId, String newName) async {
    await renameTemplate(templateId, newName);
  }

  Future<void> deleteCustomTemplate(String templateId) async {
    await _templateRepo.deleteCustomTemplate(templateId);
    final all = await _templateRepo.listCustomTemplates();
    final cur = state.templateOverrides;
    final nextCat = Map<String, String>.from(cur.categoryOverrides)
      ..remove(templateId);
    final nextNames = Map<String, String>.from(cur.nameOverrides)
      ..remove(templateId);
    final nextFavs = Set<String>.from(cur.favoriteIds)..remove(templateId);
    final nextHidden = Set<String>.from(cur.hiddenIds)..remove(templateId);
    final nextOrder = <String, List<String>>{
      for (final e in cur.orderByCategory.entries)
        e.key: e.value.where((id) => id != templateId).toList(),
    };
    state = state.copyWith(customTemplates: all);
    await _persistTemplateOverrides(
      cur.copyWith(
        categoryOverrides: nextCat,
        nameOverrides: nextNames,
        favoriteIds: nextFavs,
        hiddenIds: nextHidden,
        orderByCategory: nextOrder,
      ),
    );
  }

  // ==========================================================================
  // 分镜画框操作与独立参数更新
  // ==========================================================================

  ComicLayer? _editableLayerFor(ComicPage page, ComicLayerKind preferred) {
    final active = page.layers
        .where((l) => l.id == state.activeLayerId)
        .firstOrNull;
    final candidate =
        (active != null && active.kind == preferred)
        ? active
        : (page.layers.where((l) => l.kind == preferred).firstOrNull ??
              active ??
              page.layers.lastOrNull);
    if (candidate == null || !candidate.visible || candidate.locked) {
      state = state.copyWith(noticeMessage: '请先显示并解锁目标图层');
      return null;
    }
    return candidate;
  }

  double _nextOrderInLayer(ComicPage page, String layerId) {
    var maxOrder = -1.0;
    for (final p in page.panels) {
      if (p.layerId == layerId && p.order > maxOrder) maxOrder = p.order;
    }
    for (final e in page.elements) {
      if (e.layerId == layerId && e.order > maxOrder) maxOrder = e.order;
    }
    for (final s in page.strokes) {
      if (s.layerId == layerId && s.order > maxOrder) maxOrder = s.order;
    }
    return maxOrder + 1.0;
  }

  ComicPanel? addRectanglePanel(
    Offset start,
    Offset end, {
    bool isOverlay = false,
  }) {
    final page = state.activePage;
    if (page == null) return null;
    final section = isOverlay ? -1 : state.activeSection;
    final bounds = sectionBounds(page, section);
    final left = math.min(start.dx, end.dx).clamp(bounds.left, bounds.right);
    final top = math.min(start.dy, end.dy).clamp(bounds.top, bounds.bottom);
    final right = math.max(start.dx, end.dx).clamp(bounds.left, bounds.right);
    final bottom = math.max(start.dy, end.dy).clamp(bounds.top, bounds.bottom);
    if (right - left < 12 || bottom - top < 12) return null;

    final layer = _editableLayerFor(
      page,
      isOverlay ? ComicLayerKind.overlay : ComicLayerKind.panel,
    );
    if (layer == null) return null;

    final panel = ComicPanel(
      id: _uuid.v4(),
      type: isOverlay ? ComicPanelType.overlay : ComicPanelType.normal,
      layerId: layer.id,
      order: _nextOrderInLayer(page, layer.id),
      section: section,
      points: rectPolygon(left, top, right - left, bottom - top),
      borderWidth: isOverlay ? 0.0 : comicDefaultFrameWidth,
    );
    _commitActivePage(page.copyWith(panels: [...page.panels, panel]));
    selectPanel(panel.id);
    return panel;
  }

  /// 添加任意有效多边形分镜格（支持普通/叠加格、自定义图层与边框样式）。
  ComicPanel? addPolygonPanel(
    List<Offset> points, {
    bool isOverlay = false,
    String? name,
    String? layerId,
    double? borderWidth,
    int? borderColorValue,
  }) {
    final page = state.activePage;
    if (page == null || !isUsablePolygon(points)) return null;
    final ComicLayer? layer;
    if (layerId != null && layerId.isNotEmpty) {
      final explicit = page.layers.where((l) => l.id == layerId).firstOrNull;
      if (explicit == null || !explicit.visible || explicit.locked) {
        return null;
      }
      layer = explicit;
    } else {
      layer = _editableLayerFor(
        page,
        isOverlay ? ComicLayerKind.overlay : ComicLayerKind.panel,
      );
    }
    if (layer == null) return null;

    final panel = ComicPanel(
      id: _uuid.v4(),
      name: name?.trim() ?? '',
      type: isOverlay ? ComicPanelType.overlay : ComicPanelType.normal,
      layerId: layer.id,
      order: _nextOrderInLayer(page, layer.id),
      section: isOverlay ? -1 : state.activeSection,
      points: List<Offset>.from(points),
      borderWidth:
          (borderWidth ?? (isOverlay ? 0.0 : comicDefaultFrameWidth)).clamp(
            0.0,
            20.0,
          ),
      borderColorValue: borderColorValue ?? 0xFF111111,
    );
    _commitActivePage(page.copyWith(panels: [...page.panels, panel]));
    selectPanel(panel.id);
    return panel;
  }

  /// 按 ID 原子更新当前页中的分镜格，返回更新后的实例。
  ComicPanel? updatePanel(
    String panelId,
    ComicPanel Function(ComicPanel current) updater, {
    bool coalesceUndo = false,
  }) {
    final page = state.activePage;
    if (page == null) return null;
    ComicPanel? result;
    var changed = false;
    final nextPanels = [
      for (final p in page.panels)
        if (p.id == panelId)
          () {
            final updated = updater(p);
            result = updated;
            if (!identical(updated, p) && updated != p) {
              changed = true;
            }
            return updated;
          }()
        else
          p,
    ];
    if (result == null) return null;
    if (changed) {
      _commitActivePage(
        page.copyWith(panels: nextPanels),
        coalesceKey: coalesceUndo ? 'panel:${page.id}:$panelId' : null,
      );
    }
    return result;
  }

  void _forgetPanelPillScopes(
    String projectId,
    String pageId,
    ComicPanel panel,
  ) {
    final scopes = <String>[
      'comic:$projectId:$pageId:${panel.id}:main',
      'comic:$projectId:$pageId:${panel.id}:neg',
      for (final c in panel.genConfig.characterConfig.characters) ...[
        'comic:$projectId:$pageId:${panel.id}:char:${c.id}:pos',
        'comic:$projectId:$pageId:${panel.id}:char:${c.id}:neg',
      ],
    ];
    for (final scope in scopes) {
      PillWorkspaceNotifier.forgetScope(scope);
    }
    try {
      if (ref.exists(pillWorkspaceStorageProvider)) {
        final storage = ref.read(pillWorkspaceStorageProvider);
        for (final scope in scopes) {
          unawaited(storage.deleteScope(scope).catchError((_) {}));
        }
      }
    } catch (_) {
      // 忽略无存储环境下的清理异常
    }
  }

  /// 按 ID 删除分镜格，并清理其专属药丸工作区 scope。
  bool deletePanel(String panelId) {
    final project = state.project;
    final page = state.activePage;
    if (project == null || page == null) return false;
    final target = page.panels.where((p) => p.id == panelId).firstOrNull;
    if (target == null) return false;
    _commitActivePage(
      page.copyWith(
        panels: page.panels.where((p) => p.id != panelId).toList(),
      ),
    );
    if (state.selectedPanelId == panelId) {
      state = state.copyWith(clearSelectedPanel: true);
    }
    _forgetPanelPillScopes(project.id, page.id, target);
    return true;
  }

  /// 按 ID 复制当前页分镜格。
  ComicPanel? duplicatePanelById(
    String panelId, {
    Offset delta = const Offset(20, 20),
  }) {
    final page = state.activePage;
    if (page == null) return null;
    final src = page.panels.where((p) => p.id == panelId).firstOrNull;
    if (src == null) return null;
    final moved = movePanel(
      src.copyWith(
        id: _uuid.v4(),
        order: _nextOrderInLayer(page, src.layerId),
      ),
      delta,
      sectionBounds(page, src.type == ComicPanelType.overlay ? -1 : src.section),
    );
    _commitActivePage(page.copyWith(panels: [...page.panels, moved]));
    selectPanel(moved.id);
    return moved;
  }

  /// 按 ID 删除当前页元素（气泡/文字/贴纸）。
  bool deleteElement(String elementId) {
    final page = state.activePage;
    if (page == null) return false;
    if (!page.elements.any((e) => e.id == elementId)) return false;
    _commitActivePage(
      page.copyWith(
        elements: page.elements.where((e) => e.id != elementId).toList(),
      ),
    );
    if (state.selectedElementId == elementId) {
      state = state.copyWith(clearSelectedElement: true);
    }
    return true;
  }

  /// 按 ID 复制当前页元素。
  ComicElement? duplicateElementById(
    String elementId, {
    Offset delta = const Offset(20, 20),
  }) {
    final page = state.activePage;
    if (page == null) return null;
    final src = page.elements.where((e) => e.id == elementId).firstOrNull;
    if (src == null) return null;
    final copy = src.copyWith(
      id: _uuid.v4(),
      x: src.x + delta.dx,
      y: src.y + delta.dy,
      order: _nextOrderInLayer(page, src.layerId),
    );
    _commitActivePage(page.copyWith(elements: [...page.elements, copy]));
    selectElement(copy.id);
    return copy;
  }

  /// 添加自定义手绘/橡皮笔迹，返回新建的 [ComicStroke]。
  ComicStroke? addCustomStroke({
    required List<Offset> points,
    String? layerId,
    bool isEraser = false,
    int? colorValue,
    double? strokeWidth,
    double opacity = 1.0,
  }) {
    final page = state.activePage;
    if (page == null || points.isEmpty) return null;
    final layer = (layerId != null && layerId.isNotEmpty)
        ? page.layers.where((l) => l.id == layerId).firstOrNull
        : (page.layers.where((l) => l.id == state.activeLayerId).firstOrNull ??
              page.layers.lastOrNull);
    if (layer == null || !layer.visible || layer.locked) return null;
    final stroke = ComicStroke(
      id: _uuid.v4(),
      layerId: layer.id,
      order: _nextOrderInLayer(page, layer.id),
      points: List<Offset>.from(points),
      isEraser: isEraser,
      colorValue:
          colorValue ??
          (isEraser ? page.backgroundColorValue : state.brushColorValue),
      strokeWidth: (strokeWidth ?? state.brushWidth).clamp(1.0, 128.0),
      opacity: opacity.clamp(0.0, 1.0),
    );
    _commitActivePage(page.copyWith(strokes: [...page.strokes, stroke]));
    selectStroke(stroke.id);
    return stroke;
  }

  /// 按 ID 更新手绘笔迹。
  ComicStroke? updateStroke(
    String strokeId,
    ComicStroke Function(ComicStroke current) updater,
  ) {
    final page = state.activePage;
    if (page == null) return null;
    ComicStroke? result;
    var changed = false;
    final nextStrokes = [
      for (final s in page.strokes)
        if (s.id == strokeId)
          () {
            final updated = updater(s);
            result = updated;
            if (!identical(updated, s) && updated != s) {
              changed = true;
            }
            return updated;
          }()
        else
          s,
    ];
    if (result == null) return null;
    if (changed) {
      _commitActivePage(page.copyWith(strokes: nextStrokes));
    }
    return result;
  }

  /// 按 ID 删除手绘笔迹。
  bool deleteStroke(String strokeId) {
    final page = state.activePage;
    if (page == null) return false;
    if (!page.strokes.any((s) => s.id == strokeId)) return false;
    _commitActivePage(
      page.copyWith(
        strokes: page.strokes.where((s) => s.id != strokeId).toList(),
      ),
    );
    if (state.selectedStrokeId == strokeId) {
      state = state.copyWith(clearSelectedStroke: true);
    }
    return true;
  }

  bool splitPanel(String panelId, List<Offset> path) {
    final page = state.activePage;
    if (page == null) return false;
    final target = page.panels.where((p) => p.id == panelId).firstOrNull;
    if (target == null) return false;
    final nextInLayer = page.panels
        .where((p) => p.layerId == target.layerId && p.order > target.order)
        .map((p) => p.order)
        .fold<double?>(
          null,
          (best, o) => best == null ? o : math.min(best, o),
        );
    final parts = splitComicPanel(
      target,
      path,
      gutter: state.cutGutter,
      nextOrder: nextInLayer,
    );
    if (parts == null) {
      state = state.copyWith(noticeMessage: '切割路径无效或产生过小画框');
      return false;
    }
    final sortedParts = sortPanelsByReadingOrder(parts, page.readingDirection);
    final nextPanels = <ComicPanel>[
      for (final p in page.panels)
        if (p.id == panelId) ...sortedParts else p,
    ];
    _commitActivePage(page.copyWith(panels: nextPanels));
    selectPanel(sortedParts.first.id);
    return true;
  }

  void convertPanelType(String panelId, ComicPanelType type) {
    final page = state.activePage;
    if (page == null) return;
    final target = page.panels.where((p) => p.id == panelId).firstOrNull;
    if (target == null || target.type == type) return;
    final points = type == ComicPanelType.overlay
        ? target.points
        : clipToBounds(target.points, sectionBounds(page, state.activeSection));
    if (!isUsablePolygon(points)) {
      state = state.copyWith(noticeMessage: '画框未落在当前半页有效范围内');
      return;
    }
    final updated = target.copyWith(
      type: type,
      points: points,
      section: type == ComicPanelType.overlay ? -1 : state.activeSection,
      clearInitialPoints: true,
    );
    _commitActivePage(
      page.copyWith(
        panels: [for (final p in page.panels) p.id == panelId ? updated : p],
      ),
    );
  }

  void updatePanelBorder(
    String panelId, {
    double? borderWidth,
    int? borderColorValue,
  }) {
    final page = state.activePage;
    if (page == null) return;
    _commitActivePage(
      page.copyWith(
        panels: [
          for (final p in page.panels)
            if (p.id == panelId)
              p.copyWith(
                borderWidth: borderWidth?.clamp(0.0, 20.0),
                borderColorValue: borderColorValue,
              )
            else
              p,
        ],
      ),
    );
  }

  /// 更新指定分镜格的独立生图参数（不写入画布几何撤销栈，支持指定跨页 `projectId/pageId`）。
  void updatePanelGenConfig(
    String panelId,
    ComicPanelGenConfig Function(ComicPanelGenConfig current) updater, {
    String? projectId,
    String? pageId,
  }) {
    final project = state.project;
    if (project == null) return;
    if (projectId != null && projectId != project.id) return;
    final targetPageId = pageId ?? project.activePageId;
    if (targetPageId == null) return;

    var found = false;
    final nextPages = [
      for (final p in project.pages)
        if (p.id == targetPageId)
          p.copyWith(
            panels: [
              for (final panel in p.panels)
                if (panel.id == panelId)
                  () {
                    found = true;
                    return panel.copyWith(
                      genConfig: updater(
                        panel.genConfig,
                      ).copyWith(savedAt: DateTime.now()),
                    );
                  }()
                else
                  panel,
            ],
            updatedAt: DateTime.now(),
          )
        else
          p,
    ];
    if (!found) return;

    // 同步修补可能存在的拖拽临时态，防止拖动结束后旧快照覆盖新参数。
    ComicPage? nextEphemeral = state.ephemeralPage;
    if (nextEphemeral != null && nextEphemeral.id == targetPageId) {
      nextEphemeral = nextEphemeral.copyWith(
        panels: [
          for (final panel in nextEphemeral.panels)
            if (panel.id == panelId)
              panel.copyWith(
                genConfig: updater(
                  panel.genConfig,
                ).copyWith(savedAt: DateTime.now()),
              )
            else
              panel,
        ],
      );
    }

    state = state.copyWith(
      project: project.copyWith(pages: nextPages, updatedAt: DateTime.now()),
      ephemeralPage: nextEphemeral,
      isDirty: true,
    );
    _scheduleAutoSave();
  }

  /// 精准回填分镜生图或导入图结果（切格/切页/拖拽期间均能准确命中 `(projectId, pageId, panelId)`）。
  Future<bool> commitPanelGeneratedImage({
    required String projectId,
    required String pageId,
    required String panelId,
    required String imagePath,
    required int naturalWidth,
    required int naturalHeight,
    int? seed,
    ComicImageFit fit = ComicImageFit.cover,
  }) async {
    ComicPanel patchPanel(ComicPanel panel) {
      final placement = fitPanelImage(
        panel.points,
        Size(naturalWidth.toDouble(), naturalHeight.toDouble()),
        fit: fit,
      );
      final history = [
        imagePath,
        ...panel.imageHistoryPaths.where((p) => p != imagePath),
      ];
      return panel.copyWith(
        imagePath: imagePath,
        imageNaturalWidth: naturalWidth,
        imageNaturalHeight: naturalHeight,
        imageHistoryPaths: history,
        imageOffset: placement.offset,
        imageScale: placement.scale,
        imageRotationDeg: 0.0,
        genConfig: seed != null
            ? panel.genConfig.copyWith(lastGeneratedSeed: seed)
            : panel.genConfig,
      );
    }

    final currentProject = state.project;
    if (currentProject != null && currentProject.id == projectId) {
      final targetPage = currentProject.pages
          .where((p) => p.id == pageId)
          .firstOrNull;
      if (targetPage == null ||
          !targetPage.panels.any((p) => p.id == panelId)) {
        state = state.copyWith(
          noticeMessage: '原分镜格已删除或已切割，新生成图像已保存在工程资产目录中',
        );
        return false;
      }

      ComicPage patchPage(ComicPage page) => page.copyWith(
        panels: [
          for (final panel in page.panels)
            panel.id == panelId ? patchPanel(panel) : panel,
        ],
        updatedAt: DateTime.now(),
      );

      final nextPages = [
        for (final p in currentProject.pages)
          p.id == pageId ? patchPage(p) : p,
      ];
      if (_dragStartPage != null && _dragStartPage!.id == pageId) {
        _dragStartPage = patchPage(_dragStartPage!);
      }
      final nextEphemeral =
          state.ephemeralPage != null && state.ephemeralPage!.id == pageId
          ? patchPage(state.ephemeralPage!)
          : state.ephemeralPage;

      state = state.copyWith(
        project: currentProject.copyWith(
          pages: nextPages,
          updatedAt: DateTime.now(),
        ),
        ephemeralPage: nextEphemeral,
        isDirty: true,
        assetRevision: state.assetRevision + 1,
      );
      await saveNow();
      return true;
    }

    // 用户已切换到其他工程：直接从磁盘加载原工程并原子回填保存。
    final diskProject = await _projectRepo.loadProject(projectId);
    if (diskProject == null) return false;
    final targetPage = diskProject.pages
        .where((p) => p.id == pageId)
        .firstOrNull;
    if (targetPage == null || !targetPage.panels.any((p) => p.id == panelId)) {
      return false;
    }
    final nextPages = [
      for (final p in diskProject.pages)
        if (p.id == pageId)
          p.copyWith(
            panels: [
              for (final panel in p.panels)
                panel.id == panelId ? patchPanel(panel) : panel,
            ],
            updatedAt: DateTime.now(),
          )
        else
          p,
    ];
    await _projectRepo.saveProject(
      diskProject.copyWith(pages: nextPages, updatedAt: DateTime.now()),
    );
    return true;
  }

  /// 从外部字节直接导入图片到指定分镜格。
  Future<bool> importImageToPanel(
    String panelId,
    Uint8List bytes, {
    required int naturalWidth,
    required int naturalHeight,
    String extension = 'png',
    ComicImageFit fit = ComicImageFit.cover,
  }) async {
    final project = state.project;
    final page = state.activePage;
    if (project == null || page == null) return false;
    final rel = await _projectRepo.savePanelImageBytes(
      project.id,
      bytes,
      extension: extension,
    );
    return commitPanelGeneratedImage(
      projectId: project.id,
      pageId: page.id,
      panelId: panelId,
      imagePath: rel,
      naturalWidth: naturalWidth,
      naturalHeight: naturalHeight,
      fit: fit,
    );
  }

  /// 切换分镜格候选历史图。
  void selectPanelHistoryImage(
    String panelId,
    String imagePath, {
    required int naturalWidth,
    required int naturalHeight,
    ComicImageFit fit = ComicImageFit.cover,
  }) {
    final page = state.activePage;
    if (page == null) return;
    final target = page.panels.where((p) => p.id == panelId).firstOrNull;
    if (target == null) return;
    final placement = fitPanelImage(
      target.points,
      Size(naturalWidth.toDouble(), naturalHeight.toDouble()),
      fit: fit,
    );
    _commitActivePage(
      page.copyWith(
        panels: [
          for (final p in page.panels)
            if (p.id == panelId)
              p.copyWith(
                imagePath: imagePath,
                imageNaturalWidth: naturalWidth,
                imageNaturalHeight: naturalHeight,
                imageOffset: placement.offset,
                imageScale: placement.scale,
                imageRotationDeg: 0.0,
              )
            else
              p,
        ],
      ),
    );
    state = state.copyWith(assetRevision: state.assetRevision + 1);
  }

  /// 更新画框内图片构图位置/缩放/旋转（供 `ComicCropDialog` 或画布构图模式调用）。
  void updatePanelImageTransform(
    String panelId, {
    Offset? offset,
    double? scale,
    double? rotationDeg,
  }) {
    final page = state.activePage;
    if (page == null) return;
    _commitActivePage(
      page.copyWith(
        panels: [
          for (final p in page.panels)
            if (p.id == panelId)
              p.copyWith(
                imageOffset: offset ?? p.imageOffset,
                imageScale: scale ?? p.imageScale,
                imageRotationDeg: rotationDeg ?? p.imageRotationDeg,
              )
            else
              p,
        ],
      ),
      coalesceKey: 'panel_img:${page.id}:$panelId',
    );
  }

  void clearPanelImage(String panelId) {
    final page = state.activePage;
    if (page == null) return;
    _commitActivePage(
      page.copyWith(
        panels: [
          for (final p in page.panels)
            if (p.id == panelId) p.copyWith(clearImage: true) else p,
        ],
      ),
    );
  }

  // ==========================================================================
  // 气泡、文字、贴纸与手绘笔迹
  // ==========================================================================

  ComicLayer? _resolveElementLayer(ComicPage page, String? layerId) {
    if (layerId != null && layerId.isNotEmpty) {
      final explicit = page.layers.where((l) => l.id == layerId).firstOrNull;
      if (explicit == null || !explicit.visible || explicit.locked) {
        return null;
      }
      return explicit;
    }
    return _editableLayerFor(page, ComicLayerKind.bubble);
  }

  ComicElement? addSpeechBubble(
    ComicSpeechBubblePreset preset, {
    Offset? center,
    String text = '',
    String? layerId,
  }) {
    final page = state.activePage;
    if (page == null) return null;
    final layer = _resolveElementLayer(page, layerId);
    if (layer == null) return null;
    final ratio = preset.aspectRatio;
    final width = math.min(page.width * 0.38, page.height * 0.38 * ratio);
    final height = width / ratio;
    final c = center ?? Offset(page.width / 2.0, page.height / 2.0);
    final el = ComicElement(
      id: _uuid.v4(),
      kind: ComicElementKind.bubble,
      name: preset.nameZh,
      layerId: layer.id,
      order: _nextOrderInLayer(page, layer.id),
      x: c.dx - width / 2.0,
      y: c.dy - height / 2.0,
      width: width,
      height: height,
      bubble: SpeechBubbleSpec(preset: preset),
      text: text,
      writingMode: page.readingDirection == ComicReadingDirection.rtl
          ? ComicWritingMode.verticalRl
          : ComicWritingMode.horizontalTb,
    );
    _commitActivePage(page.copyWith(elements: [...page.elements, el]));
    selectElement(el.id);
    return el;
  }

  ComicElement? addTextElement(
    Rect rect, {
    String text = '输入文字',
    ComicWritingMode? writingMode,
    String? layerId,
  }) {
    final page = state.activePage;
    if (page == null) return null;
    final layer = _resolveElementLayer(page, layerId);
    if (layer == null) return null;
    final w = rect.width < 24 ? 220.0 : rect.width;
    final h = rect.height < 24 ? 100.0 : rect.height;
    final el = ComicElement(
      id: _uuid.v4(),
      kind: ComicElementKind.text,
      name: '文字',
      layerId: layer.id,
      order: _nextOrderInLayer(page, layer.id),
      x: rect.left,
      y: rect.top,
      width: w,
      height: h,
      text: text,
      writingMode:
          writingMode ??
          (page.readingDirection == ComicReadingDirection.rtl
              ? ComicWritingMode.verticalRl
              : ComicWritingMode.horizontalTb),
      textStrokeWidth: 2.0,
    );
    _commitActivePage(page.copyWith(elements: [...page.elements, el]));
    selectElement(el.id);
    return el;
  }

  ComicElement? addStickerElement({
    required String assetPath,
    required bool isBuiltin,
    required Size naturalSize,
    String? stickerId,
    String name = '贴纸',
    Offset? center,
    BlendMode blendMode = BlendMode.srcOver,
    int? tintColorValue,
    bool tileable = false,
    String? layerId,
  }) {
    final page = state.activePage;
    if (page == null) return null;
    final layer = _resolveElementLayer(page, layerId);
    if (layer == null) return null;
    final nw = naturalSize.width <= 0 ? 256.0 : naturalSize.width;
    final nh = naturalSize.height <= 0 ? 256.0 : naturalSize.height;
    final scale = math.min(
      1.0,
      math.min(page.width * 0.36 / nw, page.height * 0.36 / nh),
    );
    final w = nw * scale;
    final h = nh * scale;
    final c = center ?? Offset(page.width / 2.0, page.height / 2.0);
    final el = ComicElement(
      id: _uuid.v4(),
      kind: ComicElementKind.sticker,
      name: name,
      layerId: layer.id,
      order: _nextOrderInLayer(page, layer.id),
      x: c.dx - w / 2.0,
      y: c.dy - h / 2.0,
      width: w,
      height: h,
      stickerId: stickerId,
      stickerAssetPath: assetPath,
      stickerIsBuiltin: isBuiltin,
      blendMode: blendMode,
      tintColorValue: tintColorValue,
      tileable: tileable,
    );
    _commitActivePage(page.copyWith(elements: [...page.elements, el]));
    selectElement(el.id);
    return el;
  }

  void updateElement(
    String elementId,
    ComicElement Function(ComicElement current) updater, {
    bool coalesceUndo = true,
  }) {
    final page = state.activePage;
    if (page == null) return;
    var changed = false;
    final nextElements = [
      for (final e in page.elements)
        if (e.id == elementId)
          () {
            final updated = updater(e);
            if (!identical(updated, e) && updated != e) {
              changed = true;
            }
            return updated;
          }()
        else
          e,
    ];
    if (!changed) return;
    _commitActivePage(
      page.copyWith(elements: nextElements),
      coalesceKey: coalesceUndo ? 'el:${page.id}:$elementId' : null,
    );
  }

  void addStroke(List<Offset> points, {bool? isEraser}) {
    final page = state.activePage;
    if (page == null || points.isEmpty) return;
    final layer = page.layers
        .where((l) => l.id == state.activeLayerId)
        .firstOrNull ?? page.layers.lastOrNull;
    if (layer == null || !layer.visible || layer.locked) {
      state = state.copyWith(noticeMessage: '请先显示并解锁当前图层');
      return;
    }
    final erase = isEraser ?? (state.activeTool == ComicTool.eraser);
    final stroke = ComicStroke(
      id: _uuid.v4(),
      layerId: layer.id,
      order: _nextOrderInLayer(page, layer.id),
      points: points,
      isEraser: erase,
      colorValue: erase ? page.backgroundColorValue : state.brushColorValue,
      strokeWidth: state.brushWidth,
    );
    _commitActivePage(page.copyWith(strokes: [...page.strokes, stroke]));
  }

  void deleteSelection() {
    cancelPageDrag();
    final page = state.activePage;
    if (page == null) return;
    if (state.selectedElementId != null) {
      _commitActivePage(
        page.copyWith(
          elements: page.elements
              .where((e) => e.id != state.selectedElementId)
              .toList(),
        ),
      );
      clearSelection();
    } else if (state.selectedPanelId != null) {
      _commitActivePage(
        page.copyWith(
          panels: page.panels
              .where((p) => p.id != state.selectedPanelId)
              .toList(),
        ),
      );
      clearSelection();
    } else if (state.selectedStrokeId != null) {
      _commitActivePage(
        page.copyWith(
          strokes: page.strokes
              .where((s) => s.id != state.selectedStrokeId)
              .toList(),
        ),
      );
      clearSelection();
    }
  }

  void duplicateSelection() {
    final page = state.activePage;
    if (page == null) return;
    if (state.selectedElementId != null) {
      final src = state.selectedElement;
      if (src == null) return;
      final copy = src.copyWith(
        id: _uuid.v4(),
        x: src.x + 20,
        y: src.y + 20,
        order: _nextOrderInLayer(page, src.layerId),
      );
      _commitActivePage(page.copyWith(elements: [...page.elements, copy]));
      selectElement(copy.id);
    } else if (state.selectedPanelId != null) {
      final src = state.selectedPanel;
      if (src == null) return;
      final moved = movePanel(
        src.copyWith(
          id: _uuid.v4(),
          order: _nextOrderInLayer(page, src.layerId),
        ),
        const Offset(20, 20),
        sectionBounds(page, src.type == ComicPanelType.overlay ? -1 : src.section),
      );
      _commitActivePage(page.copyWith(panels: [...page.panels, moved]));
      selectPanel(moved.id);
    } else if (state.selectedStrokeId != null) {
      final src = state.selectedStroke;
      if (src == null) return;
      final copy = src.copyWith(
        id: _uuid.v4(),
        points: src.points.map((p) => Offset(p.dx + 20, p.dy + 20)).toList(),
        order: _nextOrderInLayer(page, src.layerId),
      );
      _commitActivePage(page.copyWith(strokes: [...page.strokes, copy]));
      selectStroke(copy.id);
    }
  }

  // ==========================================================================
  // 图层管理
  // ==========================================================================

  void selectLayer(String layerId) {
    state = state.copyWith(activeLayerId: layerId);
  }

  ComicLayer? addLayerReturning(
    String name, {
    ComicLayerKind kind = ComicLayerKind.drawing,
  }) {
    final page = state.activePage;
    if (page == null) return null;
    final layer = ComicLayer(
      id: _uuid.v4(),
      name: name.trim().isEmpty ? '新图层 ${page.layers.length + 1}' : name.trim(),
      kind: kind,
      order: page.layers.length,
    );
    _commitActivePage(page.copyWith(layers: [...page.layers, layer]));
    state = state.copyWith(activeLayerId: layer.id);
    return layer;
  }

  void addLayer(String name, {ComicLayerKind kind = ComicLayerKind.drawing}) {
    addLayerReturning(name, kind: kind);
  }

  void updateLayer(
    String layerId, {
    String? name,
    ComicLayerKind? kind,
    bool? visible,
    bool? locked,
    double? opacity,
  }) {
    final page = state.activePage;
    if (page == null) return;
    if (!page.layers.any((l) => l.id == layerId)) return;
    final trimmed = name?.trim();
    _commitActivePage(
      page.copyWith(
        layers: [
          for (final l in page.layers)
            if (l.id == layerId)
              l.copyWith(
                name: (trimmed != null && trimmed.isNotEmpty) ? trimmed : l.name,
                kind: kind ?? l.kind,
                visible: visible ?? l.visible,
                locked: locked ?? l.locked,
                opacity: opacity?.clamp(0.0, 1.0) ?? l.opacity,
              )
            else
              l,
        ],
      ),
    );
  }

  void reorderLayerTo(String layerId, int targetIndex) {
    final page = state.activePage;
    if (page == null || page.layers.length < 2) return;
    final list = [...page.layers];
    final idx = list.indexWhere((l) => l.id == layerId);
    if (idx < 0) return;
    final clamped = targetIndex.clamp(0, list.length - 1);
    if (idx == clamped) return;
    final moved = list.removeAt(idx);
    list.insert(clamped, moved);
    _commitActivePage(
      page.copyWith(
        layers: [
          for (var i = 0; i < list.length; i++) list[i].copyWith(order: i),
        ],
      ),
    );
  }

  /// 删除图层；`force == false` 仅允许删除空图层，`force == true` 同时移除该层所有内容并记入单步 Undo。
  bool deleteLayer(String layerId, {bool force = false}) {
    final project = state.project;
    final page = state.activePage;
    if (project == null || page == null || page.layers.length <= 1) return false;
    if (!page.layers.any((l) => l.id == layerId)) return false;
    final removedPanels = page.panels
        .where((p) => p.layerId == layerId)
        .toList();
    final hasContent =
        removedPanels.isNotEmpty ||
        page.elements.any((e) => e.layerId == layerId) ||
        page.strokes.any((s) => s.layerId == layerId);
    if (hasContent && !force) return false;

    final remaining = page.layers.where((l) => l.id != layerId).toList();
    final reindexedLayers = [
      for (var i = 0; i < remaining.length; i++) remaining[i].copyWith(order: i),
    ];
    final nextPanels = force
        ? page.panels.where((p) => p.layerId != layerId).toList()
        : page.panels;
    final nextElements = force
        ? page.elements.where((e) => e.layerId != layerId).toList()
        : page.elements;
    final nextStrokes = force
        ? page.strokes.where((s) => s.layerId != layerId).toList()
        : page.strokes;

    _commitActivePage(
      page.copyWith(
        layers: reindexedLayers,
        panels: nextPanels,
        elements: nextElements,
        strokes: nextStrokes,
      ),
    );
    state = state.copyWith(
      activeLayerId: state.activeLayerId == layerId
          ? reindexedLayers.last.id
          : state.activeLayerId,
      clearSelectedPanel:
          state.selectedPanelId != null &&
          !nextPanels.any((p) => p.id == state.selectedPanelId),
      clearSelectedElement:
          state.selectedElementId != null &&
          !nextElements.any((e) => e.id == state.selectedElementId),
      clearSelectedStroke:
          state.selectedStrokeId != null &&
          !nextStrokes.any((s) => s.id == state.selectedStrokeId),
    );
    if (force) {
      for (final panel in removedPanels) {
        _forgetPanelPillScopes(project.id, page.id, panel);
      }
    }
    return true;
  }

  /// 调整指定项在所属图层内的 z-order（支持精确 `order` 或相对步进 `delta`）。
  void setItemOrderInLayer({
    required String kind,
    required String id,
    double? order,
    int? delta,
  }) {
    final page = state.activePage;
    if (page == null) return;
    if (order != null) {
      _commitActivePage(
        page.copyWith(
          panels: kind == 'panel'
              ? [
                  for (final p in page.panels)
                    p.id == id ? p.copyWith(order: order) : p,
                ]
              : page.panels,
          elements: kind == 'element'
              ? [
                  for (final e in page.elements)
                    e.id == id ? e.copyWith(order: order) : e,
                ]
              : page.elements,
          strokes: kind == 'stroke'
              ? [
                  for (final s in page.strokes)
                    s.id == id ? s.copyWith(order: order) : s,
                ]
              : page.strokes,
        ),
      );
      return;
    }
    if (delta == null || delta == 0) return;
    String? layerId;
    if (kind == 'panel') {
      layerId = page.panels.where((p) => p.id == id).firstOrNull?.layerId;
    } else if (kind == 'element') {
      layerId = page.elements.where((e) => e.id == id).firstOrNull?.layerId;
    } else if (kind == 'stroke') {
      layerId = page.strokes.where((s) => s.id == id).firstOrNull?.layerId;
    }
    if (layerId == null) return;

    final entries = <({String kind, String id, double order})>[
      for (final p in page.panels)
        if (p.layerId == layerId) (kind: 'panel', id: p.id, order: p.order),
      for (final e in page.elements)
        if (e.layerId == layerId) (kind: 'element', id: e.id, order: e.order),
      for (final s in page.strokes)
        if (s.layerId == layerId) (kind: 'stroke', id: s.id, order: s.order),
    ]..sort((a, b) => a.order.compareTo(b.order));

    final idx = entries.indexWhere((e) => e.kind == kind && e.id == id);
    if (idx < 0) return;
    final target = (idx + delta).clamp(0, entries.length - 1);
    if (idx == target) return;
    final moved = entries.removeAt(idx);
    entries.insert(target, moved);
    final orderMap = <String, double>{
      for (var i = 0; i < entries.length; i++)
        '${entries[i].kind}:${entries[i].id}': i.toDouble(),
    };
    _commitActivePage(
      page.copyWith(
        panels: [
          for (final p in page.panels)
            orderMap.containsKey('panel:${p.id}')
                ? p.copyWith(order: orderMap['panel:${p.id}']!)
                : p,
        ],
        elements: [
          for (final e in page.elements)
            orderMap.containsKey('element:${e.id}')
                ? e.copyWith(order: orderMap['element:${e.id}']!)
                : e,
        ],
        strokes: [
          for (final s in page.strokes)
            orderMap.containsKey('stroke:${s.id}')
                ? s.copyWith(order: orderMap['stroke:${s.id}']!)
                : s,
        ],
      ),
    );
  }

  /// 将指定分镜/元素/笔迹移动到目标图层（分配目标图层末尾 z-order）。
  void moveItemToLayer({
    required String kind,
    required String id,
    required String targetLayerId,
  }) {
    final page = state.activePage;
    if (page == null) return;
    if (!page.layers.any((l) => l.id == targetLayerId)) return;
    final nextOrder = _nextOrderInLayer(page, targetLayerId);
    _commitActivePage(
      page.copyWith(
        panels: kind == 'panel'
            ? [
                for (final p in page.panels)
                  p.id == id
                      ? p.copyWith(layerId: targetLayerId, order: nextOrder)
                      : p,
              ]
            : page.panels,
        elements: kind == 'element'
            ? [
                for (final e in page.elements)
                  e.id == id
                      ? e.copyWith(layerId: targetLayerId, order: nextOrder)
                      : e,
              ]
            : page.elements,
        strokes: kind == 'stroke'
            ? [
                for (final s in page.strokes)
                  s.id == id
                      ? s.copyWith(layerId: targetLayerId, order: nextOrder)
                      : s,
              ]
            : page.strokes,
      ),
    );
  }

  void renameLayer(String layerId, String name) {
    final page = state.activePage;
    final trimmed = name.trim();
    if (page == null || trimmed.isEmpty) return;
    _commitActivePage(
      page.copyWith(
        layers: [
          for (final l in page.layers)
            l.id == layerId ? l.copyWith(name: trimmed) : l,
        ],
      ),
    );
  }

  void toggleLayerVisibility(String layerId) {
    final page = state.activePage;
    if (page == null) return;
    _commitActivePage(
      page.copyWith(
        layers: [
          for (final l in page.layers)
            l.id == layerId ? l.copyWith(visible: !l.visible) : l,
        ],
      ),
    );
  }

  void toggleLayerLocked(String layerId) {
    final page = state.activePage;
    if (page == null) return;
    _commitActivePage(
      page.copyWith(
        layers: [
          for (final l in page.layers)
            l.id == layerId ? l.copyWith(locked: !l.locked) : l,
        ],
      ),
    );
  }

  void setLayerOpacity(String layerId, double opacity) {
    final page = state.activePage;
    if (page == null) return;
    final clamped = opacity.clamp(0.0, 1.0);
    final existing = page.layers.where((l) => l.id == layerId).firstOrNull;
    if (existing == null || existing.opacity == clamped) return;
    _commitActivePage(
      page.copyWith(
        layers: [
          for (final l in page.layers)
            l.id == layerId ? l.copyWith(opacity: clamped) : l,
        ],
      ),
      coalesceKey: 'layer_opacity:${page.id}:$layerId',
    );
  }

  void reorderLayer(String layerId, int direction) {
    final page = state.activePage;
    if (page == null) return;
    final list = [...page.layers];
    final idx = list.indexWhere((l) => l.id == layerId);
    final target = idx + direction;
    if (idx < 0 || target < 0 || target >= list.length) return;
    final item = list.removeAt(idx);
    list.insert(target, item);
    _commitActivePage(
      page.copyWith(
        layers: [
          for (var i = 0; i < list.length; i++) list[i].copyWith(order: i),
        ],
      ),
    );
  }

  void mergeLayerDown(String layerId) {
    final page = state.activePage;
    if (page == null) return;
    final idx = page.layers.indexWhere((l) => l.id == layerId);
    if (idx <= 0) return;
    final src = page.layers[idx];
    final dst = page.layers[idx - 1];
    if (src.locked || dst.locked || src.visible != dst.visible) return;

    final offset = _nextOrderInLayer(page, dst.id);
    _commitActivePage(
      page.copyWith(
        layers: page.layers.where((l) => l.id != layerId).toList(),
        panels: [
          for (final p in page.panels)
            p.layerId == layerId
                ? p.copyWith(layerId: dst.id, order: p.order + offset)
                : p,
        ],
        elements: [
          for (final e in page.elements)
            e.layerId == layerId
                ? e.copyWith(layerId: dst.id, order: e.order + offset)
                : e,
        ],
        strokes: [
          for (final s in page.strokes)
            s.layerId == layerId
                ? s.copyWith(layerId: dst.id, order: s.order + offset)
                : s,
        ],
      ),
    );
    state = state.copyWith(activeLayerId: dst.id);
  }

  void deleteEmptyLayer(String layerId) {
    final page = state.activePage;
    if (page == null || page.layers.length <= 1) return;
    final hasContent =
        page.panels.any((p) => p.layerId == layerId) ||
        page.elements.any((e) => e.layerId == layerId) ||
        page.strokes.any((s) => s.layerId == layerId);
    if (hasContent) return;
    final remaining = page.layers.where((l) => l.id != layerId).toList();
    _commitActivePage(page.copyWith(layers: remaining));
    if (state.activeLayerId == layerId) {
      state = state.copyWith(activeLayerId: remaining.last.id);
    }
  }

  void moveSelectionOrder(int direction) {
    final page = state.activePage;
    if (page == null) return;
    final layerId =
        state.selectedPanel?.layerId ??
        state.selectedElement?.layerId ??
        state.selectedStroke?.layerId;
    if (layerId == null) return;

    final entries = <({String kind, String id, double order})>[
      for (final p in page.panels)
        if (p.layerId == layerId) (kind: 'panel', id: p.id, order: p.order),
      for (final e in page.elements)
        if (e.layerId == layerId) (kind: 'element', id: e.id, order: e.order),
      for (final s in page.strokes)
        if (s.layerId == layerId) (kind: 'stroke', id: s.id, order: s.order),
    ]..sort((a, b) => a.order.compareTo(b.order));

    final selKind = state.selectedPanelId != null
        ? 'panel'
        : (state.selectedElementId != null ? 'element' : 'stroke');
    final selId =
        state.selectedPanelId ??
        state.selectedElementId ??
        state.selectedStrokeId;
    final idx = entries.indexWhere((e) => e.kind == selKind && e.id == selId);
    final target = idx + direction;
    if (idx < 0 || target < 0 || target >= entries.length) return;

    final moved = entries.removeAt(idx);
    entries.insert(target, moved);
    final orderMap = <String, double>{
      for (var i = 0; i < entries.length; i++)
        '${entries[i].kind}:${entries[i].id}': i.toDouble(),
    };

    _commitActivePage(
      page.copyWith(
        panels: [
          for (final p in page.panels)
            orderMap.containsKey('panel:${p.id}')
                ? p.copyWith(order: orderMap['panel:${p.id}']!)
                : p,
        ],
        elements: [
          for (final e in page.elements)
            orderMap.containsKey('element:${e.id}')
                ? e.copyWith(order: orderMap['element:${e.id}']!)
                : e,
        ],
        strokes: [
          for (final s in page.strokes)
            orderMap.containsKey('stroke:${s.id}')
                ? s.copyWith(order: orderMap['stroke:${s.id}']!)
                : s,
        ],
      ),
    );
  }
}

final comicWorkspaceProvider =
    NotifierProvider<ComicWorkspaceNotifier, ComicWorkspaceState>(
      ComicWorkspaceNotifier.new,
    );

// ============================================================================
// 细粒度状态切片 Providers（供三栏 UI 与画布按需 select，隔离无关状态变动）
// ============================================================================

/// 当前展示页切片（拖拽中优先返回 `ephemeralPage`，其余返回正式当前页）。
final comicDisplayPageProvider = Provider<ComicPage?>(
  (ref) => ref.watch(comicWorkspaceProvider.select((s) => s.displayPage)),
);

/// 当前选中分镜切片（仅在当前分镜对象变化时通知，隔离其他分镜/气泡/保存态变化）。
final comicSelectedPanelProvider = Provider<ComicPanel?>(
  (ref) => ref.watch(comicWorkspaceProvider.select((s) => s.selectedPanel)),
);

/// 当前选中元素（气泡/文字/贴纸）切片。
final comicSelectedElementProvider = Provider<ComicElement?>(
  (ref) => ref.watch(comicWorkspaceProvider.select((s) => s.selectedElement)),
);

/// 当前画布视图模式切片（总览 vs 单页精编）。
final comicViewModeProvider = Provider<ComicViewMode>(
  (ref) => ref.watch(comicWorkspaceProvider.select((s) => s.viewMode)),
);

/// 保存态切片（隔离 `isSaving` / `isDirty` 翻转不触发左侧生图编辑列或右侧抽屉重建）。
final comicSaveStatusSliceProvider =
    Provider<({bool isDirty, bool isSaving, DateTime? lastSavedAt})>(
      (ref) => ref.watch(
        comicWorkspaceProvider.select(
          (s) => (
            isDirty: s.isDirty,
            isSaving: s.isSaving,
            lastSavedAt: s.lastSavedAt,
          ),
        ),
      ),
    );

/// 模板目录切片（仅在自定义模板、覆盖配置或 RTL 镜像变更时通知）。
final comicTemplateCatalogSliceProvider = Provider<
  ({
    List<ComicTemplate> customTemplates,
    ComicTemplateOverrides overrides,
    List<ComicResolvedTemplateCategory> resolvedCategories,
    bool mirrorRtl,
  })
>(
  (ref) => ref.watch(
    comicWorkspaceProvider.select(
      (s) => (
        customTemplates: s.customTemplates,
        overrides: s.templateOverrides,
        resolvedCategories: s.resolvedCategories,
        mirrorRtl: s.mirrorTemplateForRtl,
      ),
    ),
  ),
);

/// 撤销/重做可用态切片。
final comicUndoRedoSliceProvider = Provider<({bool canUndo, bool canRedo})>(
  (ref) => ref.watch(
    comicWorkspaceProvider.select(
      (s) => (canUndo: s.canUndo, canRedo: s.canRedo),
    ),
  ),
);
