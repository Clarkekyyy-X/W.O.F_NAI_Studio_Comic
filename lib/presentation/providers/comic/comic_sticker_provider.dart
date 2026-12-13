import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/storage_keys.dart';
import '../../../core/storage/local_storage_service.dart';
import '../../../core/utils/app_logger.dart';
import '../../../data/services/comic/comic_sticker_repository.dart';

/// 漫画贴纸库仓储单例 Provider。
final comicStickerRepositoryProvider = Provider<ComicStickerRepository>(
  (ref) => ComicStickerRepository(),
);

/// 漫画贴纸库 UI 视图状态。
class ComicStickerLibraryState {
  const ComicStickerLibraryState({
    this.isLoading = false,
    this.isLoaded = false,
    this.errorMessage,
    this.packs = const <ComicStickerPackInfo>[],
    this.builtinItems = const <ComicStickerEntry>[],
    this.customItems = const <ComicStickerEntry>[],
    this.externalCategories = const <ComicExternalStickerCategory>[],
    this.favoriteIds = const <String>{},
    this.recentIds = const <String>[],
    this.selectedPackId = '01_manga_general',
    this.selectedCategory,
    this.searchQuery = '',
    this.showMatureEffects = true,
    this.customFolderPath,
  });

  static const String categoryFavorites = '__favorites__';
  static const String categoryRecent = '__recent__';

  final bool isLoading;
  final bool isLoaded;
  final String? errorMessage;

  /// 内置三分区 + 末尾 `custom` 自定义分区元数据。
  final List<ComicStickerPackInfo> packs;
  final List<ComicStickerEntry> builtinItems;
  final List<ComicStickerEntry> customItems;
  final List<ComicExternalStickerCategory> externalCategories;

  final Set<String> favoriteIds;
  final List<String> recentIds;

  final String selectedPackId;

  /// `null` = 当前分区全部；`__favorites__` = 收藏；`__recent__` = 最近使用；否则为子分类 key。
  final String? selectedCategory;
  final String searchQuery;
  final bool showMatureEffects;
  final String? customFolderPath;

  static final Expando<List<ComicStickerEntry>> _allItemsCache =
      Expando<List<ComicStickerEntry>>('comicStickerAllItems');
  static final Expando<List<ComicExternalStickerSource>>
  _allExternalSourcesCache = Expando<List<ComicExternalStickerSource>>(
    'comicStickerExternalSources',
  );

  List<ComicStickerEntry> get allItems => _allItemsCache[this] ??=
      List<ComicStickerEntry>.unmodifiable(<ComicStickerEntry>[
        ...builtinItems,
        ...customItems,
      ]);

  /// 结合 `showMatureEffects` 开关过滤后的可见分区列表。
  List<ComicStickerPackInfo> get visiblePacks => packs
      .where((pack) => showMatureEffects || !pack.isMature)
      .toList(growable: false);

  /// 展平的全部推荐外部素材站列表（以 `externalCategories` 为键记忆化，无关状态更新保持 `identical` 引用）。
  List<ComicExternalStickerSource> get allExternalSources =>
      _allExternalSourcesCache[externalCategories] ??=
          List<ComicExternalStickerSource>.unmodifiable(
            externalCategories.expand((cat) => cat.sources),
          );

  /// 按 ID 快速索引（内置 + 自定义）。
  ComicStickerEntry? findById(String id) {
    for (final item in builtinItems) {
      if (item.id == id) return item;
    }
    for (final item in customItems) {
      if (item.id == id) return item;
    }
    return null;
  }

  bool isFavorite(String stickerId) => favoriteIds.contains(stickerId);

  List<ComicStickerEntry> get favoriteItems => allItems
      .where(
        (item) =>
            favoriteIds.contains(item.id) &&
            (showMatureEffects || !item.isMature),
      )
      .toList(growable: false);

  List<ComicStickerEntry> get recentItems {
    final result = <ComicStickerEntry>[];
    for (final id in recentIds) {
      final item = findById(id);
      if (item != null && (showMatureEffects || !item.isMature)) {
        result.add(item);
      }
    }
    return result;
  }

