import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/comic/comic_overview_layout.dart';
import 'package:nai_launcher/core/comic/comic_templates.dart';
import 'package:nai_launcher/data/models/comic/comic_models.dart';
import 'package:nai_launcher/presentation/ui/channel/channel_contract.dart';
import 'package:nai_launcher/presentation/ui/channel/channel_layer.dart';
import 'package:nai_launcher/presentation/ui/comic/comic_ui.dart';

List<ComicPage> _build12Pages() {
  return [
    for (var i = 0; i < 12; i++)
      createBlankComicPage(
        layout: ComicLayoutType.portrait,
        templateId: i == 0 ? 'hero-top' : 'grid-four',
        title: '第 ${i + 1} 页',
        order: i,
      ).copyWith(id: 'overview_page_${i + 1}'),
  ];
}

/// 在 1440×900 桌面视口挂载可交互的 `ComicCanvasView`（支持状态切换、深浅主题与视觉通道开关）。
class _OverviewTestHarness extends StatefulWidget {
  const _OverviewTestHarness({
    required this.pages,
    required this.brightness,
    required this.channelBackdropActive,
    required this.cameraNotifier,
    this.initialViewMode = ComicViewMode.overview,
    this.onEnterPageEditMode,
    this.onExitToOverviewMode,
    this.onMovePageOnOverviewCanvas,
    this.onReorderPageFromOverview,
    this.onOpenChannelSettings,
  });

  final List<ComicPage> pages;
  final Brightness brightness;
  final bool channelBackdropActive;
  final ValueNotifier<ChannelCamera> cameraNotifier;
  final ComicViewMode initialViewMode;
  final ValueChanged<String>? onEnterPageEditMode;
  final VoidCallback? onExitToOverviewMode;
  final void Function(String pageId, Offset worldPosition)?
  onMovePageOnOverviewCanvas;
  final void Function(String pageId, int targetIndex)?
  onReorderPageFromOverview;
  final void Function(BuildContext anchorContext)? onOpenChannelSettings;

  @override
  State<_OverviewTestHarness> createState() => _OverviewTestHarnessState();
}

class _OverviewTestHarnessState extends State<_OverviewTestHarness> {
  late ComicViewMode _viewMode = widget.initialViewMode;
  late int _activePageIndex = 0;
  int _overviewColumns = comicOverviewDefaultColumns;

  @override
  Widget build(BuildContext context) {
    final activePage = widget.pages[_activePageIndex];
    final state = ComicCanvasUiState(
      page: activePage,
      pages: widget.pages,
      viewMode: _viewMode,
      overviewColumns: _overviewColumns,
      channelBackdropActive: widget.channelBackdropActive,
      activeChannelLabel: widget.channelBackdropActive ? '水淹废都' : null,
      pageIndex: _activePageIndex,
      pageCount: widget.pages.length,
      activeTool: ComicTool.select,
      activeLayerId: activePage.layers.first.id,
      activePanelId: activePage.panels.firstOrNull?.id,
    );

    final callbacks = ComicCanvasCallbacks(
      onEnterPageEditMode: (pageId) {
        widget.onEnterPageEditMode?.call(pageId);
        final idx = widget.pages.indexWhere((p) => p.id == pageId);
        setState(() {
          if (idx >= 0) _activePageIndex = idx;
          _viewMode = ComicViewMode.pageEdit;
        });
      },
      onExitToOverviewMode: () {
        widget.onExitToOverviewMode?.call();
        setState(() => _viewMode = ComicViewMode.overview);
      },
      onOverviewColumnsChanged: (cols) =>
          setState(() => _overviewColumns = cols),
      onMovePageOnOverviewCanvas: widget.onMovePageOnOverviewCanvas,
      onReorderPageFromOverview: widget.onReorderPageFromOverview,
      onOpenChannelSettings: widget.onOpenChannelSettings,
    );

    return MaterialApp(
      theme: ThemeData(brightness: widget.brightness, useMaterial3: true),
      home: Scaffold(
        body: ChannelHostBackdropScope(
          active: widget.channelBackdropActive,
          child: ComicCanvasView(
            state: state,
            callbacks: callbacks,
            cameraNotifier: widget.cameraNotifier,
          ),
        ),
      ),
    );
  }
}

