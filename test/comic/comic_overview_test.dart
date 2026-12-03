import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/comic/comic_overview_layout.dart';
import 'package:nai_launcher/data/models/comic/comic_models.dart';
import 'package:nai_launcher/data/services/comic/comic_project_repository.dart';
import 'package:nai_launcher/data/services/comic/comic_template_repository.dart';
import 'package:nai_launcher/presentation/providers/comic/comic_workspace_provider.dart';
import 'package:path/path.dart' as p;

ComicPage _makePage(
  int index, {
  ComicLayoutType layout = ComicLayoutType.portrait,
  int? width,
  int? height,
  Offset? canvasPosition,
}) {
  final now = DateTime(2026, 12, 3, 3, 0, index);
  return ComicPage(
    id: 'page_${index + 1}',
    title: '第 ${index + 1} 页',
    layout: layout,
    width: width ?? layout.defaultWidth,
    height: height ?? layout.defaultHeight,
    order: index,
    canvasPosition: canvasPosition,
    layers: ComicLayer.defaultLayers(),
    createdAt: now,
    updatedAt: now,
  ).ensureLayers();
}

void main() {
  group('computeComicOverviewLayout (横向逐排默认每排 10 页 + 跨页与尾卡)', () {
    test('12 页默认 columnsPerRow=10：第 1~10 页在 row 0，第 11~12 页在 row 1，零重叠', () {
      final pages = [for (var i = 0; i < 12; i++) _makePage(i)];
      final layout = computeComicOverviewLayout(pages);

      expect(layout.columnsPerRow, 10);
      expect(layout.rowCount, 2);
      expect(layout.slots.length, 12);
      expect(layout.gridSlots.length, 12);
      expect(layout.customSlots, isEmpty);

      // 第 1~10 页在 row 0 (col 0..9)，x 严格递增、y 全部为 0
      for (var i = 0; i < 10; i++) {
        final slot = layout.slots[i];
        expect(slot.pageId, 'page_${i + 1}');
        expect(slot.pageIndex, i);
        expect(slot.row, 0);
        expect(slot.col, i);
        expect(slot.isCustomPositioned, isFalse);
        expect(slot.rect, slot.gridRect);
        expect(slot.rect.top, 0.0);
        if (i > 0) {
          expect(
            slot.rect.left,
            closeTo(
              layout.slots[i - 1].rect.right + comicOverviewDefaultHorizontalGap,
              1e-6,
            ),
          );
        }
      }

      // 第 11 页在 row 1 col 0，第 12 页在 row 1 col 1
      final p11 = layout.slots[10];
      final p12 = layout.slots[11];
      expect(p11.row, 1);
      expect(p11.col, 0);
      expect(p11.rect.left, 0.0);
      expect(
        p11.rect.top,
        closeTo(
          layout.slots[0].rect.bottom + comicOverviewDefaultVerticalGap,
          1e-6,
        ),
      );
      expect(p12.row, 1);
      expect(p12.col, 1);
      expect(
        p12.rect.left,
        closeTo(p11.rect.right + comicOverviewDefaultHorizontalGap, 1e-6),
      );
      expect(p12.rect.top, p11.rect.top);

      // addCardRect 紧接在第 12 页右侧同一排
      expect(layout.addCardRect.top, p12.rect.top);
      expect(
        layout.addCardRect.left,
        closeTo(p12.rect.right + comicOverviewDefaultHorizontalGap, 1e-6),
      );

      // 任意两页之间（含 addCardRect）零重叠
      final allRects = [...layout.slots.map((s) => s.rect), layout.addCardRect];
      for (var i = 0; i < allRects.length; i++) {
        for (var j = i + 1; j < allRects.length; j++) {
          expect(
            allRects[i].overlaps(allRects[j]),
            isFalse,
            reason: 'Rect #$i 与 Rect #$j 不应重叠',
          );
        }
      }
      expect(layout.contentBounds.contains(p11.rect.topLeft), isTrue);
      expect(
        layout.contentBounds.right,
        greaterThanOrEqualTo(layout.slots[9].rect.right),
      );
    });

    test('整行满 10 页时 addCardRect 自动折行至第 2 排第 1 列', () {
      final pages = [for (var i = 0; i < 10; i++) _makePage(i)];
      final layout = computeComicOverviewLayout(pages);

      expect(layout.rowCount, 1);
      expect(layout.addCardRect.left, 0.0);
      expect(
        layout.addCardRect.top,
        closeTo(
          layout.slots[0].rect.bottom + comicOverviewDefaultVerticalGap,
          1e-6,
        ),
      );
    });

    test('跨页宽幅/高幅页面自适应宽高占位且绝不与邻页重叠', () {
      final pages = [
        _makePage(0, layout: ComicLayoutType.portrait),
        _makePage(1, layout: ComicLayoutType.spreadPortrait),
        _makePage(2, layout: ComicLayoutType.portrait),
        _makePage(3, layout: ComicLayoutType.spreadLandscape),
      ];
      final layout = computeComicOverviewLayout(pages, columnsPerRow: 3);

      expect(
        layout.slots[1].rect.width,
        ComicLayoutType.spreadPortrait.defaultWidth.toDouble(),
      );
      expect(
        layout.slots[1].rect.height,
        ComicLayoutType.spreadPortrait.defaultHeight.toDouble(),
      );
      expect(
        layout.slots[2].rect.left,
        closeTo(
          layout.slots[1].rect.right + comicOverviewDefaultHorizontalGap,
          1e-6,
        ),
      );
      expect(layout.slots[3].row, 1);
      expect(layout.slots[3].col, 0);
      expect(
        layout.slots[3].rect.height,
        ComicLayoutType.spreadLandscape.defaultHeight.toDouble(),
      );
      // 末尾为双页横跨时，addCardRect 跟随单页比例（宽不变、高折半）
      expect(
        layout.addCardRect.width,
        ComicLayoutType.spreadLandscape.defaultWidth.toDouble(),
      );
      expect(
        layout.addCardRect.height,
        ComicLayoutType.spreadLandscape.defaultHeight / 2.0,
      );

      for (var i = 0; i < layout.slots.length; i++) {
        for (var j = i + 1; j < layout.slots.length; j++) {
          expect(layout.slots[i].rect.overlaps(layout.slots[j].rect), isFalse);
        }
      }
    });
  });

  group('ComicPage.canvasPosition 序列化兼容与自由摆放布局', () {
    test('canvasPosition toJson/fromJson 完整往返，且旧 JSON 缺省字段安全兼容为 null', () {
      const customPos = Offset(2450.5, -320.25);
      final page = _makePage(0, canvasPosition: customPos);
      final json = page.toJson();

      expect(json['canvasPosition'], {'x': 2450.5, 'y': -320.25});

      final restored = ComicPage.fromJson(json);
      expect(restored.canvasPosition, customPos);
      expect(restored, page);

      // 模拟旧版本无 canvasPosition 字段的 JSON
      final legacyJson = Map<String, dynamic>.from(json)
        ..remove('canvasPosition');
      final fromLegacy = ComicPage.fromJson(legacyJson);
      expect(fromLegacy.canvasPosition, isNull);

      // copyWith(clearCanvasPosition: true) 可清除自由坐标
      final cleared = restored.copyWith(clearCanvasPosition: true);
      expect(cleared.canvasPosition, isNull);
      expect(cleared.toJson().containsKey('canvasPosition'), isFalse);
    });

    test('自定义自由摆放坐标在 computeComicOverviewLayout 中生效且其余页紧密逐排', () {
      const freePos = Offset(4800, 2600);
      final pages = [
        _makePage(0),
        _makePage(1, canvasPosition: freePos),
        _makePage(2),
      ];
      final layout = computeComicOverviewLayout(pages);

      expect(layout.gridSlots.map((s) => s.pageId).toList(), [
        'page_1',
        'page_3',
      ]);
      expect(layout.customSlots.map((s) => s.pageId).toList(), ['page_2']);

      final customSlot = layout.slotForPage('page_2')!;
      expect(customSlot.isCustomPositioned, isTrue);
      expect(customSlot.rect.topLeft, freePos);
      expect(customSlot.pageIndex, 1);

      // 第 3 页在网格内紧贴第 1 页（不留空洞）
      final p1 = layout.slotForPage('page_1')!;
      final p3 = layout.slotForPage('page_3')!;
      expect(p3.row, 0);
      expect(p3.col, 1);
      expect(
        p3.rect.left,
        closeTo(p1.rect.right + comicOverviewDefaultHorizontalGap, 1e-6),
      );
      expect(layout.contentBounds.contains(freePos), isTrue);
    });
  });

  group('computeComicOverviewDropTarget (拖拽吸附重排 vs 自由摆放)', () {
    test('拖近另一页左半区或右半区返回 isReorder=true、精确 insertIndex 与非空 indicatorRect', () {
      final pages = [for (var i = 0; i < 5; i++) _makePage(i)];
      final layout = computeComicOverviewLayout(pages, columnsPerRow: 10);

      final slot0 = layout.slots[0];
      final slot2 = layout.slots[2];
      final slot4 = layout.slots[4];

      // 将第 1 页 (index 0) 拖到第 3 页 (index 2) 的左半区 → gapIndex=2 → 移除 0 后最终索引 = 1
      final dropBefore2 = computeComicOverviewDropTarget(
        layout: layout,
        draggingPageId: slot0.pageId,
        draggedTopLeftWorld: slot2.rect.topLeft,
        pointerWorld: Offset(slot2.rect.left + 80, slot2.rect.center.dy),
      );
      expect(dropBefore2.isReorder, isTrue);
      expect(dropBefore2.insertIndex, 1);
      expect(dropBefore2.indicatorRect, isNotNull);
      expect(dropBefore2.freePosition, isNull);
      expect(
        dropBefore2.indicatorRect!.center.dx,
        lessThan(slot2.rect.left),
      );

      // 将第 1 页 (index 0) 拖到第 5 页 (index 4) 的右半区 → gapIndex=5 → 移除 0 后最终索引 = 4
      final dropAfter4 = computeComicOverviewDropTarget(
        layout: layout,
        draggingPageId: slot0.pageId,
        draggedTopLeftWorld: slot4.rect.topRight,
        pointerWorld: Offset(slot4.rect.right - 60, slot4.rect.center.dy),
      );
      expect(dropAfter4.isReorder, isTrue);
      expect(dropAfter4.insertIndex, 4);
      expect(dropAfter4.indicatorRect, isNotNull);
      expect(
        dropAfter4.indicatorRect!.center.dx,
        greaterThan(slot4.rect.right),
      );

      // 将第 5 页 (index 4) 拖到第 1 页 (index 0) 的左半区 → gapIndex=0 → 最终索引 = 0
      final dropBefore0 = computeComicOverviewDropTarget(
        layout: layout,
        draggingPageId: slot4.pageId,
        draggedTopLeftWorld: const Offset(-120, 0),
        pointerWorld: Offset(slot0.rect.left + 50, slot0.rect.center.dy),
      );
      expect(dropBefore0.isReorder, isTrue);
      expect(dropBefore0.insertIndex, 0);
      expect(dropBefore0.indicatorRect, isNotNull);
      expect(
        dropBefore0.indicatorRect!.center.dx,
        lessThan(slot0.rect.left),
      );
    });

    test('拖出逐排吸附带到空白无限画布返回 isReorder=false 与精确 freePosition', () {
      final pages = [for (var i = 0; i < 4; i++) _makePage(i)];
      final layout = computeComicOverviewLayout(pages, columnsPerRow: 10);

      const draggedTopLeft = Offset(3200, 3500);
      const pointerFarAway = Offset(3600, 4100);
      final dropFree = computeComicOverviewDropTarget(
        layout: layout,
        draggingPageId: 'page_2',
        draggedTopLeftWorld: draggedTopLeft,
        pointerWorld: pointerFarAway,
      );

      expect(dropFree.isReorder, isFalse);
      expect(dropFree.insertIndex, isNull);
      expect(dropFree.indicatorRect, isNull);
      expect(dropFree.freePosition, draggedTopLeft);
    });
  });

  group('ComicWorkspaceNotifier 总览交互与跨页撤销栈', () {
    late Directory tempRoot;
    late ProviderContainer container;
    late ComicWorkspaceNotifier notifier;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('wof_comic_overview_');
      final projectRepo = ComicProjectRepository(
        rootPathResolver: () async => p.join(tempRoot.path, 'comic_projects'),
      );
      final templateRepo = ComicTemplateRepository(
        rootPathResolver: () async => p.join(tempRoot.path, 'comic_templates'),
      );
      container = ProviderContainer(
        overrides: [
          comicProjectRepositoryProvider.overrideWithValue(projectRepo),
          comicTemplateRepositoryProvider.overrideWithValue(templateRepo),
        ],
      );
      notifier = container.read(comicWorkspaceProvider.notifier);
      await notifier.initialize();
    });

    tearDown(() async {
      container.dispose();
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test('默认进入 overview 模式，addPage 追加末尾并严格递增命名，支持 undo/redo', () {
      var st = container.read(comicWorkspaceProvider);
      expect(st.viewMode, ComicViewMode.overview);
      expect(st.isOverviewMode, isTrue);
      expect(st.overviewColumns, comicOverviewDefaultColumns);
      expect(st.project!.pages.length, 1);
      expect(st.project!.pages[0].title, '第 1 页');

      notifier.addPage();
      notifier.addPage();
      st = container.read(comicWorkspaceProvider);
      expect(st.project!.pages.length, 3);
      expect(st.project!.pages.map((p) => p.title).toList(), [
        '第 1 页',
        '第 2 页',
        '第 3 页',
      ]);
      expect(st.project!.pages.map((p) => p.order).toList(), [0, 1, 2]);
      expect(st.project!.activePageId, st.project!.pages.last.id);
      expect(st.canUndo, isTrue);

      notifier.undo();
      st = container.read(comicWorkspaceProvider);
      expect(st.project!.pages.length, 2);
      expect(st.canRedo, isTrue);

      notifier.redo();
      st = container.read(comicWorkspaceProvider);
      expect(st.project!.pages.length, 3);
    });

    test('enterPageEditMode 与 exitToOverviewMode 正确切换视图并选中页面/首格分镜', () {
      notifier.addPage(templateId: 'grid-four');
      final p2 = container.read(comicWorkspaceProvider).project!.pages[1];

      notifier.enterPageEditMode(p2.id);
      var st = container.read(comicWorkspaceProvider);
      expect(st.viewMode, ComicViewMode.pageEdit);
      expect(st.isPageEditMode, isTrue);
      expect(st.project!.activePageId, p2.id);
      expect(st.selectedPanelId, p2.panels.first.id);

      notifier.exitToOverviewMode();
      st = container.read(comicWorkspaceProvider);
      expect(st.viewMode, ComicViewMode.overview);
      expect(st.isOverviewMode, isTrue);
      expect(st.ephemeralPage, isNull);

      notifier.setOverviewColumns(2);
      expect(
        container.read(comicWorkspaceProvider).overviewColumns,
        comicOverviewMinColumns,
      );
      notifier.setOverviewColumns(99);
      expect(
        container.read(comicWorkspaceProvider).overviewColumns,
        comicOverviewMaxColumns,
      );
      notifier.setOverviewColumns(8);
      expect(container.read(comicWorkspaceProvider).overviewColumns, 8);
    });

    test(
      'movePageOnOverviewCanvas、reorderPageFromOverview（清除自由坐标归排）与 resetAllPageOverviewPositions 全链路支持 undo/redo',
      () {
        notifier.addPage();
        notifier.addPage();
        final pagesBefore = container.read(comicWorkspaceProvider).project!.pages;
        final id1 = pagesBefore[0].id;
        final id2 = pagesBefore[1].id;
        final id3 = pagesBefore[2].id;

        // 1. 自由拖放第 2 页到画布自由坐标
        const freePos = Offset(3400, 1950);
        notifier.movePageOnOverviewCanvas(id2, freePos);
        var st = container.read(comicWorkspaceProvider);
        expect(st.project!.pages[1].canvasPosition, freePos);
        expect(st.canUndo, isTrue);

        // Undo 恢复自由坐标为 null，Redo 恢复 freePos
        notifier.undo();
        expect(
          container.read(comicWorkspaceProvider).project!.pages[1].canvasPosition,
          isNull,
        );
        notifier.redo();
        expect(
          container.read(comicWorkspaceProvider).project!.pages[1].canvasPosition,
          freePos,
        );

        // 2. 重排第 2 页到首位 (targetIndex = 0)：顺序变为 [id2, id1, id3] 且清除 id2 自由坐标
        notifier.reorderPageFromOverview(id2, 0);
        st = container.read(comicWorkspaceProvider);
        expect(st.project!.pages.map((p) => p.id).toList(), [id2, id1, id3]);
        expect(st.project!.pages.map((p) => p.order).toList(), [0, 1, 2]);
        expect(st.project!.pages[0].canvasPosition, isNull);

        // Undo 回到 [id1, id2(freePos), id3]
        notifier.undo();
        st = container.read(comicWorkspaceProvider);
        expect(st.project!.pages.map((p) => p.id).toList(), [id1, id2, id3]);
        expect(st.project!.pages[1].canvasPosition, freePos);

        // Redo 再次归排到首位
        notifier.redo();
        st = container.read(comicWorkspaceProvider);
        expect(st.project!.pages.map((p) => p.id).toList(), [id2, id1, id3]);
        expect(st.project!.pages[0].canvasPosition, isNull);

        // 3. 自由移动多页后执行 resetAllPageOverviewPositions 一键归位并验证 undo/redo
        notifier.movePageOnOverviewCanvas(id2, const Offset(100, 2200));
        notifier.movePageOnOverviewCanvas(id3, const Offset(1800, 2400));
        expect(
          container
              .read(comicWorkspaceProvider)
              .project!
              .pages
              .where((p) => p.canvasPosition != null)
              .length,
          2,
        );

        notifier.resetAllPageOverviewPositions();
        st = container.read(comicWorkspaceProvider);
        expect(st.project!.pages.every((p) => p.canvasPosition == null), isTrue);

        notifier.undo();
        expect(
          container
              .read(comicWorkspaceProvider)
              .project!
              .pages
              .where((p) => p.canvasPosition != null)
              .length,
          2,
        );

        notifier.redo();
        expect(
          container
              .read(comicWorkspaceProvider)
              .project!
              .pages
              .every((p) => p.canvasPosition == null),
          isTrue,
        );
      },
    );
  });
}
