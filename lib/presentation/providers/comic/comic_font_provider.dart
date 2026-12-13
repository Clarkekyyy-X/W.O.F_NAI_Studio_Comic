import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/app_logger.dart';
import '../../../data/services/comic/comic_font_repository.dart';
import '../font_provider.dart' show FontConfig, systemFontListProvider;

/// 漫画字体与文字样式预设仓储 Provider。
final comicFontRepositoryProvider = Provider<ComicFontRepository>(
  (ref) => ComicFontRepository(),
);

/// 漫画字库与文字样式预设视图状态。
class ComicFontLibraryState {
  const ComicFontLibraryState({
    this.isLoading = false,
    this.isLoaded = false,
    this.errorMessage,
    this.wofBuiltinFonts = const <ComicFontOption>[],
    this.bundledComicFonts = const <ComicFontOption>[],
    this.customFonts = const <ComicFontOption>[],
    this.systemFonts = const <ComicFontOption>[],
    this.builtinPresets = const <ComicTextStylePreset>[],
    this.customPresets = const <ComicTextStylePreset>[],
    this.selectedGroup,
    this.searchQuery = '',
    this.customFolderPath,
  });

  final bool isLoading;
  final bool isLoaded;
  final String? errorMessage;

  final List<ComicFontOption> wofBuiltinFonts;
  final List<ComicFontOption> bundledComicFonts;
  final List<ComicFontOption> customFonts;
  final List<ComicFontOption> systemFonts;

  final List<ComicTextStylePreset> builtinPresets;
  final List<ComicTextStylePreset> customPresets;

  /// `null` 表示全部字体分组；非空则筛选指定 [ComicFontGroup]。
  final ComicFontGroup? selectedGroup;
  final String searchQuery;
  final String? customFolderPath;

  static final Expando<List<ComicFontOption>> _allFontsCache =
      Expando<List<ComicFontOption>>('comicFontAllFonts');
  static final Expando<List<ComicTextStylePreset>> _allPresetsCache =
      Expando<List<ComicTextStylePreset>>('comicFontAllPresets');

  /// 全量去重后的字体列表（同实例记忆化；优先级：内置漫画/仿Claude 16 族 -> WOF 原生/Google -> 自定义 -> 系统字体）。
  List<ComicFontOption> get allFonts => _allFontsCache[this] ??= _buildAllFonts();

  List<ComicFontOption> _buildAllFonts() {
    final seen = <String>{};
    final out = <ComicFontOption>[];
    void addUnique(Iterable<ComicFontOption> source) {
      for (final item in source) {
        final key = item.family.trim().toLowerCase();
        if (key.isEmpty || !seen.add(key)) continue;
        out.add(item);
      }
    }

    addUnique(bundledComicFonts);
    addUnique(wofBuiltinFonts);
    addUnique(customFonts);
    addUnique(systemFonts);
    return List<ComicFontOption>.unmodifiable(out);
  }

  /// 当前分组 + 搜索词过滤后的字体列表（搜索词非空时自动跨全部分组检索）。
  List<ComicFontOption> get filteredFonts {
    final q = searchQuery.trim();
    final source = allFonts;
    if (q.isNotEmpty) {
      return source.where((f) => f.matchesQuery(q)).toList(growable: false);
    }
    if (selectedGroup == null) return source;
    return source
        .where((f) => f.group == selectedGroup)
        .toList(growable: false);
  }

  /// 按分组聚合统计各分组可用字体数量。
  Map<ComicFontGroup, int> get groupCounts {
    final counts = <ComicFontGroup, int>{
      for (final g in ComicFontGroup.values) g: 0,
    };
    for (final font in allFonts) {
      counts[font.group] = (counts[font.group] ?? 0) + 1;
    }
    return counts;
  }

  /// 全部一键文字样式预设（同实例记忆化；用户自定义置顶 + 16 套内置预设）。
  List<ComicTextStylePreset> get allPresets => _allPresetsCache[this] ??=
      List<ComicTextStylePreset>.unmodifiable(<ComicTextStylePreset>[
        ...customPresets,
        ...builtinPresets,
      ]);

  ComicFontOption? findByFamily(String family) {
    final target = family.trim().toLowerCase();
    for (final item in allFonts) {
      if (item.family.trim().toLowerCase() == target) return item;
    }
    return null;
  }

