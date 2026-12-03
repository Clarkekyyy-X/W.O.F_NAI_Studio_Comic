import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/comic/comic_resolution.dart';
import 'package:nai_launcher/core/comic/comic_templates.dart';
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/data/models/comic/comic_models.dart';
import 'package:nai_launcher/data/services/comic/comic_project_repository.dart';
import 'package:nai_launcher/data/services/comic/comic_sticker_repository.dart';
import 'package:nai_launcher/data/services/comic/comic_template_repository.dart';
import 'package:nai_launcher/presentation/ui/comic/comic_ui.dart'
    hide ComicExternalStickerSource;
import 'package:nai_launcher/presentation/ui/comic/comic_ui.dart' as comic_ui;
import 'package:path/path.dart' as p;

void main() {
  group('内置贴纸资产与元数据完整性 (manifest.json + external_sources.json)', () {
    test('manifest.json 157 枚贴纸可反序列化且 PNG/SVG 物理文件 100% 存在', () async {
      final manifestFile = File('assets/comic_stickers/manifest.json');
      expect(await manifestFile.exists(), isTrue);

      final decoded =
          jsonDecode(await manifestFile.readAsString()) as Map<String, dynamic>;
      final rawPacks = (decoded['packs'] as List).cast<Map<String, dynamic>>();
      final rawItems = (decoded['items'] as List).cast<Map<String, dynamic>>();

      expect(rawPacks.length, 3);
      expect(rawItems.length, 157);
      expect(decoded['total_count'], 157);

      final packs = rawPacks.map(ComicStickerPackInfo.fromJson).toList();
      final packIds = packs.map((e) => e.id).toSet();
      expect(
        packIds,
        containsAll([
          '01_manga_general',
          '02_manga_monochrome',
          '03_mature_effects',
        ]),
      );

      final entries = <ComicStickerEntry>[];
      final seenIds = <String>{};
      var svgVerified = 0;

      for (final raw in rawItems) {
        final entry = ComicStickerEntry.fromBuiltinJson(raw);
        expect(seenIds.add(entry.id), isTrue, reason: '重复贴纸 ID: ${entry.id}');
        expect(packIds.contains(entry.pack), isTrue, reason: '未知分区: ${entry.pack}');
        expect(entry.width, greaterThan(0));
        expect(entry.height, greaterThan(0));

        final pngFile = File(entry.assetPath);
        expect(
          await pngFile.exists(),
          isTrue,
          reason: '缺失贴纸 PNG: ${entry.assetPath}',
        );
        expect(
          await pngFile.length(),
          greaterThan(100),
          reason: '贴纸 PNG 文件异常过小: ${entry.assetPath}',
        );

        if (entry.svgAssetPath != null) {
          final svgFile = File(entry.svgAssetPath!);
          expect(
            await svgFile.exists(),
            isTrue,
            reason: '缺失伴生 SVG: ${entry.svgAssetPath}',
          );
          expect(await svgFile.length(), greaterThan(30));
          svgVerified++;
        }
        entries.add(entry);
      }

      expect(entries.length, 157);
      expect(svgVerified, decoded['svg_count']);
    });

    test('external_sources.json 14 个外部推荐素材站可完整反序列化', () async {
      final file = File('assets/comic_stickers/external_sources.json');
      expect(await file.exists(), isTrue);

      final decoded =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final rawCategories =
          (decoded['categories'] as List).cast<Map<String, dynamic>>();
      expect(rawCategories, isNotEmpty);

      final allSources = <ComicExternalStickerSource>[];
      for (final cat in rawCategories) {
        final catId = cat['id'] as String;
        final catNameZh = cat['name_zh'] as String;
        final sources = (cat['sources'] as List).cast<Map<String, dynamic>>();
        for (final src in sources) {
          final parsed = ComicExternalStickerSource.fromJson(
            src,
            categoryId: catId,
            categoryNameZh: catNameZh,
          );
          expect(parsed.id, isNotEmpty);
          expect(parsed.name, isNotEmpty);
          expect(parsed.url, startsWith('https://'));
          allSources.add(parsed);
        }
      }
      expect(allSources.length, 14);
    });
  });

  group('ComicProjectRepository & ComicTemplateRepository 临时目录全链路', () {
    late Directory tempRoot;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('wof_comic_repo_test_');
    });

    tearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test('ComicProjectRepository 创建、原子保存、读写分镜资产、重加载与删除', () async {
      final repo = ComicProjectRepository(
        rootPathResolver: () async => p.join(tempRoot.path, 'comic_projects'),
      );

      final created = await repo.createProject(
        title: '测试漫画第一话',
        initialLayout: ComicLayoutType.portrait,
        initialTemplateId: 'grid-four',
        readingDirection: ComicReadingDirection.rtl,
      );
      expect(created.pages.length, 1);
      expect(created.pages.first.panels.length, 4);

      final fakePng = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3, 4]);
      final relPath = await repo.savePanelImageBytes(
        created.id,
        fakePng,
        preferredFileName: 'panel_1_test.png',
      );
      expect(relPath, 'assets/panels/panel_1_test.png');

      final readBackBytes = await repo.readAssetBytes(created.id, relPath);
      expect(readBackBytes, equals(fakePng));

      // 修改分镜图路径并再次原子保存
      final firstPage = created.pages.first;
      final updatedPanel = firstPage.panels.first.copyWith(
        imagePath: relPath,
        imageHistoryPaths: [relPath],
      );
      final updatedProject = created.copyWith(
        title: '测试漫画第一话（已修改）',
        pages: [
          firstPage.copyWith(
            panels: [updatedPanel, ...firstPage.panels.skip(1)],
          ),
        ],
        updatedAt: DateTime.now(),
      );
      await repo.saveProject(updatedProject);

      final list = await repo.listProjects();
      expect(list.length, 1);
      expect(list.first.id, created.id);
      expect(list.first.title, '测试漫画第一话（已修改）');

      final loaded = await repo.loadProject(created.id);
      expect(loaded, isNotNull);
      expect(loaded!.title, '测试漫画第一话（已修改）');
      expect(loaded.pages.first.panels.first.imagePath, relPath);

      // 确认没有残留 .tmp 文件
      final projDir = await repo.projectDir(created.id);
      final leftoverTmp = projDir
          .listSync()
          .where((e) => p.basename(e.path).contains('.tmp.'))
          .toList();
      expect(leftoverTmp, isEmpty);

      // 删除并验证清空
      await repo.deleteProject(created.id);
      expect(await repo.loadProject(created.id), isNull);
      expect(await repo.listProjects(), isEmpty);
    });

    test('ComicTemplateRepository 保存、列举、重命名、JSON 导入导出与删除', () async {
      final repo = ComicTemplateRepository(
        rootPathResolver: () async => p.join(tempRoot.path, 'comic_templates'),
      );

      final page = createBlankComicPage(templateId: 'grid-four');
      final customTpl = createTemplateFromPage(
        page,
        name: '我的四格自定义',
        tags: const ['test', '4koma'],
      );
      final saved = await repo.saveCustomTemplate(customTpl);
      expect(saved.custom, isTrue);
      expect(saved.category, ComicTemplateCategory.custom);

      var listed = await repo.listCustomTemplates();
      expect(listed.length, 1);
      expect(listed.first.nameZh, '我的四格自定义');

      final renamed = await repo.renameCustomTemplate(saved.id, '重命名四格');
      expect(renamed, isNotNull);
      expect(renamed!.nameZh, '重命名四格');

      final exportedJson = jsonEncode(renamed.toJson());
      final imported = await repo.importTemplateFromJson(exportedJson);
      expect(imported.id, isNot(renamed.id));

      listed = await repo.listCustomTemplates();
      expect(listed.length, 2);

      await repo.deleteCustomTemplate(saved.id);
      await repo.deleteCustomTemplate(imported.id);
      expect(await repo.listCustomTemplates(), isEmpty);
    });
  });

  group('Widget Smoke Test (深/浅色主题 1440×900 零渲染异常零溢出)', () {
    late List<ComicStickerViewItem> stickerViewItems;
    late List<comic_ui.ComicExternalStickerSource> externalUiSources;

    setUpAll(() {
      final manifest =
          jsonDecode(File('assets/comic_stickers/manifest.json').readAsStringSync())
              as Map<String, dynamic>;
      final rawItems = (manifest['items'] as List).cast<Map<String, dynamic>>();
      stickerViewItems = rawItems.map((raw) {
        final e = ComicStickerEntry.fromBuiltinJson(raw);
        return ComicStickerViewItem(
          id: e.id,
          nameZh: e.nameZh,
          nameEn: e.nameEn,
          section: ComicStickerSection.fromId(e.pack),
          category: e.category,
          categoryLabelZh: e.categoryZh,
          assetPath: e.assetPath,
          isBuiltin: true,
          isSvg: e.isSvg,
          tileable: e.tileable,
          tintable: e.tintable,
          defaultBlendMode: e.blendMode,
          defaultWidth: e.width.toDouble().clamp(120, 320),
          defaultHeight: e.height.toDouble().clamp(120, 320),
          tags: e.tags,
        );
      }).toList();

      final extDecoded = jsonDecode(
        File('assets/comic_stickers/external_sources.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      externalUiSources = [
        for (final cat in (extDecoded['categories'] as List).cast<Map<String, dynamic>>())
          for (final src in (cat['sources'] as List).cast<Map<String, dynamic>>())
            comic_ui.ComicExternalStickerSource(
              id: src['id'] as String,
              name: src['name'] as String,
              url: src['url'] as String,
              descriptionZh: src['description_zh'] as String,
              license: src['license'] as String? ?? 'Free',
              tags: ((src['tags'] as List?) ?? const []).cast<String>(),
            ),
      ];
    });

    Future<void> runSmokeForBrightness(
      WidgetTester tester,
      Brightness brightness,
    ) async {
      final errors = <FlutterErrorDetails>[];
      final oldHandler = FlutterError.onError;
      FlutterError.onError = (details) {
        errors.add(details);
      };

      try {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final now = DateTime.now();
        final page1 = createBlankComicPage(
          templateId: 'grid-four',
          title: '第 1 页',
          order: 0,
        );
        final page2 = createBlankComicPage(
          templateId: 'yonkoma-classic',
          title: '第 2 页',
          order: 1,
        );
        final project = ComicProject(
          id: 'smoke-project',
          title: 'Smoke Test 漫画工程',
          pages: [page1, page2],
          activePageId: page1.id,
          createdAt: now,
          updatedAt: now,
        );
        final firstPanel = page1.panels.first;
        final rec = recommendPanelResolution(
          const Rect.fromLTWH(0, 0, 400, 600),
          model: ImageModels.animeDiffusionV5Full,
        );

        var currentTab = ComicRightDrawerTab.layers;
        late StateSetter setHostState;

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              useMaterial3: true,
              brightness: brightness,
              colorScheme: ColorScheme.fromSeed(
                seedColor: const Color(0xFF005DFF),
                brightness: brightness,
              ),
            ),
            home: StatefulBuilder(
              builder: (context, setState) {
                setHostState = setState;
                return Scaffold(
                  body: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: 420,
                        child: Column(
                          children: [
                            ComicPanelContextBar(
                              data: ComicPanelContextBarData(
                                panels: page1.panels,
                                activePanelId: firstPanel.id,
                                activePanelNumber: 1,
                                recommendation: rec,
                                currentWidth: 832,
                                currentHeight: 1216,
                              ),
                              onSelectPanel: (_) {},
                              onApplyRecommendedResolution: (_, _) {},
                              onAddPanel: () {},
                            ),
                            const Expanded(child: SizedBox()),
                            ComicGenerateBottomBar(
                              data: const ComicGenerateBottomBarData(
                                state: ComicGenerateRunState.ready,
                                activePanelNumber: 1,
                                singlePanelCost: 0,
                                pageQueueCount: 4,
                                pageEstimatedTotalCost: 0,
                              ),
                              onGeneratePanel: () {},
                              onStopPanel: () {},
                              onGenerateAllPage: () {},
                              onStopAllPage: () {},
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: ComicCanvasView(
                          state: ComicCanvasUiState(
                            page: page1,
                            activePanelId: firstPanel.id,
                            pageIndex: 0,
                            pageCount: 2,
                          ),
                          callbacks: const ComicCanvasCallbacks(),
                        ),
                      ),
                      ComicRightDrawer(
                        width: 260,
                        state: ComicRightDrawerState(
                          activeTab: currentTab,
                          project: project,
                          activePage: page1,
                          projectSummaries: [project.toSummary()],
                          activePanelId: firstPanel.id,
                          templates: builtinComicTemplates,
                          stickers: stickerViewItems,
                          externalStickerSources: externalUiSources,
                          captionInset: false,
                        ),
                        callbacks: ComicRightDrawerCallbacks(
                          onTabChanged: (tab) =>
                              setState(() => currentTab = tab),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 100));

        // 依次切换右侧抽屉全部 4 个 Tab 并泵帧检查渲染与溢出
        for (final tab in ComicRightDrawerTab.values) {
          setHostState(() => currentTab = tab);
          await tester.pump(const Duration(milliseconds: 150));
          expect(
            tester.takeException(),
            isNull,
            reason: '主题 $brightness 下切换 Tab $tab 抛出异常',
          );
        }

        expect(
          errors,
          isEmpty,
          reason:
              '主题 $brightness 下捕获到 FlutterError/RenderFlex 溢出:\n'
              '${errors.map((e) => e.exceptionAsString()).join('\n')}',
        );
      } finally {
        FlutterError.onError = oldHandler;
      }
    }

    testWidgets('浅色主题 (1440×900) 四组件 + 四 Tab 切换零异常零溢出', (tester) async {
      await runSmokeForBrightness(tester, Brightness.light);
    });

    testWidgets('深色主题 (1440×900) 四组件 + 四 Tab 切换零异常零溢出', (tester) async {
      await runSmokeForBrightness(tester, Brightness.dark);
    });
  });
}
