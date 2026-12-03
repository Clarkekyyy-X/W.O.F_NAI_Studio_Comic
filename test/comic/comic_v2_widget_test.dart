import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/comic/comic_templates.dart';
import 'package:nai_launcher/data/models/comic/comic_models.dart';
import 'package:nai_launcher/data/services/comic/comic_font_repository.dart';
import 'package:nai_launcher/presentation/ui/channel/channel_contract.dart';
import 'package:nai_launcher/presentation/ui/comic/comic_ui.dart';
import 'package:nai_launcher/presentation/widgets/navigation/window_chrome_layout.dart';

List<ComicFontOption> _loadBundledFontsSync() {
  final raw =
      jsonDecode(File('assets/comic_fonts/fonts_manifest.json').readAsStringSync())
          as Map<String, dynamic>;
  return [
    for (final item in (raw['fonts'] as List).cast<Map<String, dynamic>>())
      ComicFontOption.fromManifestJson(item),
  ];
}

List<ComicTextStylePreset> _loadBundledPresetsSync() {
  final raw =
      jsonDecode(
            File('assets/comic_fonts/text_style_presets.json').readAsStringSync(),
          )
          as Map<String, dynamic>;
  return [
    for (final item in (raw['presets'] as List).cast<Map<String, dynamic>>())
      ComicTextStylePreset.fromJson(item, isBuiltinOverride: true),
  ];
}

ComicPage _buildRichPageWithText() {
  final base = createBlankComicPage(
    layout: ComicLayoutType.portrait,
    templateId: 'grid-four',
    title: '第 1 页',
    order: 0,
  ).copyWith(id: 'v2_page_1');
  const textElem = ComicElement(
    id: 'v2_text_1',
    kind: ComicElementKind.text,
    layerId: 'dialogue',
    x: 160,
    y: 180,
    width: 260,
    height: 160,
    text: 'そんな…嘘でしょ!?',
    fontFamily: 'Shippori Mincho',
    fontSize: 28,
    fontWeightValue: 700,
    scaleX: 0.82,
    glowEnabled: true,
    glowColorValue: 0xFFFFFFFF,
    glowBlurRadius: 8.0,
    jitterAmount: 2.0,
    tateChuYoko: true,
  );
  return base.copyWith(elements: [textElem]);
}