Offset _worldToViewport(ChannelCamera cam, Offset world) =>
    world * cam.scale + cam.offset;

void main() {
  Future<void> setDesktopViewport(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  group('ComicCanvasView 无限画布多页总览深度交互测试 (1440×900)', () {
    testWidgets(
      '1. 单击页卡 (<100ms 抬起) 精确触发 onEnterPageEditMode，280ms 缩放动画全程 0 异常 0 溢出（浅色 + 视觉通道开启）',
      (tester) async {
        await setDesktopViewport(tester);
        final pages = _build12Pages();
        final layout = computeComicOverviewLayout(pages);
        final cameraNotifier = ValueNotifier(
          const ChannelCamera(offset: Offset.zero, scale: 1.0),
        );
        addTearDown(cameraNotifier.dispose);

        final enteredPages = <String>[];
        final errors = <FlutterErrorDetails>[];
        final prevOnError = FlutterError.onError;
        FlutterError.onError = (details) {
          errors.add(details);
          prevOnError?.call(details);
        };
        addTearDown(() => FlutterError.onError = prevOnError);

        await tester.pumpWidget(
          _OverviewTestHarness(
            pages: pages,
            brightness: Brightness.light,
            channelBackdropActive: true,
            cameraNotifier: cameraNotifier,
            onEnterPageEditMode: enteredPages.add,
          ),
        );
        await tester.pumpAndSettle();

        final initialCam = cameraNotifier.value;
        final targetSlot = layout.slots[1]; // 第 2 页
        final tapPos = _worldToViewport(initialCam, targetSlot.rect.center);

        final gesture = await tester.startGesture(
          tapPos,
          kind: PointerDeviceKind.mouse,
          buttons: kPrimaryMouseButton,
        );
        await tester.pump(const Duration(milliseconds: 60));
        await gesture.up();
        await tester.pump();

        expect(enteredPages, [targetSlot.pageId]);

        // 驱动 280ms 缩放动画全程逐帧演进并确认相机已放大聚焦
        await tester.pump(const Duration(milliseconds: 140));
        await tester.pumpAndSettle();

        expect(cameraNotifier.value.scale, greaterThan(initialCam.scale));
        expect(find.byKey(const Key('comic-exit-to-overview-btn')), findsOneWidget);
        expect(errors, isEmpty);
      },
    );

    testWidgets(
      '2. 长按红线 (>=320ms 原地松手) 绝对不触发 onEnterPageEditMode（深色 + 视觉通道关闭）',
      (tester) async {
        await setDesktopViewport(tester);
        final pages = _build12Pages();
        final layout = computeComicOverviewLayout(pages);
        final cameraNotifier = ValueNotifier(
          const ChannelCamera(offset: Offset.zero, scale: 1.0),
        );
        addTearDown(cameraNotifier.dispose);

        final enteredPages = <String>[];

        await tester.pumpWidget(
          _OverviewTestHarness(
            pages: pages,
            brightness: Brightness.dark,
            channelBackdropActive: false,
            cameraNotifier: cameraNotifier,
            onEnterPageEditMode: enteredPages.add,
          ),
        );
        await tester.pumpAndSettle();

        final cam = cameraNotifier.value;
        final slot0 = layout.slots[0];
        final pressPos = _worldToViewport(cam, slot0.rect.center);

        final gesture = await tester.startGesture(
          pressPos,
          kind: PointerDeviceKind.mouse,
          buttons: kPrimaryMouseButton,
        );
        // 持续按住超过 240ms 长按阈值（340ms）后原地抬起
        await tester.pump(const Duration(milliseconds: 340));
        await gesture.up();
        await tester.pumpAndSettle();

        expect(
          enteredPages,
          isEmpty,
          reason: '长按满 240ms 后无论是否移动，松手绝对不能误触发单击进入分页工作模式',
        );
        expect(find.byKey(const Key('comic-exit-to-overview-btn')), findsNothing);
      },
    );

    testWidgets(
      '3. 长按拖拽自由定位 (>=320ms 后拖向空白区域松手) 触发 onMovePageOnOverviewCanvas 且不进单页',
      (tester) async {
        await setDesktopViewport(tester);
        final pages = _build12Pages();
        final layout = computeComicOverviewLayout(pages);
        final cameraNotifier = ValueNotifier(
          const ChannelCamera(offset: Offset.zero, scale: 1.0),
        );
        addTearDown(cameraNotifier.dispose);

        final enteredPages = <String>[];
        final movedEvents = <(String, Offset)>[];
        final reorderedEvents = <(String, int)>[];

        await tester.pumpWidget(
          _OverviewTestHarness(
            pages: pages,
            brightness: Brightness.dark,
            channelBackdropActive: true,
            cameraNotifier: cameraNotifier,
            onEnterPageEditMode: enteredPages.add,
            onMovePageOnOverviewCanvas: (id, pos) => movedEvents.add((id, pos)),
            onReorderPageFromOverview: (id, idx) =>
                reorderedEvents.add((id, idx)),
          ),
        );
        await tester.pumpAndSettle();

        final cam = cameraNotifier.value;
        final slot0 = layout.slots[0];
        final startPos = _worldToViewport(cam, slot0.rect.center);
        // 拖到视口底部远离第 1 排且低于第 2 排的空白区域
        final farFreeViewportPos = Offset(startPos.dx + 120, 820);

        final gesture = await tester.startGesture(
          startPos,
          kind: PointerDeviceKind.mouse,
          buttons: kPrimaryMouseButton,
        );
        await tester.pump(const Duration(milliseconds: 340));
        await gesture.moveTo(farFreeViewportPos);
        await tester.pump(const Duration(milliseconds: 16));
        await gesture.up();
        await tester.pumpAndSettle();

        expect(enteredPages, isEmpty);
        expect(reorderedEvents, isEmpty);
        expect(movedEvents.length, 1);
        expect(movedEvents.first.$1, slot0.pageId);
        expect(movedEvents.first.$2.dy, greaterThan(slot0.rect.top + 500));
      },
    );

    testWidgets(
      '4. 长按拖拽排序 (>=320ms 后拖到另一页位置松手) 触发 onReorderPageFromOverview 且不进单页',
      (tester) async {
        await setDesktopViewport(tester);
        final pages = _build12Pages();
        final layout = computeComicOverviewLayout(pages);
        final cameraNotifier = ValueNotifier(
          const ChannelCamera(offset: Offset.zero, scale: 1.0),
        );
        addTearDown(cameraNotifier.dispose);

        final enteredPages = <String>[];
        final movedEvents = <(String, Offset)>[];
        final reorderedEvents = <(String, int)>[];

        await tester.pumpWidget(
          _OverviewTestHarness(
            pages: pages,
            brightness: Brightness.light,
            channelBackdropActive: false,
            cameraNotifier: cameraNotifier,
            onEnterPageEditMode: enteredPages.add,
            onMovePageOnOverviewCanvas: (id, pos) => movedEvents.add((id, pos)),
            onReorderPageFromOverview: (id, idx) =>
                reorderedEvents.add((id, idx)),
          ),
        );
        await tester.pumpAndSettle();

        final cam = cameraNotifier.value;
        final slot0 = layout.slots[0];
        final slot2 = layout.slots[2]; // 第 3 页
        final startPos = _worldToViewport(cam, slot0.rect.center);
        // 拖至第 3 页右半区
        final targetPos = _worldToViewport(
          cam,
          Offset(slot2.rect.right - 80, slot2.rect.center.dy),
        );

        final gesture = await tester.startGesture(
          startPos,
          kind: PointerDeviceKind.mouse,
          buttons: kPrimaryMouseButton,
        );
        await tester.pump(const Duration(milliseconds: 340));
        await gesture.moveTo(targetPos);
        await tester.pump(const Duration(milliseconds: 16));
        await gesture.up();
        await tester.pumpAndSettle();

        expect(enteredPages, isEmpty);
        expect(movedEvents, isEmpty);
        expect(reorderedEvents.length, 1);
        expect(reorderedEvents.first.$1, slot0.pageId);
        expect(reorderedEvents.first.$2, 2);
      },
    );

    testWidgets(
      '5. 分页模式返回总览、视觉通道入口按钮与平移/滚轮缩放 cameraNotifier 实时联动',
      (tester) async {
        await setDesktopViewport(tester);
        final pages = _build12Pages();
        final cameraNotifier = ValueNotifier(
          const ChannelCamera(offset: Offset.zero, scale: 1.0),
        );
        addTearDown(cameraNotifier.dispose);

        var exitCount = 0;
        var channelBtnClicks = 0;

        await tester.pumpWidget(
          _OverviewTestHarness(
            pages: pages,
            brightness: Brightness.dark,
            channelBackdropActive: true,
            initialViewMode: ComicViewMode.pageEdit,
            cameraNotifier: cameraNotifier,
            onExitToOverviewMode: () => exitCount++,
            onOpenChannelSettings: (_) => channelBtnClicks++,
          ),
        );
        await tester.pumpAndSettle();

        // 5a. 点击分页底栏「视觉通道」入口按钮
        final channelBtn = find.byKey(const Key('comic-channel-settings-btn'));
        expect(channelBtn, findsOneWidget);
        await tester.tap(channelBtn);
        await tester.pump();
        expect(channelBtnClicks, 1);

        // 5b. 点击分页顶栏「← 全部页面」返回总览，校验相机缩回并触发回调
        final editScale = cameraNotifier.value.scale;
        final exitBtn = find.byKey(const Key('comic-exit-to-overview-btn'));
        expect(exitBtn, findsOneWidget);
        await tester.tap(exitBtn);
        await tester.pumpAndSettle();
        expect(exitCount, 1);
        expect(cameraNotifier.value.scale, lessThan(editScale));

        // 5c. 总览模式同样具备「视觉通道」快捷入口按钮
        await tester.tap(find.byKey(const Key('comic-channel-settings-btn')));
        await tester.pump();
        expect(channelBtnClicks, 2);

        // 5d. 总览空白处左键拖动平移无限画布 → cameraNotifier.offset 实时联动
        final beforePan = cameraNotifier.value.offset;
        final panGesture = await tester.startGesture(
          const Offset(1320, 760),
          kind: PointerDeviceKind.mouse,
          buttons: kPrimaryMouseButton,
        );
        await panGesture.moveBy(const Offset(-180, -90));
        await tester.pump();
        await panGesture.up();
        await tester.pump();

        expect(
          (cameraNotifier.value.offset.dx - beforePan.dx),
          closeTo(-180.0, 2.0),
        );
        expect(
          (cameraNotifier.value.offset.dy - beforePan.dy),
          closeTo(-90.0, 2.0),
        );

        // 5e. 2.0 对齐 WOF：裸滚轮平移不缩放，Ctrl+滚轮定点缩放 → cameraNotifier 实时联动
        final beforeWheelPan = cameraNotifier.value.offset;
        final beforeWheelScale = cameraNotifier.value.scale;
        const bareScrollEvent = PointerScrollEvent(
          position: Offset(720, 450),
          scrollDelta: Offset(0, 120),
        );
        tester.binding.handlePointerEvent(bareScrollEvent);
        await tester.pump();
        expect(cameraNotifier.value.scale, closeTo(beforeWheelScale, 1e-6));
        expect(cameraNotifier.value.offset.dy, lessThan(beforeWheelPan.dy));

        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        const ctrlScrollEvent = PointerScrollEvent(
          position: Offset(720, 450),
          scrollDelta: Offset(0, -180),
        );
        tester.binding.handlePointerEvent(ctrlScrollEvent);
        await tester.pump();
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(cameraNotifier.value.scale, greaterThan(beforeWheelScale));
      },
    );
  });
}
