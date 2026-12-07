import 'dart:io';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/comic/comic_models.dart';
import 'package:nai_launcher/data/services/comic/comic_export_service.dart';
import 'package:nai_launcher/data/services/comic/comic_project_repository.dart';
import 'package:nai_launcher/data/services/comic/comic_template_repository.dart';
import 'package:nai_launcher/presentation/providers/comic/comic_workspace_provider.dart';
import 'package:nai_launcher/presentation/wiring/comic/comic_image_cache.dart';

Future<ui.Image> _createTestImage(int width, int height, ui.Color color) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(
    recorder,
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
  );
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = color,
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  picture.dispose();
  return image;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('1. 模型层 identical O(1) 相等短路', () {
    test('大型多页 ComicProject 重复自比对 O(1) 短路且结构变更准确返回 false', () {
      final densePoints = List<ui.Offset>.generate(
        200,
        (i) => ui.Offset(i * 3.0, (i % 7) * 5.0),
      );
      final pages = List<ComicPage>.generate(10, (idx) {
        final now = DateTime(2026, 12, 8);
        return ComicPage(
          id: 'p_$idx',
          title: '第 ${idx + 1} 页',
          order: idx,
          layers: ComicLayer.defaultLayers(),
          panels: [
            ComicPanel(
              id: 'panel_${idx}_1',
              points: const [
                ui.Offset(20, 20),
                ui.Offset(400, 20),
                ui.Offset(400, 600),
                ui.Offset(20, 600),
              ],
              genConfig: ComicPanelGenConfig(
                promptPillJson: {
                  'text': '1girl, comic panel $idx, dramatic lighting',
                  'instances': const [],
                },
              ),
            ),
          ],
          strokes: [
            ComicStroke(
              id: 'stroke_$idx',
              layerId: 'drawing',
              points: densePoints,
            ),
          ],
          createdAt: now,
          updatedAt: now,
        );
      });
      final project = ComicProject(
        id: 'proj_heavy',
        title: '重型多页性能测试工程',
        pages: pages,
        activePageId: pages.first.id,
        createdAt: DateTime(2026, 12, 8),
        updatedAt: DateTime(2026, 12, 8),
      );

      final sw = Stopwatch()..start();
      var allEqual = true;
      for (var i = 0; i < 20000; i++) {
        if (!(project == project && pages.first == pages.first)) {
          allEqual = false;
          break;
        }
      }
      sw.stop();

      expect(allEqual, isTrue);
      // 2 万次自比对在 O(1) identical 短路下应极速完成（远低于 100ms）
      expect(sw.elapsedMilliseconds, lessThan(100));

      final mutated = project.copyWith(title: '已修改标题');
      expect(mutated == project, isFalse);
    });
  });

  group('2. ComicProjectRepository 内存索引缓存与零冗余读盘', () {
    late Directory tempDir;
    late ComicProjectRepository repo;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('comic_perf_repo_');
      repo = ComicProjectRepository(
        rootPathResolver: () async => '${tempDir.path}/projects',
      );
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('连续 5 次 saveProject 仅命中 0~1 次 index.json 磁盘读取，且冷重启可读回完整数据', () async {
      final created = await repo.createProject(title: '持久化性能测试');
      final readsAfterCreate = repo.debugIndexReadCount;

      var current = created;
      for (var i = 0; i < 5; i++) {
        current = current.copyWith(
          title: '持久化性能测试 v${i + 1}',
          updatedAt: DateTime.now().add(Duration(seconds: i + 1)),
        );
        final summaries = await repo.saveProject(current);
        expect(summaries, isNotEmpty);
        expect(summaries.first.title, '持久化性能测试 v${i + 1}');
      }

      // 连续 5 次保存不再重复读取 index.json
      expect(repo.debugIndexReadCount, equals(readsAfterCreate));
      expect(repo.debugProjectSaveCount, equals(6));

      // 用全新 Repository 冷读取验证落盘 JSON 完全合法完整
      final coldRepo = ComicProjectRepository(
        rootPathResolver: () async => '${tempDir.path}/projects',
      );
      final reloaded = await coldRepo.loadProject(created.id);
      expect(reloaded, isNotNull);
      expect(reloaded!.title, '持久化性能测试 v5');
      expect(reloaded.pages.length, created.pages.length);
    });
  });

  group('3. ComicWorkspaceNotifier 拖拽临时态 / Undo 事务合并 / 防抖落盘 / 切片隔离', () {
    late Directory tempDir;
    late ComicProjectRepository projectRepo;
    late ComicTemplateRepository templateRepo;
    late ProviderContainer container;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('comic_perf_ws_');
      projectRepo = ComicProjectRepository(
        rootPathResolver: () async => '${tempDir.path}/projects',
      );
      templateRepo = ComicTemplateRepository(
        rootPathResolver: () async => '${tempDir.path}/templates',
      );
      container = ProviderContainer(
        overrides: [
          comicProjectRepositoryProvider.overrideWithValue(projectRepo),
          comicTemplateRepositoryProvider.overrideWithValue(templateRepo),
        ],
      );
      await container.read(comicWorkspaceProvider.notifier).initialize();
    });

    tearDown(() async {
      container.dispose();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('60 帧高频拖拽期间 0 磁盘写入 & 0 Undo 膨胀，松手归并单步 Undo；空拖拽不入栈', () {
      final notifier = container.read(comicWorkspaceProvider.notifier);
      final initialSaves = projectRepo.debugProjectSaveCount;
      final page = container.read(comicWorkspaceProvider).activePage!;
      final panel = page.panels.first;

      // 空拖拽（未移动直接松手）不产生 Undo 快照
      notifier.beginPageDrag();
      notifier.commitPageDrag();
      expect(notifier.undoHistoryLength, 0);

      // 60 帧连续拖拽
      notifier.beginPageDrag();
      for (var frame = 1; frame <= 60; frame++) {
        final shifted = panel.copyWith(
          points: [
            for (final pt in panel.points)
              ui.Offset(pt.dx + frame, pt.dy + frame * 0.5),
          ],
        );
        notifier.updateEphemeralPage(
          page.copyWith(
            panels: [
              shifted,
              ...page.panels.skip(1),
            ],
          ),
        );
      }

      // 拖拽期间零磁盘写入、零 Undo 栈写入
      expect(projectRepo.debugProjectSaveCount, equals(initialSaves));
      expect(notifier.undoHistoryLength, 0);

      // 松手后恰好产生 1 条 Undo 快照
      notifier.commitPageDrag();
      expect(notifier.undoHistoryLength, 1);

      // 单次 Undo 完整还原起始坐标
      notifier.undo();
      final restoredPanel =
          container.read(comicWorkspaceProvider).activePage!.panels.first;
      expect(restoredPanel.points, equals(panel.points));
    });

    test('连续图层透明度与元素属性滑块 30 次微调自动合并为单条 Undo，且 800ms 防抖仅触发 1 次落盘', () async {
      final notifier = container.read(comicWorkspaceProvider.notifier);
      final bubble = notifier.addSpeechBubble(
        ComicSpeechBubblePreset.speech,
        text: '测试气泡',
      );
      expect(bubble, isNotNull);
      await notifier.saveNow();

      final savesBefore = projectRepo.debugProjectSaveCount;
      final undoBefore = notifier.undoHistoryLength;
      final layerId =
          container.read(comicWorkspaceProvider).activePage!.layers.first.id;

      // 连续拖动图层透明度滑块 30 次
      for (var i = 1; i <= 30; i++) {
        notifier.setLayerOpacity(layerId, 1.0 - i * 0.02);
      }
      expect(notifier.undoHistoryLength, equals(undoBefore + 1));

      // 紧接着连续微调气泡字号 20 次（不同 coalesceKey 单独合并为 1 条）
      for (var i = 1; i <= 20; i++) {
        notifier.updateElement(
          bubble!.id,
          (el) => el.copyWith(fontSize: 20.0 + i),
        );
      }
      expect(notifier.undoHistoryLength, equals(undoBefore + 2));

      // 防抖窗口内尚未落盘
      expect(projectRepo.debugProjectSaveCount, equals(savesBefore));

      // 等待防抖落盘完成：50 次连续编辑仅合并为 1 次磁盘写入
      await Future<void>.delayed(
        ComicWorkspaceNotifier.autoSaveDelay + const Duration(milliseconds: 350),
      );
      expect(projectRepo.debugProjectSaveCount, equals(savesBefore + 1));

      // 两次 Undo 即可分别回到字号改动前与透明度改动前
      notifier.undo();
      final afterFirstUndo = container
          .read(comicWorkspaceProvider)
          .activePage!
          .elements
          .firstWhere((e) => e.id == bubble!.id);
      expect(afterFirstUndo.fontSize, isNot(40.0));

      notifier.undo();
      final afterSecondUndo = container
          .read(comicWorkspaceProvider)
          .activePage!
          .layers
          .firstWhere((l) => l.id == layerId);
      expect(afterSecondUndo.opacity, closeTo(1.0, 1e-6));
    });

    test('派生切片 Provider 隔离：拖拽元素与自动保存不触发分镜参数切片或模板目录切片通知', () async {
      final notifier = container.read(comicWorkspaceProvider.notifier);
      final bubble = notifier.addSpeechBubble(
        ComicSpeechBubblePreset.speech,
        text: '切片隔离',
      )!;
      final firstPanelId =
          container.read(comicWorkspaceProvider).activePage!.panels.first.id;
      notifier.selectPanel(firstPanelId);
      await notifier.saveNow();

      var selectedPanelNotifications = 0;
      var templateCatalogNotifications = 0;
      var saveStatusNotifications = 0;

      final subPanel = container.listen(
        comicSelectedPanelProvider,
        (_, _) => selectedPanelNotifications++,
      );
      final subTpl = container.listen(
        comicTemplateCatalogSliceProvider,
        (_, _) => templateCatalogNotifications++,
      );
      final subSave = container.listen(
        comicSaveStatusSliceProvider,
        (_, _) => saveStatusNotifications++,
      );

      // 移动气泡（脏态翻转）并等待一拍后再落盘
      notifier.updateElement(bubble.id, (el) => el.copyWith(x: el.x + 25));
      expect(container.read(comicSaveStatusSliceProvider).isDirty, isTrue);
      await notifier.saveNow();
      expect(container.read(comicSaveStatusSliceProvider).isDirty, isFalse);

      // 选中分镜未变、模板目录未变 → 0 通知！
      expect(selectedPanelNotifications, 0);
      expect(templateCatalogNotifications, 0);
      // 保存态切片应准确收到脏态与落盘变化通知
      expect(saveStatusNotifications, greaterThanOrEqualTo(2));

      // 状态记忆化验证：同实例多次读取返回相同列表引用
      final ws = container.read(comicWorkspaceProvider);
      expect(identical(ws.allTemplates, ws.allTemplates), isTrue);
      expect(identical(ws.resolvedCategories, ws.resolvedCategories), isTrue);

      subPanel.close();
      subTpl.close();
      subSave.close();
    });

    test('[P0 回归] saveNow 写入期间的尾随编辑在 openProject 切换工程前必须落盘不丢失', () async {
      final notifier = container.read(comicWorkspaceProvider.notifier);
      final projectAId = container.read(comicWorkspaceProvider).project!.id;
      await notifier.createProject(title: '工程 B');
      final projectBId = container.read(comicWorkspaceProvider).project!.id;

      await notifier.openProject(projectAId);
      notifier.addSpeechBubble(ComicSpeechBubblePreset.speech, text: '先写入气泡');
      // 发起保存但不等待，模拟落盘途中又发生尾随编辑，随即切换至工程 B
      final inFlightSave = notifier.saveNow();
      notifier.addSpeechBubble(ComicSpeechBubblePreset.speech, text: '尾随气泡绝不丢失');
      await notifier.openProject(projectBId);
      await inFlightSave;

      expect(container.read(comicWorkspaceProvider).project!.id, projectBId);

      // 冷读磁盘验证工程 A 完整包含尾随编辑
      final coldRepo = ComicProjectRepository(
        rootPathResolver: () async => '${tempDir.path}/projects',
      );
      final reloadedA = await coldRepo.loadProject(projectAId);
      expect(reloadedA, isNotNull);
      final texts = reloadedA!.pages.first.elements.map((e) => e.text).toList();
      expect(texts, containsAll(['先写入气泡', '尾随气泡绝不丢失']));
    });

    test('[P1 回归] 跨页同名图层透明度与离散翻转操作不得跨页/跨动作错误合并 Undo', () {
      final notifier = container.read(comicWorkspaceProvider.notifier);
      final page1Id = container.read(comicWorkspaceProvider).activePage!.id;
      notifier.addPage();
      final page2Id = container.read(comicWorkspaceProvider).activePage!.id;
      notifier.selectPage(page1Id);

      final undoStart = notifier.undoHistoryLength;
      // 450ms 窗口内：第 1 页调 panels 层透明度 -> 立即切第 2 页调同名 panels 层透明度
      notifier.setLayerOpacity('panels', 0.6);
      notifier.selectPage(page2Id);
      notifier.setLayerOpacity('panels', 0.4);
      expect(notifier.undoHistoryLength, equals(undoStart + 2));

      // 单次 Undo 仅回滚第 2 页，第 1 页保持 0.6
      notifier.undo();
      final pages = container.read(comicWorkspaceProvider).project!.pages;
      final p1Opacity = pages
          .firstWhere((p) => p.id == page1Id)
          .layers
          .firstWhere((l) => l.id == 'panels')
          .opacity;
      final p2Opacity = pages
          .firstWhere((p) => p.id == page2Id)
          .layers
          .firstWhere((l) => l.id == 'panels')
          .opacity;
      expect(p1Opacity, closeTo(0.6, 1e-6));
      expect(p2Opacity, closeTo(1.0, 1e-6));

      // 连续两次离散操作（coalesceUndo: false，如水平翻转+垂直翻转）应独立入栈
      final bubble = notifier.addSpeechBubble(
        ComicSpeechBubblePreset.speech,
        text: '翻转测试',
      )!;
      final beforeFlips = notifier.undoHistoryLength;
      notifier.updateElement(
        bubble.id,
        (el) => el.copyWith(flipX: true),
        coalesceUndo: false,
      );
      notifier.updateElement(
        bubble.id,
        (el) => el.copyWith(flipY: true),
        coalesceUndo: false,
      );
      expect(notifier.undoHistoryLength, equals(beforeFlips + 2));
    });
  });

  group('2b. [P1 回归] 后台 Isolate 保存与 deleteProject 并发竞态防复活', () {
    test('重工程并发 saveProject 与 deleteProject 后目录与索引均不复活', () async {
      final tempDir = await Directory.systemTemp.createTemp('comic_perf_race_');
      try {
        final repo = ComicProjectRepository(
          rootPathResolver: () async => '${tempDir.path}/projects',
        );
        final created = await repo.createProject(title: '待删重工程');
        final now = DateTime.now();
        // 构造复杂度 >= 24 以走 Isolate.run 路径
        final heavyPages = List<ComicPage>.generate(
          4,
          (idx) => ComicPage(
            id: 'hp_$idx',
            title: '第 ${idx + 1} 页',
            order: idx,
            layers: ComicLayer.defaultLayers(),
            panels: List<ComicPanel>.generate(
              4,
              (j) => ComicPanel(
                id: 'hp_${idx}_$j',
                points: const [
                  ui.Offset(10, 10),
                  ui.Offset(100, 10),
                  ui.Offset(100, 100),
                  ui.Offset(10, 100),
                ],
              ),
            ),
            createdAt: now,
            updatedAt: now,
          ),
        );
        final heavy = created.copyWith(pages: heavyPages, updatedAt: now);

        // 并发发起重保存与删除
        final saveFuture = repo.saveProject(heavy);
        final deleteFuture = repo.deleteProject(heavy.id);
        await Future.wait([saveFuture, deleteFuture]);

        final projectDir = Directory('${tempDir.path}/projects/${heavy.id}');
        expect(await projectDir.exists(), isFalse);
        final summaries = await repo.listProjects(forceRefresh: true);
        expect(summaries.any((s) => s.id == heavy.id), isFalse);
      } finally {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    });
  });

  group('4. ComicDecodedImageCache 稳定快照引用、版本号与微任务合批', () {
    test('无变更重复读取返回 identical 快照，同 tick 批量入库合批为单次 onUpdated 通知', () async {
      final tempDir = await Directory.systemTemp.createTemp('comic_perf_img_');
      final repo = ComicProjectRepository(
        rootPathResolver: () async => '${tempDir.path}/projects',
      );
      var notifyCount = 0;
      final cache = ComicDecodedImageCache(
        projectRepository: repo,
        onUpdated: () => notifyCount++,
      );

      final empty1 = cache.snapshot;
      final empty2 = cache.snapshot;
      expect(identical(empty1, empty2), isTrue);
      expect(cache.revision, 0);

      // 预先构造 5 张测试纹理并在同一同步 tick 写入
      final imgs = <ui.Image>[];
      for (var i = 0; i < 5; i++) {
        imgs.add(await _createTestImage(4, 4, ui.Color(0xFF102030 + i)));
      }
      for (var i = 0; i < 5; i++) {
        cache.putDecodedForTesting('panel_$i.png', imgs[i]);
      }

      // 5 次写入后 revision == 5，且快照稳定
      expect(cache.revision, 5);
      final snapA = cache.snapshot;
      final snapB = cache.snapshot;
      expect(identical(snapA, snapB), isTrue);
      expect(snapA.length, 5);

      // 等待微任务冲刷：5 次入库应合批为恰好 1 次 onUpdated 通知
      await Future<void>.delayed(Duration.zero);
      expect(notifyCount, 1);
      expect(cache.revisionListenable.value, 5);

      // 淘汰单项后 revision 递增且快照引用更新
      cache.evict('panel_0.png');
      expect(cache.revision, 6);
      expect(identical(snapA, cache.snapshot), isFalse);
      expect(cache.snapshot.length, 4);

      cache.dispose();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });
  });

  group('5. ComicExportService 单次 Picture 跨页拆分与整本 ZIP 导出', () {
    test('双页 spreadPortrait 单次绘制拆出 2 张合法 PNG 且整本 ZIP 产出 3 页图像', () async {
      final tempDir = await Directory.systemTemp.createTemp('comic_perf_exp_');
      final repo = ComicProjectRepository(
        rootPathResolver: () async => '${tempDir.path}/projects',
      );
      final exportService = ComicExportService(
        projectRepository: repo,
        userStickerRootResolver: () async => '${tempDir.path}/stickers',
      );

      final now = DateTime(2026, 12, 8);
      final spreadPage = ComicPage(
        id: 'spread_1',
        title: '跨页 1',
        layout: ComicLayoutType.spreadPortrait,
        width: 320,
        height: 200,
        order: 0,
        splitSpreadOnExport: true,
        layers: ComicLayer.defaultLayers(),
        panels: [
          const ComicPanel(
            id: 'sp_p1',
            points: [
              ui.Offset(10, 10),
              ui.Offset(150, 10),
              ui.Offset(150, 190),
              ui.Offset(10, 190),
            ],
          ),
          const ComicPanel(
            id: 'sp_p2',
            points: [
              ui.Offset(170, 10),
              ui.Offset(310, 10),
              ui.Offset(310, 190),
              ui.Offset(170, 190),
            ],
          ),
        ],
        createdAt: now,
        updatedAt: now,
      );
      final singlePage = ComicPage(
        id: 'single_2',
        title: '单页 2',
        layout: ComicLayoutType.portrait,
        width: 160,
        height: 200,
        order: 1,
        layers: ComicLayer.defaultLayers(),
        panels: const [
          ComicPanel(
            id: 'sg_p1',
            points: [
              ui.Offset(10, 10),
              ui.Offset(150, 10),
              ui.Offset(150, 190),
              ui.Offset(10, 190),
            ],
          ),
        ],
        createdAt: now,
        updatedAt: now,
      );
      final project = ComicProject(
        id: 'proj_exp',
        title: '导出测试',
        pages: [spreadPage, singlePage],
        activePageId: spreadPage.id,
        createdAt: now,
        updatedAt: now,
      );

      final splitPngs = await exportService.exportPageSplitPngs(
        project.id,
        spreadPage,
      );
      expect(splitPngs.length, 2);
      for (final png in splitPngs) {
        // PNG 魔数 89 50 4E 47
        expect(png.length, greaterThan(32));
        expect(png.sublist(0, 4), equals([0x89, 0x50, 0x4E, 0x47]));
      }

      var progressCalls = 0;
      final zipBytes = await exportService.exportProjectImagesZip(
        project,
        onProgress: (done, total) {
          progressCalls++;
          expect(total, 2);
        },
      );
      expect(progressCalls, 2);
      final archive = ZipDecoder().decodeBytes(zipBytes);
      expect(
        archive.files.map((f) => f.name).toList(),
        equals(['001.png', '002.png', '003.png']),
      );

      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });
  });
}
