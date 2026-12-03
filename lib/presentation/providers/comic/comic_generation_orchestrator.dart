import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/app_logger.dart';
import '../../../core/utils/app_support_directory.dart';
import '../../../core/utils/image_save_utils.dart';
import '../../../core/utils/nai_resolution_adapter.dart';
import '../../../data/datasources/remote/nai_image_generation_api_service.dart';
import '../../../data/models/comic/comic_models.dart';
import '../../../data/models/image/image_params.dart';
import '../../../data/models/vibe/vibe_reference.dart';
import '../../../data/repositories/gallery_folder_repository.dart';
import '../image_generation_provider.dart';
import '../local_gallery_provider.dart';
import '../subscription_provider.dart';
import 'comic_workspace_provider.dart';

/// 漫画生图调度状态枚举。
enum ComicGenerationStatus {
  idle,
  runningSingle,
  runningPage,
  waitingCooldown,
  cancelling,
}

/// 当前正在生图的分镜进度快照（支持流式预览与精确目标标识）。
class ComicPanelGenerationProgress {
  const ComicPanelGenerationProgress({
    required this.projectId,
    required this.pageId,
    required this.panelId,
    required this.panelNumber,
    this.currentSample = 1,
    this.totalSamples = 1,
    this.progress = 0.0,
    this.previewBytes,
  });

  final String projectId;
  final String pageId;
  final String panelId;
  final int panelNumber;
  final int currentSample;
  final int totalSamples;
  final double progress;
  final Uint8List? previewBytes;

  ComicPanelGenerationProgress copyWith({
    int? currentSample,
    int? totalSamples,
    double? progress,
    Uint8List? previewBytes,
    bool clearPreview = false,
  }) {
    return ComicPanelGenerationProgress(
      projectId: projectId,
      pageId: pageId,
      panelId: panelId,
      panelNumber: panelNumber,
      currentSample: currentSample ?? this.currentSample,
      totalSamples: totalSamples ?? this.totalSamples,
      progress: progress ?? this.progress,
      previewBytes: clearPreview ? null : (previewBytes ?? this.previewBytes),
    );
  }
}

/// 漫画生图编排器状态。
class ComicGenerationState {
  const ComicGenerationState({
    this.status = ComicGenerationStatus.idle,
    this.activeTask,
    this.queueIndex = 0,
    this.queueTotal = 0,
    this.completedCount = 0,
    this.cooldownRemainingSeconds = 0,
    this.saveCopyToMainGallery = false,
    this.lastError,
  });

  final ComicGenerationStatus status;
  final ComicPanelGenerationProgress? activeTask;
  final int queueIndex;
  final int queueTotal;
  final int completedCount;
  final int cooldownRemainingSeconds;
  final bool saveCopyToMainGallery;
  final String? lastError;

  bool get isRunning => status != ComicGenerationStatus.idle;
  bool get isPageSequence =>
      status == ComicGenerationStatus.runningPage ||
      status == ComicGenerationStatus.waitingCooldown;

  ComicGenerationState copyWith({
    ComicGenerationStatus? status,
    ComicPanelGenerationProgress? activeTask,
    bool clearActiveTask = false,
    int? queueIndex,
    int? queueTotal,
    int? completedCount,
    int? cooldownRemainingSeconds,
    bool? saveCopyToMainGallery,
    String? lastError,
    bool clearLastError = false,
  }) {
    return ComicGenerationState(
      status: status ?? this.status,
      activeTask: clearActiveTask ? null : (activeTask ?? this.activeTask),
      queueIndex: queueIndex ?? this.queueIndex,
      queueTotal: queueTotal ?? this.queueTotal,
      completedCount: completedCount ?? this.completedCount,
      cooldownRemainingSeconds:
          cooldownRemainingSeconds ?? this.cooldownRemainingSeconds,
      saveCopyToMainGallery:
          saveCopyToMainGallery ?? this.saveCopyToMainGallery,
      lastError: clearLastError ? null : (lastError ?? this.lastError),
    );
  }
}

/// 漫画工作台专用生图编排器。
///
/// 关键隔离保证：
/// 1. 直接复用 WOF 的 [ImageGenerationService]（底层共享 `naiImageGenerationApiServiceProvider`），
///    但**绝不读写或污染**主生图页的 `imageGenerationNotifierProvider` 状态；
/// 2. 发起生成前检测主生图是否正在运行，避免并发触发 NAI 429 限流；
/// 3. 提交时锁定不可变目标 `(projectId, pageId, panelId)` 与参数快照，生成期间随意切分镜/切页仍精准回填原格；
/// 4. 每次请求完成后（无论成败）触发 `subscriptionNotifierProvider.notifier.schedulePostBillingRefresh()`；
/// 5. 支持整页依次串行生成（默认 15s 速率间隔）、中途取消保留已出图、及一键「另存一份到 WOF 主画廊」。
class ComicGenerationOrchestrator extends Notifier<ComicGenerationState> {
  static const int _randomSeedUpperBound = 4294967295;
  final Random _random = Random();
  ImageGenerationService? _activeService;
  bool _cancelled = false;