  /// 当前选中分区下的二级子分类胶囊清单（含每类数量）。
  List<({String id, String label, int count})> get categoriesForSelectedPack {
    final pool = selectedPackId == ComicStickerRepository.customPackId
        ? customItems
        : builtinItems.where((item) => item.pack == selectedPackId);
    final counts = <String, int>{};
    final labels = <String, String>{};
    final order = <String>[];
    for (final item in pool) {
      if (!counts.containsKey(item.category)) {
        order.add(item.category);
        labels[item.category] = item.categoryZh;
      }
      counts[item.category] = (counts[item.category] ?? 0) + 1;
    }
    return order
        .map(
          (key) => (
            id: key,
            label: labels[key] ?? key,
            count: counts[key] ?? 0,
          ),
        )
        .toList(growable: false);
  }

  /// 当前视图最终展示的贴纸列表：
  /// - 若输入搜索词：跨全部可见分区实时模糊检索（中/日/英/标签）
  /// - 否则按「收藏 / 最近 / 当前分区 + 子分类」精确筛选
  List<ComicStickerEntry> get filteredItems {
    final q = searchQuery.trim();
    if (q.isNotEmpty) {
      return allItems
          .where(
            (item) =>
                (showMatureEffects || !item.isMature) && item.matchesQuery(q),
          )
          .toList(growable: false);
    }

    if (selectedCategory == categoryFavorites) {
      return favoriteItems;
    }
    if (selectedCategory == categoryRecent) {
      return recentItems;
    }

    final Iterable<ComicStickerEntry> base;
    if (selectedPackId == ComicStickerRepository.customPackId) {
      base = customItems;
    } else {
      base = builtinItems.where(
        (item) =>
            item.pack == selectedPackId &&
            (showMatureEffects || !item.isMature),
      );
    }

    if (selectedCategory == null || selectedCategory!.isEmpty) {
      return base.toList(growable: false);
    }
    return base
        .where((item) => item.category == selectedCategory)
        .toList(growable: false);
  }

  ComicStickerLibraryState copyWith({
    bool? isLoading,
    bool? isLoaded,
    String? errorMessage,
    bool clearError = false,
    List<ComicStickerPackInfo>? packs,
    List<ComicStickerEntry>? builtinItems,
    List<ComicStickerEntry>? customItems,
    List<ComicExternalStickerCategory>? externalCategories,
    Set<String>? favoriteIds,
    List<String>? recentIds,
    String? selectedPackId,
    String? selectedCategory,
    bool clearSelectedCategory = false,
    String? searchQuery,
    bool? showMatureEffects,
    String? customFolderPath,
  }) {
    return ComicStickerLibraryState(
      isLoading: isLoading ?? this.isLoading,
      isLoaded: isLoaded ?? this.isLoaded,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      packs: packs ?? this.packs,
      builtinItems: builtinItems ?? this.builtinItems,
      customItems: customItems ?? this.customItems,
      externalCategories: externalCategories ?? this.externalCategories,
      favoriteIds: favoriteIds ?? this.favoriteIds,
      recentIds: recentIds ?? this.recentIds,
      selectedPackId: selectedPackId ?? this.selectedPackId,
      selectedCategory: clearSelectedCategory
          ? null
          : (selectedCategory ?? this.selectedCategory),
      searchQuery: searchQuery ?? this.searchQuery,
      showMatureEffects: showMatureEffects ?? this.showMatureEffects,
      customFolderPath: customFolderPath ?? this.customFolderPath,
    );
  }
}

/// 漫画贴纸库状态控制器（无 build_runner 依赖，开机即自动异步加载）。
class ComicStickerNotifier extends StateNotifier<ComicStickerLibraryState> {
  ComicStickerNotifier({
    required ComicStickerRepository repository,
    required LocalStorageService storage,
  }) : _repository = repository,
       _storage = storage,
       super(_initialState(storage)) {
    unawaited(load());
  }

  static const int _maxRecentCount = 40;

  final ComicStickerRepository _repository;
  final LocalStorageService _storage;
  Future<void>? _loadFuture;

  /// 并发安全确保内置与自定义贴纸库加载完毕。
  Future<void> ensureLoaded() async {
    if (state.isLoaded) return;
    final inFlight = _loadFuture;
    if (inFlight != null) {
      await inFlight;
      return;
    }
    await load();
  }

