import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/comic/comic_page_render_engine.dart';
import 'package:nai_launcher/core/comic/comic_templates.dart';
import 'package:nai_launcher/data/models/comic/comic_models.dart';
import 'package:nai_launcher/presentation/ui/channel/channel_contract.dart';
import 'package:nai_launcher/presentation/ui/comic/comic_ui.dart';

Future<ui.Image> _makeSolidImage(int width, int height, Color color) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = color,
  );
  final pic = recorder.endRecording();
  final img = await pic.toImage(width, height);
  pic.dispose();
  return img;
}

ComicPage _buildBenchmarkPage({String id = 'perf_page_1', int order = 0}) {
  final base = createBlankComicPage(
    layout: ComicLayoutType.portrait,
    templateId: 'grid-four',
    title: '第 ${order + 1} 页',
    order: order,
  ).copyWith(id: id);

  const bubble = ComicElement(
    id: 'perf_bubble_1',
    kind: ComicElementKind.bubble,
    layerId: 'dialogue',
    x: 240,
    y: 260,
    width: 300,
    height: 180,
    text: 'そんな…嘘でしょ!?',
    fontFamily: 'Shippori Mincho',
    fontSize: 28,
    fontWeightValue: 700,
    writingMode: ComicWritingMode.verticalRl,
    scaleX: 0.85,
    glowEnabled: true,
    glowColorValue: 0xFFFFFFFF,
    glowBlurRadius: 8.0,
    jitterAmount: 2.0,
    tateChuYoko: true,
    bubble: SpeechBubbleSpec(
      preset: ComicSpeechBubblePreset.speech,
      strokeWidth: 2.4,
    ),
  );
  return base.copyWith(elements: [bubble]);
}