  @override
  ComicGenerationState build() {
    ref.onDispose(() {
      _cancelled = true;
      _activeService?.cancel();
    });
    return const ComicGenerationState();
  }

  void setSaveCopyToMainGallery(bool enabled) {
    state = state.copyWith(saveCopyToMainGallery: enabled);
  }

  void clearError() {
    if (state.lastError != null) {
      state = state.copyWith(clearLastError: true);
    }
  }

  /// 取消当前单格生成或整页队列（已返回并落盘的图片全部保留）。
  void cancel() {
    if (!state.isRunning) return;
    _cancelled = true;
    _activeService?.cancel();
    state = state.copyWith(status: ComicGenerationStatus.cancelling);
  }

  bool _isMainGenerationBusy() {
    try {
      if (ref.exists(imageGenerationNotifierProvider)) {
        return ref.read(imageGenerationNotifierProvider).isGenerating;
      }
    } catch (_) {
      // 独立测试环境可能未挂载主生图 provider
    }
    return false;
  }

  void _triggerPostBillingRefresh() {
    try {
      if (ref.exists(subscriptionNotifierProvider)) {
        ref
            .read(subscriptionNotifierProvider.notifier)
            .schedulePostBillingRefresh();
      }
    } catch (e) {
      AppLogger.w('刷新订阅余额失败: $e', 'ComicGenOrchestrator');
    }
  }

  Future<ImageParams> _hydrateRequestParams(
    String projectId,
    ComicPanelGenConfig config,
  ) async {
    final repo = ref.read(comicProjectRepositoryProvider);

    Uint8List? sourceBytes;
    Uint8List? maskBytes;
    if (config.img2imgEnabled && config.sourceImagePath != null) {
      sourceBytes = await repo.readAssetBytes(
        projectId,
        config.sourceImagePath!,
      );
      if (config.maskImagePath != null) {
        maskBytes = await repo.readAssetBytes(projectId, config.maskImagePath!);
      }
    }

    final vibes = <VibeReference>[];
    for (final entry in config.vibeReferences) {
      if (!entry.reference.enabled) continue;
      if (entry.reference.hasVibeEncoding || entry.rawImagePath == null) {
        vibes.add(entry.reference);
      } else {
        final raw = await repo.readAssetBytes(projectId, entry.rawImagePath!);
        vibes.add(entry.reference.copyWith(rawImageData: raw));
      }
    }

    final preciseRefs = <PreciseReference>[];
    for (final entry in config.preciseReferences) {
      if (!entry.enabled || entry.imagePath.isEmpty) continue;
      final bytes = await repo.readAssetBytes(projectId, entry.imagePath);
      if (bytes != null && bytes.isNotEmpty) {
        preciseRefs.add(entry.toPreciseReference(bytes));
      }
    }

    return config.toRequestImageParams(
      sourceBytes: sourceBytes,
      maskBytes: maskBytes,
      vibeReferencesLoaded: vibes,
      preciseReferencesLoaded: preciseRefs,
    );
  }