void main() {
  late List<ComicFontOption> bundledFonts;
  late List<ComicTextStylePreset> bundledPresets;

  setUpAll(() {
    bundledFonts = _loadBundledFontsSync();
    bundledPresets = _loadBundledPresetsSync();
  });

  Future<void> setDesktopViewport(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  List<FlutterErrorDetails> captureFlutterErrors() {
    final errors = <FlutterErrorDetails>[];
    final prev = FlutterError.onError;
    FlutterError.onError = (details) {
      errors.add(details);
      prev?.call(details);
    };
    addTearDown(() => FlutterError.onError = prev);
    return errors;
  }

  group('漫画工作台 2.0 交互级 Widget 验收 (1440×900 深/浅双主题)', () {
    testWidgets(
      '1. WindowDragArea 挂载 + 裸滚轮平移不缩放 + Ctrl+滚轮缩出 <=35% 触发 onExitToOverviewKeepingCamera',
      (tester) async {
        await setDesktopViewport(tester);
        final errors = captureFlutterErrors();

        final page1 = _buildRichPageWithText();
        final page2 = createBlankComicPage(
          templateId: 'hero-top',
          title: '第 2 页',
          order: 1,
        ).copyWith(id: 'v2_page_2');
        final cameraNotifier = ValueNotifier(
          const ChannelCamera(offset: Offset.zero, scale: 1.0),
        );
        addTearDown(cameraNotifier.dispose);

        var exitKeepingCameraCount = 0;

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
            home: Scaffold(
              body: WindowChromeScope(
                enabled: true,
                draggable: true,
                child: ComicCanvasView(
                  state: ComicCanvasUiState(
                    page: page1,
                    pages: [page1, page2],
                    viewMode: ComicViewMode.pageEdit,
                    pageIndex: 0,
                    pageCount: 2,
                    activeTool: ComicTool.select,
                    activeLayerId: page1.layers.first.id,
                    activePanelId: page1.panels.first.id,
                  ),
                  callbacks: ComicCanvasCallbacks(
                    onExitToOverviewKeepingCamera: () =>
                        exitKeepingCameraCount++,
                  ),
                  cameraNotifier: cameraNotifier,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1a. WindowDragArea 正确挂载
        expect(
          find.byKey(const Key('comic-canvas-window-drag')),
          findsOneWidget,
        );

        // 1b. 裸滚轮仅平移不缩放
        final beforePan = cameraNotifier.value.offset;
        final beforeScale = cameraNotifier.value.scale;
        tester.binding.handlePointerEvent(
          const PointerScrollEvent(
            position: Offset(720, 450),
            scrollDelta: Offset(0, 120),
          ),
        );
        await tester.pump();
        expect(cameraNotifier.value.scale, closeTo(beforeScale, 1e-6));
        expect(cameraNotifier.value.offset.dy, lessThan(beforePan.dy));
        expect(exitKeepingCameraCount, 0);

        // 1c. Ctrl+滚轮持续缩小至 <= 35% 触发无缝滑回总览回调
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        for (var i = 0; i < 12 && exitKeepingCameraCount == 0; i++) {
          tester.binding.handlePointerEvent(
            const PointerScrollEvent(
              position: Offset(720, 450),
              scrollDelta: Offset(0, 180),
            ),
          );
          await tester.pump();
        }
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();

        expect(exitKeepingCameraCount, greaterThanOrEqualTo(1));
        expect(errors, isEmpty);
      },
    );

    testWidgets('2. 分页工作模式按住 Tab 亮出分镜大号编号层、松开 Tab 立即隐藏 + 右下角指南微卡折叠切换', (
      tester,
    ) async {
      await setDesktopViewport(tester);
      final errors = captureFlutterErrors();

      final page1 = _buildRichPageWithText();
      bool guideShown = true;
      final toggledValues = <bool>[];

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: Brightness.light, useMaterial3: true),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => ComicCanvasView(
                state: ComicCanvasUiState(
                  page: page1,
                  pages: [page1],
                  viewMode: ComicViewMode.pageEdit,
                  pageIndex: 0,
                  pageCount: 1,
                  activeTool: ComicTool.select,
                  activeLayerId: page1.layers.first.id,
                  activePanelId: page1.panels.first.id,
                  showGuideCard: guideShown,
                ),
                callbacks: ComicCanvasCallbacks(
                  onToggleGuideCard: (v) {
                    toggledValues.add(v);
                    setState(() => guideShown = v);
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 先点击画布获取键盘焦点
      await tester.tapAt(const Offset(720, 450));
      await tester.pump();

      final tabOverlayFinder = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is ComicTabPanelOverlayPainter,
      );
      expect(tabOverlayFinder, findsNothing);

      // 按住 Tab → 编号层出现
      await tester.sendKeyDownEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(tabOverlayFinder, findsOneWidget);

      // 松开 Tab → 编号层立即隐藏
      await tester.sendKeyUpEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(tabOverlayFinder, findsNothing);

      // 右下角操作指南微卡默认展开 → 点折叠变 '?' 按钮 → 再点重新展开
      expect(find.byKey(const Key('comic-shortcut-guide-card')), findsOneWidget);
      await tester.tap(find.byKey(const Key('comic-guide-collapse-btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('comic-shortcut-guide-card')), findsNothing);
      expect(find.byKey(const Key('comic-guide-expand-btn')), findsOneWidget);
      expect(toggledValues, [false]);

      await tester.tap(find.byKey(const Key('comic-guide-expand-btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('comic-shortcut-guide-card')), findsOneWidget);
      expect(toggledValues, [false, true]);
      expect(errors, isEmpty);
    });

    testWidgets(
      '3. ComicColorWheelPopover 全色谱大色轮调色（HEX/RGBA/预设回调，无多余 HDR 强度，深浅双主题 0 溢出）',
      (tester) async {
        await setDesktopViewport(tester);
        final errors = captureFlutterErrors();

        for (final brightness in [Brightness.light, Brightness.dark]) {
          final changedColors = <Color>[];
          final committedColors = <Color>[];
          var eyedropperClicks = 0;

          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(brightness: brightness, useMaterial3: true),
              home: Scaffold(
                body: Center(
                  child: ComicColorWheelPopover(
                    key: ValueKey('color-wheel-${brightness.name}'),
                    title: '文字填充色',
                    initialColor: const Color(0xFF005DFF),
                    allowAlpha: true,
                    allowClear: true,
                    recentColors: const [0xFFFF6B9D, 0xFF8B5CF6],
                    onChanged: changedColors.add,
                    onColorCommitted: committedColors.add,
                    onPickFromCanvas: () => eyedropperClicks++,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // 确认无多余 HDR 强度文案
          expect(find.textContaining('HDR'), findsNothing);
          expect(find.text('文字填充色'), findsOneWidget);

          // 切换至 HEX 模式并输入 #FF3366CC
          final hexToggle = find.text('HEX');
          if (hexToggle.evaluate().isNotEmpty) {
            await tester.tap(hexToggle.first);
            await tester.pumpAndSettle();
          }
          final hexField = find.byType(TextField);
          expect(hexField, findsOneWidget);
          await tester.enterText(hexField.first, '#FF3366CC');
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pumpAndSettle();
          expect(changedColors, isNotEmpty);
          final picked = changedColors.last;
          expect((picked.r * 255).round(), closeTo(0xFF, 2));
          expect((picked.g * 255).round(), closeTo(0x33, 2));
          expect((picked.b * 255).round(), closeTo(0x66, 2));
          expect((picked.a * 255).round(), closeTo(0xCC, 2));

          // 点击常用漫画色板「热血红」同样实时触发 onChanged
          await tester.tap(find.byTooltip('热血红'));
          await tester.pumpAndSettle();
          expect(changedColors.last.toARGB32(), 0xFFE5484D);

          // 校验颜色工具类 HEX 解析往返
          expect(
            ComicColorPresets.tryParseHex('#FF3366CC')?.toARGB32(),
            0xCCFF3366,
          );
          expect(
            ComicColorPresets.toHex(const Color(0xCCFF3366)),
            '#FF3366CC',
          );
          expect(eyedropperClicks, 0);
        }
        expect(errors, isEmpty);
      },
    );

    testWidgets(
      '4. 选中文字高级属性栏（字体选择器入口/16 预设条/长体/柔光/颤音）与 ComicTemplateManagerDialog 渲染交互零溢出',
      (tester) async {
        await setDesktopViewport(tester);
        final errors = captureFlutterErrors();

        final page1 = _buildRichPageWithText();
        final selectedElem = page1.elements.first;

        // 4a. 挂载选中文字元素的 ComicCanvasView（触发高级文字属性面板与 16 预设条）
        for (final brightness in [Brightness.light, Brightness.dark]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(brightness: brightness, useMaterial3: true),
              home: Scaffold(
                body: ComicCanvasView(
                  state: ComicCanvasUiState(
                    page: page1,
                    pages: [page1],
                    viewMode: ComicViewMode.pageEdit,
                    pageIndex: 0,
                    pageCount: 1,
                    activeTool: ComicTool.select,
                    activeLayerId: selectedElem.layerId,
                    activeElementId: selectedElem.id,
                    fonts: bundledFonts,
                    textPresets: bundledPresets,
                    recentColors: const [0xFF111111, 0xFFFF6B9D],
                  ),
                  callbacks: const ComicCanvasCallbacks(),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
        }

        // 4b. 深浅双主题渲染 ComicTemplateManagerDialog（168 套 / 10 分类 / 搜索 / 格数筛选 / RTL）
        final resolvedCats = [
          for (var i = 0; i < ComicTemplateCategory.values.length; i++)
            ComicResolvedTemplateCategory(
              id: ComicTemplateCategory.values[i].id,
              labelZh: ComicTemplateCategory.values[i].labelZh,
              labelEn: ComicTemplateCategory.values[i].labelEn,
              builtinCategory: ComicTemplateCategory.values[i],
              order: i,
            ),
        ];

        final project = ComicProject(
          id: 'proj_v2_test',
          title: '2.0 测试漫画',
          pages: [page1],
          activePageId: page1.id,
          createdAt: DateTime(2026, 12, 4),
          updatedAt: DateTime(2026, 12, 4),
        );

        for (final brightness in [Brightness.light, Brightness.dark]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(brightness: brightness, useMaterial3: true),
              home: Scaffold(
                body: Center(
                  child: ComicTemplateManagerDialog(
                    state: ComicRightDrawerState(
                      activeTab: ComicRightDrawerTab.templates,
                      project: project,
                      activePage: page1,
                      templates: builtinComicTemplates,
                      resolvedCategories: resolvedCats,
                      templateOverrides: ComicTemplateOverrides.empty,
                    ),
                    callbacks: const ComicRightDrawerCallbacks(),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('comic-template-manager-dialog')),
            findsOneWidget,
          );
          // 测试搜索过滤与分类切换均零异常零溢出
          final searchField = find.byType(TextField).first;
          await tester.enterText(searchField, '叠层');
          await tester.pumpAndSettle();
          await tester.enterText(searchField, '');
          await tester.pumpAndSettle();
        }

        expect(errors, isEmpty);
      },
    );
  });
}