  static ComicStickerLibraryState _initialState(LocalStorageService storage) {
    final showMature =
        storage.getSetting<bool>(
          StorageKeys.comicWorkspaceStickerShowMature,
          defaultValue: true,
        ) ??
        true;
    final lastZone =
        storage.getSetting<String>(
          StorageKeys.comicWorkspaceStickerLastZone,
          defaultValue: '01_manga_general',
        ) ??
        '01_manga_general';
    final effectiveZone = (!showMature && lastZone == '03_mature_effects')
        ? '01_manga_general'
        : lastZone;
    return ComicStickerLibraryState(
      selectedPackId: effectiveZone,
      showMatureEffects: showMature,
    );
  }

  /// 加载内置贴纸清单、外部推荐站、用户收藏与自定义目录贴纸。
  Future<void> load({bool forceReload = false}) async {
    if (state.isLoading) {
      await _loadFuture;
      return;
    }
    if (state.isLoaded && !forceReload) return;

    final future = _doLoad();
    _loadFuture = future;
    try {
      await future;
    } finally {
      if (identical(_loadFuture, future)) {
        _loadFuture = null;
      }
    }
  }

  Future<void> _doLoad() async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final builtinFuture = _repository.loadBuiltinStickers();
      final externalFuture = _repository.loadExternalSources();
      final customFuture = _repository.scanCustomStickers();
      final prefsFuture = _repository.loadUserPrefs();
      final customPathFuture = _repository.getCustomStickersPath();

      final builtin = await builtinFuture;
      final externalCats = await externalFuture;
      final custom = await customFuture;
      final prefs = await prefsFuture;
      final customPath = await customPathFuture;

      if (!mounted) return;
      final allPacks = _buildPackList(builtin.packs, custom.length);
      final validPackIds = allPacks
          .where((p) => state.showMatureEffects || !p.isMature)
          .map((p) => p.id)
          .toSet();
      final selectedPack = validPackIds.contains(state.selectedPackId)
          ? state.selectedPackId
          : (validPackIds.isNotEmpty ? validPackIds.first : '01_manga_general');