  ComicTextStylePreset? findPresetById(String id) {
    for (final p in customPresets) {
      if (p.id == id) return p;
    }
    for (final p in builtinPresets) {
      if (p.id == id) return p;
    }
    return null;
  }

  ComicFontLibraryState copyWith({
    bool? isLoading,
    bool? isLoaded,
    String? errorMessage,
    bool clearError = false,
    List<ComicFontOption>? wofBuiltinFonts,
    List<ComicFontOption>? bundledComicFonts,
    List<ComicFontOption>? customFonts,
    List<ComicFontOption>? systemFonts,
    List<ComicTextStylePreset>? builtinPresets,
    List<ComicTextStylePreset>? customPresets,
    ComicFontGroup? selectedGroup,
    bool clearSelectedGroup = false,
    String? searchQuery,
    String? customFolderPath,
  }) {
    return ComicFontLibraryState(
      isLoading: isLoading ?? this.isLoading,
      isLoaded: isLoaded ?? this.isLoaded,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      wofBuiltinFonts: wofBuiltinFonts ?? this.wofBuiltinFonts,
      bundledComicFonts: bundledComicFonts ?? this.bundledComicFonts,
      customFonts: customFonts ?? this.customFonts,
      systemFonts: systemFonts ?? this.systemFonts,
      builtinPresets: builtinPresets ?? this.builtinPresets,
      customPresets: customPresets ?? this.customPresets,
      selectedGroup: clearSelectedGroup
          ? null
          : (selectedGroup ?? this.selectedGroup),
      searchQuery: searchQuery ?? this.searchQuery,
      customFolderPath: customFolderPath ?? this.customFolderPath,
    );
  }
}

/// 漫画字库与文字样式预设控制器（零 `build_runner` 依赖）。
class ComicFontNotifier extends StateNotifier<ComicFontLibraryState> {
  ComicFontNotifier({
    required ComicFontRepository repository,
    required Ref ref,
  }) : _repository = repository,
       _ref = ref,
       super(
         ComicFontLibraryState(
           wofBuiltinFonts: repository.loadWofBuiltinAndGoogleFonts(),
         ),
       ) {
    // 监听 WOF 既有系统字体异步列表，加载完毕自动合并。
    _systemFontSub = _ref.listen<AsyncValue<List<FontConfig>>>(
      systemFontListProvider,
      (_, next) {
        next.whenData(_applySystemFonts);
      },
      fireImmediately: true,
    );
    unawaited(load());
  }

  final ComicFontRepository _repository;
  final Ref _ref;
  ProviderSubscription<AsyncValue<List<FontConfig>>>? _systemFontSub;
  Future<void>? _loadFuture;

  /// 并发安全确保漫画字库与自定义字体已加载注册完毕。
  Future<void> ensureLoaded() async {
    if (state.isLoaded) return;
    final inFlight = _loadFuture;
    if (inFlight != null) {
      await inFlight;
      return;
    }
    await load();
  }

  @override
  void dispose() {
    _systemFontSub?.close();
    super.dispose();
  }

  void _applySystemFonts(List<FontConfig> configs) {
    if (!mounted) return;
    final options = configs
        .map(
          (fc) => ComicFontOption(
            id: 'system:${fc.fontFamily}',
            family: fc.fontFamily,
            displayNameZh: fc.displayName,
            displayNameEn: fc.fontFamily,
            group: ComicFontGroup.system,
            sampleText: '${fc.displayName} Aa 123',
            recommendedScaleX: 1.0,
            supportsVertical: true,
            isGoogleFont: false,
          ),
        )
        .toList(growable: false);
    state = state.copyWith(systemFonts: options);
  }

  /// 初始化加载内置 16 族字体、16 套预设、用户自定义字体（动态注册）与自定义样式预设。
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
      final bundledFuture = _repository.loadBundledComicFonts();
      final customFontsFuture = _repository.scanAndRegisterCustomFonts();
      final builtinPresetsFuture = _repository.loadBuiltinTextPresets();
      final customPresetsFuture = _repository.loadCustomTextPresets();
      final customDirFuture = _repository.getCustomFontsPath();

      final bundled = await bundledFuture;
      final customFonts = await customFontsFuture;
      final builtinPresets = await builtinPresetsFuture;
      final customPresets = await customPresetsFuture;
      final customDir = await customDirFuture;