void main() {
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

  group('漫画工作台渲染性能优化与基准验收', () {
    tearDown(() {
      ComicPageRenderEngine.clearTextRenderCache();
      ComicPagePainter.clearRenderCaches();
    });

    test('1. ComicPagePainter.shouldRepaint 零假阳性：新 Map.unmodifiable 包装与 revision 快路径', () async {
      final page = _buildBenchmarkPage();
      final img1 = await _makeSolidImage(64, 64, const Color(0xFF336699));
      final img2 = await _makeSolidImage(64, 64, const Color(0xFF993366));
      addTearDown(() {
        img1.dispose();
        img2.dispose();
      });

      final mapA = Map<String, ui.Image>.unmodifiable({'p1.png': img1});
      final mapB = Map<String, ui.Image>.unmodifiable({'p1.png': img1});
      final mapC = Map<String, ui.Image>.unmodifiable({'p1.png': img2});

      final painterA = ComicPagePainter(page: page, decodedImages: mapA);
      final painterB = ComicPagePainter(page: page, decodedImages: mapB);
      final painterC = ComicPagePainter(page: page, decodedImages: mapC);

      // 不同 Map 实例但键与 ui.Image 指针完全相同 → 绝不误触发重绘
      expect(painterB.shouldRepaint(painterA), isFalse);
      // 图片指针真正变化 → 精准触发重绘
      expect(painterC.shouldRepaint(painterA), isTrue);

      // O(1) revision 快路径验证
      final rev1 = ComicPagePainter(
        page: page,
        decodedImages: mapA,
        decodedImagesRevision: 7,
      );
      final rev1Dup = ComicPagePainter(
        page: page,
        decodedImages: mapB,
        decodedImagesRevision: 7,
      );
      final rev2 = ComicPagePainter(
        page: page,
        decodedImages: mapC,
        decodedImagesRevision: 8,
      );
      expect(rev1Dup.shouldRepaint(rev1), isFalse);
      expect(rev2.shouldRepaint(rev1), isTrue);
    });

    test('2. ComicPageRenderEngine.paintComicText 有界 Picture 缓存：拖拽位移 100% 命中零重排版', () {
      ComicPageRenderEngine.clearTextRenderCache();
      ComicPageRenderEngine.resetDebugMetrics();

      final element = _buildBenchmarkPage().elements.first;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);

      // 连续 10 帧绘制同样式重特效竖排白晕颤音字（每次移动不同坐标位置）
      for (var i = 0; i < 10; i++) {
        ComicPageRenderEngine.paintComicText(
          canvas,
          element,
          Rect.fromLTWH(20.0 + i * 15.0, 30.0 + i * 7.0, 220.0, 140.0),
          drawBackground: true,
        );
      }
      final pic = recorder.endRecording();
      pic.dispose();

      expect(ComicPageRenderEngine.debugTextCacheMisses, 1);
      expect(ComicPageRenderEngine.debugTextCacheHits, 9);
      expect(ComicPageRenderEngine.debugTextCacheSize, 1);
    });

    testWidgets(
      '3. 平移与 Ctrl+滚轮缩放：Layer 0 静态页 0 次重绘（纯 GPU Transform）+ 外层工具栏 0 次重建',
      (tester) async {
        await setDesktopViewport(tester);
        final errors = captureFlutterErrors();
        final page = _buildBenchmarkPage();
        final cameraNotifier = ValueNotifier(
          const ChannelCamera(offset: Offset.zero, scale: 1.0),
        );
        addTearDown(cameraNotifier.dispose);

        var staticPagePaints = 0;
        var chromeBuilds = 0;

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
            home: Scaffold(
              body: ComicCanvasView(
                state: ComicCanvasUiState(
                  page: page,
                  pages: [page],
                  viewMode: ComicViewMode.pageEdit,
                  activeTool: ComicTool.select,
                  activeLayerId: page.layers.first.id,
                  activePanelId: page.panels.first.id,
                ),
                callbacks: const ComicCanvasCallbacks(),
                cameraNotifier: cameraNotifier,
                onStaticPagePaint: () => staticPagePaints++,
                onChromeBuild: () => chromeBuilds++,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(staticPagePaints, greaterThanOrEqualTo(1));
        final baselineStaticPaints = staticPagePaints;
        final baselineChromeBuilds = chromeBuilds;

        // 连续 10 次裸滚轮平移
        for (var i = 0; i < 10; i++) {
          tester.binding.handlePointerEvent(
            const PointerScrollEvent(
              position: Offset(720, 450),
              scrollDelta: Offset(0, 45),
            ),
          );
          await tester.pump();
        }

        // 连续 6 次 Ctrl+滚轮放大
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        for (var i = 0; i < 6; i++) {
          tester.binding.handlePointerEvent(
            const PointerScrollEvent(
              position: Offset(720, 450),
              scrollDelta: Offset(0, -60),
            ),
          );
          await tester.pump();
        }
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump(const Duration(milliseconds: 160));

        // 相机确实移动并放大了
        expect(cameraNotifier.value.scale, greaterThan(0.5));
        // Layer 0 静态页 0 次重绘，外层工具栏/属性卡 0 次 rebuild！
        expect(staticPagePaints - baselineStaticPaints, 0);
        expect(chromeBuilds - baselineChromeBuilds, 0);
        expect(errors, isEmpty);
      },
    );

    testWidgets(
      '4. Layer 0 与 Layer 1 RepaintBoundary 隔离：切割线拖拽 & 按住 Tab 时静态页 0 次重绘',
      (tester) async {
        await setDesktopViewport(tester);
        final errors = captureFlutterErrors();
        final page = _buildBenchmarkPage();

        var staticPagePaints = 0;
        var overlayPaints = 0;

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: Brightness.light, useMaterial3: true),
            home: Scaffold(
              body: ComicCanvasView(
                state: ComicCanvasUiState(
                  page: page,
                  pages: [page],
                  viewMode: ComicViewMode.pageEdit,
                  activeTool: ComicTool.cut,
                  activeLayerId: page.layers.first.id,
                  activePanelId: page.panels.first.id,
                ),
                callbacks: const ComicCanvasCallbacks(),
                onStaticPagePaint: () => staticPagePaints++,
                onOverlayPaint: () => overlayPaints++,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final baselineStaticPaints = staticPagePaints;
        final baselineOverlayPaints = overlayPaints;

        // 在画布中拖拽切割线 8 步（高频更新 cutEnd 触发 Layer 1 重绘）
        final gesture = await tester.startGesture(
          const Offset(580, 380),
          kind: PointerDeviceKind.mouse,
          buttons: kPrimaryMouseButton,
        );
        for (var i = 1; i <= 8; i++) {
          await gesture.moveBy(const Offset(24, 10));
          await tester.pump();
        }
        await gesture.up();
        await tester.pump();

        // 按住 Tab 再松开
        await tester.tapAt(const Offset(720, 450));
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.sendKeyUpEvent(LogicalKeyboardKey.tab);
        await tester.pump();

        // Layer 1 交互覆层多次更新，Layer 0 静态页保持严格 0 次重绘！
        expect(overlayPaints - baselineOverlayPaints, greaterThanOrEqualTo(5));
        expect(staticPagePaints - baselineStaticPaints, 0);
        expect(errors, isEmpty);
      },
    );

    testWidgets(
      '5. 单对象动静分离（Layer 0.5）：拖拽气泡元素 10 帧仅重绘草稿层，静态底图在移动期 0 次重绘',
      (tester) async {
        await setDesktopViewport(tester);
        final errors = captureFlutterErrors();
        final page = _buildBenchmarkPage();
        final bubble = page.elements.first;
        final cameraNotifier = ValueNotifier(
          const ChannelCamera(offset: Offset.zero, scale: 1.0),
        );
        addTearDown(cameraNotifier.dispose);

        var staticPagePaints = 0;
        var draftLayerPaints = 0;

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
            home: Scaffold(
              body: ComicCanvasView(
                state: ComicCanvasUiState(
                  page: page,
                  pages: [page],
                  viewMode: ComicViewMode.pageEdit,
                  activeTool: ComicTool.select,
                  activeLayerId: 'dialogue',
                  activeElementId: bubble.id,
                  snapEnabled: false,
                ),
                callbacks: const ComicCanvasCallbacks(),
                cameraNotifier: cameraNotifier,
                onStaticPagePaint: () => staticPagePaints++,
                onDraftLayerPaint: () => draftLayerPaints++,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 计算气泡中心在视口上的精确落点
        final cam = cameraNotifier.value;
        final bubbleCenterViewport = Offset(
          (bubble.x + bubble.width / 2.0) * cam.scale + cam.offset.dx,
          (bubble.y + bubble.height / 2.0) * cam.scale + cam.offset.dy,
        );

        final gesture = await tester.startGesture(
          bubbleCenterViewport,
          kind: PointerDeviceKind.mouse,
          buttons: kPrimaryMouseButton,
        );
        await tester.pump();
        // 第一步移动将气泡剥离到 Layer 0.5（Layer 0 最多排空重绘 1 次）
        await gesture.moveBy(const Offset(12, 8));
        await tester.pump();

        final staticAfterDetach = staticPagePaints;
        final draftAfterDetach = draftLayerPaints;

        // 连续拖拽 10 帧：Layer 0.5 实时跟随，Layer 0 严格 0 次重绘！
        for (var i = 0; i < 10; i++) {
          await gesture.moveBy(const Offset(8, 5));
          await tester.pump();
        }
        final draftDuringDrag = draftLayerPaints - draftAfterDetach;
        final staticDuringDrag = staticPagePaints - staticAfterDetach;

        await gesture.up();
        await tester.pump();

        expect(draftDuringDrag, 10);
        expect(staticDuringDrag, 0);
        expect(errors, isEmpty);
      },
    );

    testWidgets(
      '6. 16 页多页总览平滑漫游基准：零异常、零外层工具栏重建、单帧耗时达标',
      (tester) async {
        await setDesktopViewport(tester);
        final errors = captureFlutterErrors();
        final pages = [
          for (var i = 0; i < 16; i++)
            _buildBenchmarkPage(id: 'overview_p_$i', order: i),
        ];
        var chromeBuilds = 0;

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
            home: Scaffold(
              body: ComicCanvasView(
                state: ComicCanvasUiState(
                  page: pages.first,
                  pages: pages,
                  viewMode: ComicViewMode.overview,
                  pageIndex: 0,
                  pageCount: pages.length,
                ),
                callbacks: const ComicCanvasCallbacks(),
                onChromeBuild: () => chromeBuilds++,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final baselineChromeBuilds = chromeBuilds;
        final sw = Stopwatch()..start();

        for (var i = 0; i < 10; i++) {
          tester.binding.handlePointerEvent(
            const PointerScrollEvent(
              position: Offset(720, 450),
              scrollDelta: Offset(0, 80),
            ),
          );
          await tester.pump();
        }
        sw.stop();

        // 总览漫游期间外层工具栏 0 次 rebuild
        expect(chromeBuilds - baselineChromeBuilds, 0);
        // 10 帧总耗时在软件测试渲染器下也保持极低开销
        expect(sw.elapsedMilliseconds, lessThan(4000));
        expect(errors, isEmpty);
      },
    );
  });
}