  Future<void> _waitCooldown(int seconds) async {
    if (seconds <= 0) return;
    final previousStatus = state.status;
    for (var remaining = seconds; remaining > 0 && !_cancelled; remaining--) {
      state = state.copyWith(
        status: ComicGenerationStatus.waitingCooldown,
        cooldownRemainingSeconds: remaining,
      );
      for (var tick = 0; tick < 2 && !_cancelled; tick++) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
    if (!_cancelled) {
      state = state.copyWith(
        status: previousStatus,
        cooldownRemainingSeconds: 0,
      );
    }
  }

  /// 生成单个指定分镜格（自动按 `config.batchCount` 生成 1..8 张并回填至原分镜格）。
  Future<bool> generatePanel({
    required String projectId,
    required String pageId,
    required String panelId,
    ComicPanelGenConfig? configOverride,
    bool? saveCopyToGallery,
    int interSampleDelaySeconds = 15,
  }) async {
    if (state.isRunning) return false;
    if (_isMainGenerationBusy()) {
      state = state.copyWith(
        lastError: '主生图页正在生成中，请稍候以避免触发 NovelAI 并发限流 (429)',
      );
      return false;
    }

    final ws = ref.read(comicWorkspaceProvider);
    final page = ws.project?.id == projectId
        ? ws.project!.pages.where((p) => p.id == pageId).firstOrNull
        : null;
    final panelIndex =
        page?.panels.indexWhere((p) => p.id == panelId) ?? -1;
    final panel = panelIndex >= 0 ? page!.panels[panelIndex] : null;
    final config = configOverride ?? panel?.genConfig;
    if (config == null) {
      state = state.copyWith(lastError: '未找到目标分镜格配置');
      return false;
    }

    _cancelled = false;
    state = state.copyWith(
      status: ComicGenerationStatus.runningSingle,
      queueIndex: 1,
      queueTotal: 1,
      completedCount: 0,
      cooldownRemainingSeconds: 0,
      clearLastError: true,
    );

    try {
      return await _executeSinglePanelJob(
        projectId: projectId,
        pageId: pageId,
        panelId: panelId,
        panelNumber: panelIndex >= 0 ? panelIndex + 1 : 1,
        config: config,
        saveCopyToGallery: saveCopyToGallery ?? state.saveCopyToMainGallery,
        interSampleDelaySeconds: interSampleDelaySeconds,
      );
    } finally {
      _activeService = null;
      _triggerPostBillingRefresh();
      state = state.copyWith(
        status: ComicGenerationStatus.idle,
        clearActiveTask: true,
        cooldownRemainingSeconds: 0,
      );
    }
  }

  /// 按当前页阅读/图层顺序依次串行生成所有可见且未锁定的分镜格。
  Future<void> generateAllPanelsInActivePage({
    int interPanelDelaySeconds = 15,
    bool onlyEmptyPanels = false,
    bool? saveCopyToGallery,
  }) async {
    if (state.isRunning) return;
    if (_isMainGenerationBusy()) {
      state = state.copyWith(
        lastError: '主生图页正在生成中，请稍候以避免触发 NovelAI 并发限流 (429)',
      );
      return;
    }

    final ws = ref.read(comicWorkspaceProvider);
    final project = ws.project;
    final page = ws.activePage;
    if (project == null || page == null) return;

    final editableLayers = page.layers
        .where((l) => l.visible && !l.locked)
        .map((l) => l.id)
        .toSet();
    final queue = <({ComicPanel panel, int number})>[];
    for (var i = 0; i < page.panels.length; i++) {
      final p = page.panels[i];
      if (!editableLayers.contains(p.layerId)) continue;
      if (onlyEmptyPanels && p.hasImage) continue;
      queue.add((panel: p, number: i + 1));
    }
    if (queue.isEmpty) {
      state = state.copyWith(lastError: '当前页没有可生成的分镜格');
      return;
    }

    _cancelled = false;
    state = state.copyWith(
      status: ComicGenerationStatus.runningPage,
      queueIndex: 0,
      queueTotal: queue.length,
      completedCount: 0,
      cooldownRemainingSeconds: 0,
      clearLastError: true,
    );

    try {
      for (var i = 0; i < queue.length && !_cancelled; i++) {
        final item = queue[i];
        state = state.copyWith(
          status: ComicGenerationStatus.runningPage,
          queueIndex: i + 1,
        );

        // 读取该格最新参数快照（防止排队期间用户刚修改了后面格子的参数）
        final latestPage = ref
            .read(comicWorkspaceProvider)
            .project
            ?.pages
            .where((p) => p.id == page.id)
            .firstOrNull;
        final latestPanel = latestPage?.panels
            .where((p) => p.id == item.panel.id)
            .firstOrNull;
        if (latestPanel == null) continue;

        final ok = await _executeSinglePanelJob(
          projectId: project.id,
          pageId: page.id,
          panelId: latestPanel.id,
          panelNumber: item.number,
          config: latestPanel.genConfig,
          saveCopyToGallery: saveCopyToGallery ?? state.saveCopyToMainGallery,
          interSampleDelaySeconds: interPanelDelaySeconds,
        );
        if (!ok || _cancelled) break;
        state = state.copyWith(completedCount: state.completedCount + 1);
        if (i < queue.length - 1 && !_cancelled) {
          await _waitCooldown(interPanelDelaySeconds);
        }
      }
    } finally {
      _activeService = null;
      _triggerPostBillingRefresh();
      state = state.copyWith(
        status: ComicGenerationStatus.idle,
        clearActiveTask: true,
        cooldownRemainingSeconds: 0,
      );
    }
  }

  Future<bool> _executeSinglePanelJob({
    required String projectId,
    required String pageId,
    required String panelId,
    required int panelNumber,
    required ComicPanelGenConfig config,
    required bool saveCopyToGallery,
    required int interSampleDelaySeconds,
  }) async {
    final repo = ref.read(comicProjectRepositoryProvider);
    final apiService = ref.read(naiImageGenerationApiServiceProvider);
    final service = ImageGenerationService(apiService: apiService);
    _activeService = service;

    final baseParams = await _hydrateRequestParams(projectId, config);
    final count = config.batchCount.clamp(1, 8);

    for (var sample = 0; sample < count && !_cancelled; sample++) {
      final actualSeed = (count > 1 || baseParams.seed < 0)
          ? _random.nextInt(_randomSeedUpperBound)
          : baseParams.seed;
      final requestParams = baseParams.copyWith(
        nSamples: 1,
        seed: actualSeed,
      );

      state = state.copyWith(
        activeTask: ComicPanelGenerationProgress(
          projectId: projectId,
          pageId: pageId,
          panelId: panelId,
          panelNumber: panelNumber,
          currentSample: sample + 1,
          totalSamples: count,
          progress: 0.0,
        ),
      );

      final result = await service.generateSingle(
        requestParams,
        onProgress: (current, total, progress, {previewImage}) {
          if (_cancelled) return;
          final task = state.activeTask;
          if (task != null && task.panelId == panelId) {
            state = state.copyWith(
              activeTask: task.copyWith(
                progress: progress,
                previewBytes: previewImage ?? task.previewBytes,
              ),
            );
          }
        },
      );

      if (result.isCancelled || _cancelled) {
        return false;
      }
      if (!result.isSuccess) {
        state = state.copyWith(
          lastError: result.error ?? '分镜 #$panelNumber 生成失败',
        );
        return false;
      }

      final generated = result.images.first;
      final resolvedSeed =
          await ImageSaveUtils.resolveSeed(
            metadata: generated.metadata,
            bytes: generated.bytes,
          ) ??
          actualSeed;

      // 保留 NAI 原生元数据并确保 PNG 完整性
      final pngBytes = await ImageSaveUtils.rebuildImageBytesWithMetadata(
        imageBytes: generated.bytes,
        params: requestParams,
        actualSeed: resolvedSeed,
        useCoords: requestParams.useCoords,
        preserveExistingNovelAiMetadata: true,
      );
      final encodedSize = NaiResolutionAdapter.readImageSize(pngBytes);
      final imgW = encodedSize?.$1 ?? generated.width;
      final imgH = encodedSize?.$2 ?? generated.height;

      // 落盘到工程私有目录 assets/panels/，不污染主画廊
      final relPath = await repo.savePanelImageBytes(
        projectId,
        pngBytes,
        extension: 'png',
      );

      // 精准回填到提交时的 (projectId, pageId, panelId)
      await ref
          .read(comicWorkspaceProvider.notifier)
          .commitPanelGeneratedImage(
            projectId: projectId,
            pageId: pageId,
            panelId: panelId,
            imagePath: relPath,
            naturalWidth: imgW,
            naturalHeight: imgH,
            seed: resolvedSeed,
          );

      if (saveCopyToGallery) {
        await saveBytesToMainGallery(pngBytes, seed: resolvedSeed);
      }

      if (sample < count - 1 && !_cancelled) {
        await _waitCooldown(interSampleDelaySeconds);
      }
    }

    return !_cancelled;
  }

  /// 将漫画分镜图另存一份到 WOF 主画廊并即时刷新本地图库索引。
  Future<String?> savePanelImageToMainGallery({
    required String projectId,
    required String relativeAssetPath,
    int? seed,
  }) async {
    final repo = ref.read(comicProjectRepositoryProvider);
    final bytes = await repo.readAssetBytes(projectId, relativeAssetPath);
    if (bytes == null || bytes.isEmpty) return null;
    return saveBytesToMainGallery(bytes, seed: seed);
  }

  Future<String?> saveBytesToMainGallery(
    Uint8List pngBytes, {
    int? seed,
  }) async {
    try {
      final rootPath =
          await GalleryFolderRepository.instance.getRootPath() ??
          await getUserAssetPath('images');
      final savedPath = await ImageSaveUtils.saveBytesToGalleryPath(
        rootPath: rootPath,
        bytes: pngBytes,
        seed: seed,
      );
      if (ref.exists(localGalleryNotifierProvider)) {
        await ref
            .read(localGalleryNotifierProvider.notifier)
            .addNewlySavedImages([savedPath]);
      }
      return savedPath;
    } catch (e) {
      AppLogger.w('另存分镜图到 WOF 主画廊失败: $e', 'ComicGenOrchestrator');
      return null;
    }
  }
}

final comicGenerationOrchestratorProvider =
    NotifierProvider<ComicGenerationOrchestrator, ComicGenerationState>(
      ComicGenerationOrchestrator.new,
    );