      if (!mounted) return;
      state = state.copyWith(
        isLoading: false,
        isLoaded: true,
        wofBuiltinFonts: _repository.loadWofBuiltinAndGoogleFonts(),
        bundledComicFonts: bundled,
        customFonts: customFonts,
        builtinPresets: builtinPresets,
        customPresets: customPresets,
        customFolderPath: customDir,
      );
    } catch (e, st) {
      AppLogger.e(
        'Failed to initialize comic font library: $e',
        e,
        st,
        'ComicFontNotifier',
      );
      if (!mounted) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage: '漫画字库加载失败: $e',
      );
    }
  }

  /// 热刷新 `user-data/comic_fonts/` 下的自定义 `.ttf/.otf` 字体并注册到 Flutter 引擎。
  Future<void> refreshCustomFonts() async {
    try {
      final customFonts = await _repository.scanAndRegisterCustomFonts();
      final customDir = await _repository.getCustomFontsPath();
      if (!mounted) return;
      state = state.copyWith(
        customFonts: customFonts,
        customFolderPath: customDir,
        clearError: true,
      );
    } catch (e, st) {
      AppLogger.e(
        'Failed to refresh custom comic fonts: $e',
        e,
        st,
        'ComicFontNotifier',
      );
      if (!mounted) return;
      state = state.copyWith(errorMessage: '刷新自定义字体失败: $e');
    }
  }

  /// 切换字体分组筛选（传 `null` 显示全部）。
  void selectGroup(ComicFontGroup? group) {
    if (group == null) {
      state = state.copyWith(clearSelectedGroup: true);
    } else {
      state = state.copyWith(selectedGroup: group);
    }
  }

  /// 更新搜索词（跨全部分组模糊匹配）。
  void setSearchQuery(String query) {
    if (state.searchQuery == query) return;
    state = state.copyWith(searchQuery: query);
  }

  /// 导入外部 `.ttf`/`.otf` 字体并立即注册可用。
  Future<ComicFontOption?> importFontFile(String sourceFilePath) async {
    final imported = await _repository.importCustomFontFile(sourceFilePath);
    await refreshCustomFonts();
    return imported;
  }

  /// 删除自定义字体文件并同步列表。
  Future<bool> deleteCustomFont(ComicFontOption option) async {
    final ok = await _repository.deleteCustomFont(option);
    if (ok) {
      await refreshCustomFonts();
    }
    return ok;
  }

  /// 在系统资源管理器一键打开 `user-data/comic_fonts/`。
  Future<void> openCustomFontsFolder() => _repository.openCustomFontsFolder();

  /// 保存或更新用户自定义文字样式预设（原子落盘至 `custom_text_presets.json`）。
  Future<ComicTextStylePreset> saveCustomPreset(
    ComicTextStylePreset preset,
  ) async {
    final effectiveId = preset.id.trim().isEmpty
        ? 'custom_preset_${DateTime.now().millisecondsSinceEpoch}'
        : preset.id.trim();
    final normalized = preset.copyWith(
      id: effectiveId,
      isBuiltin: false,
      category: preset.category.isEmpty ? 'custom' : preset.category,
    );
    final next = <ComicTextStylePreset>[
      normalized,
      ...state.customPresets.where((p) => p.id != normalized.id),
    ];
    state = state.copyWith(customPresets: next, clearError: true);
    await _repository.saveCustomTextPresets(next);
    return normalized;
  }

  /// 删除用户自定义文字样式预设（内置 16 套不可删除）。
  Future<bool> deleteCustomPreset(String presetId) async {
    final before = state.customPresets.length;
    final next = state.customPresets
        .where((p) => p.id != presetId)
        .toList(growable: false);
    if (next.length == before) return false;
    state = state.copyWith(customPresets: next, clearError: true);
    await _repository.saveCustomTextPresets(next);
    return true;
  }
}

/// 漫画字库与一键样式预设主 Provider（供 `ComicCanvasView` / `ComicRightDrawer` / `ComicWorkspacePage` 订阅）。
final comicFontProvider =
    StateNotifierProvider<ComicFontNotifier, ComicFontLibraryState>(
      (ref) => ComicFontNotifier(
        repository: ref.watch(comicFontRepositoryProvider),
        ref: ref,
      ),
    );