      state = state.copyWith(
        isLoading: false,
        isLoaded: true,
        packs: allPacks,
        builtinItems: builtin.items,
        customItems: custom,
        externalCategories: externalCats,
        favoriteIds: prefs.favorites.toSet(),
        recentIds: prefs.recent,
        selectedPackId: selectedPack,
        customFolderPath: customPath,
      );
    } catch (e, st) {
      AppLogger.e(
        'Failed to initialize comic sticker library: $e',
        e,
        st,
        'ComicStickerNotifier',
      );
      if (!mounted) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage: '贴纸库加载失败: $e',
      );
    }
  }

  /// 仅重新热扫描 `user-data/comic_stickers/custom/` 目录（不阻塞内置贴纸）。
  Future<void> refreshCustomStickers() async {
    try {
      final custom = await _repository.scanCustomStickers();
      final customPath = await _repository.getCustomStickersPath();
      if (!mounted) return;
      final builtinPacks = state.packs
          .where((p) => p.id != ComicStickerRepository.customPackId)
          .toList(growable: false);
      state = state.copyWith(
        packs: _buildPackList(builtinPacks, custom.length),
        customItems: custom,
        customFolderPath: customPath,
        clearError: true,
      );
    } catch (e, st) {
      AppLogger.e(
        'Failed to refresh custom comic stickers: $e',
        e,
        st,
        'ComicStickerNotifier',
      );
      if (!mounted) return;
      state = state.copyWith(errorMessage: '刷新自定义贴纸失败: $e');
    }
  }

  /// 切换贴纸大分区（记住偏好）。
  void selectPack(String packId) {
    if (state.selectedPackId == packId && state.selectedCategory == null) {
      return;
    }
    state = state.copyWith(
      selectedPackId: packId,
      clearSelectedCategory: true,
    );
    unawaited(_saveSettingSafe(StorageKeys.comicWorkspaceStickerLastZone, packId));
  }

  /// 切换当前分区子分类（或收藏/最近使用）。
  void selectCategory(String? category) {
    if (category == null || category.isEmpty) {
      state = state.copyWith(clearSelectedCategory: true);
    } else {
      state = state.copyWith(selectedCategory: category);
    }
  }

  /// 更新搜索词（支持中/日/英/标签实时过滤）。
  void setSearchQuery(String query) {
    if (state.searchQuery == query) return;
    state = state.copyWith(searchQuery: query);
  }

  /// 切换成人向特效分区显隐开关并持久化。
  Future<void> setShowMatureEffects(bool show) async {
    if (state.showMatureEffects == show) return;
    final nextPack = (!show && state.selectedPackId == '03_mature_effects')
        ? '01_manga_general'
        : state.selectedPackId;
    state = state.copyWith(
      showMatureEffects: show,
      selectedPackId: nextPack,
      clearSelectedCategory: nextPack != state.selectedPackId,
    );
    await _saveSettingSafe(StorageKeys.comicWorkspaceStickerShowMature, show);
    if (nextPack != state.selectedPackId) {
      await _saveSettingSafe(StorageKeys.comicWorkspaceStickerLastZone, nextPack);
    }
  }

  /// 收藏 / 取消收藏单枚贴纸。
  Future<void> toggleFavorite(String stickerId) async {
    final next = Set<String>.from(state.favoriteIds);
    if (!next.add(stickerId)) {
      next.remove(stickerId);
    }
    state = state.copyWith(favoriteIds: next);
    await _persistUserPrefs();
  }

  /// 记录贴纸放置历史（置顶去重，最多保留 40 条）。
  Future<void> recordRecentUse(String stickerId) async {
    final next = <String>[
      stickerId,
      ...state.recentIds.where((id) => id != stickerId),
    ];
    if (next.length > _maxRecentCount) {
      next.removeRange(_maxRecentCount, next.length);
    }
    state = state.copyWith(recentIds: next);
    await _persistUserPrefs();
  }

  /// 从文件选择器导入单张贴纸到自定义目录并立即刷新。
  Future<ComicStickerEntry?> importStickerFile(
    String sourcePath, {
    String? categoryFolder,
  }) async {
    final imported = await _repository.importCustomStickerFile(
      sourcePath,
      categoryFolder: categoryFolder,
    );
    await refreshCustomStickers();
    return imported;
  }

  /// 删除自定义贴纸并同步清理收藏/最近引用。
  Future<bool> deleteCustomSticker(ComicStickerEntry entry) async {
    final ok = await _repository.deleteCustomSticker(entry);
    if (!ok) return false;
    final nextFav = Set<String>.from(state.favoriteIds)..remove(entry.id);
    final nextRecent = state.recentIds
        .where((id) => id != entry.id)
        .toList(growable: false);
    if (mounted) {
      state = state.copyWith(favoriteIds: nextFav, recentIds: nextRecent);
    }
    await _persistUserPrefs();
    await refreshCustomStickers();
    return true;
  }

  /// 在系统资源管理器中一键打开 `user-data/comic_stickers/custom/`。
  Future<void> openCustomFolder() => _repository.openCustomStickersFolder();

  List<ComicStickerPackInfo> _buildPackList(
    List<ComicStickerPackInfo> builtinPacks,
    int customCount,
  ) {
    return <ComicStickerPackInfo>[
      ...builtinPacks,
      ComicStickerPackInfo(
        id: ComicStickerRepository.customPackId,
        nameZh: '自定义导入',
        nameEn: 'Custom Stickers',
        nameJa: 'カスタム素材',
        isMature: false,
        order: 99,
        count: customCount,
      ),
    ];
  }

  Future<void> _persistUserPrefs() async {
    try {
      await _repository.saveUserPrefs(
        ComicStickerUserPrefs(
          favorites: state.favoriteIds.toList(growable: false),
          recent: state.recentIds,
        ),
      );
    } catch (e) {
      AppLogger.w(
        'Failed to save comic sticker user prefs: $e',
        'ComicStickerNotifier',
      );
    }
  }

  Future<void> _saveSettingSafe<T>(String key, T value) async {
    try {
      await _storage.setSetting<T>(key, value);
    } catch (e) {
      AppLogger.w(
        'Failed to persist sticker preference ($key): $e',
        'ComicStickerNotifier',
      );
    }
  }
}

/// 漫画贴纸库主状态 Provider（供 `ComicRightDrawer` 与 `ComicWorkspacePage` 订阅）。
final comicStickerProvider =
    StateNotifierProvider<ComicStickerNotifier, ComicStickerLibraryState>(
      (ref) => ComicStickerNotifier(
        repository: ref.watch(comicStickerRepositoryProvider),
        storage: LocalStorageService(),
      ),
    );
