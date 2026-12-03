import 'dart:math' as math;
import 'dart:ui';

import '../../data/models/comic/comic_models.dart';

/// 无限画布多页总览默认每行页数（第 1~10 页第一排、第 11~20 页第二排）。
const int comicOverviewDefaultColumns = 10;
const int comicOverviewMinColumns = 4;
const int comicOverviewMaxColumns = 12;

/// 1:1 逻辑页面世界坐标下的默认横向与纵向间距。
///
/// 以标准竖页 `896×1280` 为例，总览默认缩放到 `0.24..0.32` 时，
/// `160` 对应约 `40~50px` 横向间隙（容纳蓝色插入指示条），
/// `240` 对应约 `58~76px` 纵向间隙（容纳页眉标牌与行间呼吸感）。
const double comicOverviewDefaultHorizontalGap = 160.0;
const double comicOverviewDefaultVerticalGap = 240.0;

/// 无页面时的默认占位页尺寸。
const Size comicOverviewFallbackPageSize = Size(896.0, 1280.0);

/// 无限画布多页总览中单个漫画页的几何排布槽位。
class ComicOverviewPageSlot {
  const ComicOverviewPageSlot({
    required this.pageId,
    required this.pageIndex,
    required this.rect,
    required this.gridRect,
    required this.isCustomPositioned,
    required this.row,
    required this.col,
  });

  final String pageId;

  /// 页面在 `project.pages` 中的 0-based 逻辑顺序。
  final int pageIndex;

  /// 页面实际在无限画布世界坐标系中的矩形（自定义坐标优先，否则等于 [gridRect]）。
  final Rect rect;

  /// 页面在横向逐排默认网格中对应的世界坐标矩形（用于重置/吸附参考）。
  final Rect gridRect;

  /// 是否为用户长按拖拽后的自由摆放位置（即 `page.canvasPosition != null`）。
  final bool isCustomPositioned;

  /// 所属横向排号（0-based）。
  final int row;

  /// 所属排内列号（0-based）。
  final int col;
}

/// 无限画布多页总览的完整布局快照。
class ComicOverviewLayout {
  const ComicOverviewLayout({
    required this.slots,
    required this.addCardRect,
    required this.contentBounds,
    required this.columnsPerRow,
    required this.rowCount,
    required this.horizontalGap,
    required this.verticalGap,
    required this.baseScale,
  });

  /// 与 `pages` 一一对应且按逻辑页序排列的所有页面槽位。
  final List<ComicOverviewPageSlot> slots;

  /// 末尾「+ 新建一页」虚线尾卡在世界坐标系中的矩形。
  final Rect addCardRect;

  /// 包含全部页面槽位与新建尾卡的世界坐标总包围盒。
  final Rect contentBounds;

  /// 当前每排最多放置的页数。
  final int columnsPerRow;

  /// 横向逐排实际占用的总排数（不含纯自由摆放页，至少为 1）。
  final int rowCount;

  /// 实际生效的缩放后横向间距（世界单位）。
  final double horizontalGap;

  /// 实际生效的缩放后纵向间距（世界单位）。
  final double verticalGap;

  /// 页面逻辑像素到世界坐标的比例系数（默认 `1.0`，与分页精编 1:1 无缝对齐）。
  final double baseScale;

  /// 参与横向逐排默认网格的槽位（按排/列顺序）。
  List<ComicOverviewPageSlot> get gridSlots => [
    for (final slot in slots)
      if (!slot.isCustomPositioned) slot,
  ];

  /// 用户自由拖拽摆放在画布上的槽位。
  List<ComicOverviewPageSlot> get customSlots => [
    for (final slot in slots)
      if (slot.isCustomPositioned) slot,
  ];

  /// 根据 [pageId] 查找对应槽位。
  ComicOverviewPageSlot? slotForPage(String pageId) {
    for (final slot in slots) {
      if (slot.pageId == pageId) return slot;
    }
    return null;
  }
}

/// 长按拖拽分页模块时的实时落点判定结果。
class ComicOverviewDropResult {
  const ComicOverviewDropResult({
    required this.isReorder,
    this.insertIndex,
    this.indicatorRect,
    this.freePosition,
  });

  /// 命中横向逐排网格吸附带：松手后执行重排并自动对齐回逐排网格。
  const ComicOverviewDropResult.reorder({
    required int this.insertIndex,
    required Rect this.indicatorRect,
  }) : isReorder = true,
       freePosition = null;

  /// 拖出逐排网格吸附带：松手后将页面留在自由画布坐标。
  const ComicOverviewDropResult.freePlace({required Offset this.freePosition})
    : isReorder = false,
      insertIndex = null,
      indicatorRect = null;

  /// `true` 表示落回逐排重排；`false` 表示自由定位。
  final bool isReorder;

  /// 重排后的目标 0-based 逻辑页索引（可直接传给 `reorderPageFromOverview`）。
  final int? insertIndex;

  /// 蓝色插入指示条的世界坐标矩形（仅 `isReorder == true` 时非空）。
  final Rect? indicatorRect;

  /// 自由摆放的目标左上角世界坐标（仅 `isReorder == false` 时非空）。
  final Offset? freePosition;
}

/// 计算无限画布多页总览的横向逐排布局。
///
/// - 默认采用 `baseScale = 1.0`（1:1 真实页面逻辑尺寸为世界单位），
///   使总览单击平滑缩放进入分页精编模式时，页面世界坐标零跳变。
/// - 默认每排 [columnsPerRow] = 10 页（第 1~10 页在第 0 排、第 11~20 页在第 1 排）。
/// - 跨页宽幅/高幅页面均按自身真实尺寸占位，每排高度自适应最高页，绝不重叠。
/// - 若某页设置了 `canvasPosition != null`，其 `rect` 采用自由世界坐标，同时保留逻辑页序；
///   其余未自定义位置的页面紧密排布在横向逐排网格内，并在末尾生成 [ComicOverviewLayout.addCardRect]。
ComicOverviewLayout computeComicOverviewLayout(
  List<ComicPage> pages, {
  int columnsPerRow = comicOverviewDefaultColumns,
  double horizontalGap = comicOverviewDefaultHorizontalGap,
  double verticalGap = comicOverviewDefaultVerticalGap,
  double baseScale = 1.0,
}) {
  final cols = columnsPerRow.clamp(1, 24);
  final scale = baseScale > 0 ? baseScale : 1.0;
  final hGap = math.max(0.0, horizontalGap) * scale;
  final vGap = math.max(0.0, verticalGap) * scale;

  final slots = List<ComicOverviewPageSlot?>.filled(pages.length, null);

  // 先将所有未设置自定义位置的页面按顺序装入横向逐排网格。
  final gridIndices = <int>[
    for (var i = 0; i < pages.length; i++)
      if (pages[i].canvasPosition == null) i,
  ];

  var currentY = 0.0;
  var gridRowCount = 0;
  var lastRowTop = 0.0;
  var lastRowHeight = 0.0;
  var lastRowNextX = 0.0;
  var lastRowColCount = 0;

  for (var start = 0; start < gridIndices.length; start += cols) {
    final end = math.min(start + cols, gridIndices.length);
    final rowIdx = start ~/ cols;
    var currentX = 0.0;
    var rowMaxHeight = 0.0;

    for (var pos = start; pos < end; pos++) {
      final pageIndex = gridIndices[pos];
      final page = pages[pageIndex];
      final w = math.max(64.0, page.width.toDouble()) * scale;
      final h = math.max(64.0, page.height.toDouble()) * scale;
      final rect = Rect.fromLTWH(currentX, currentY, w, h);

      slots[pageIndex] = ComicOverviewPageSlot(
        pageId: page.id,
        pageIndex: pageIndex,
        rect: rect,
        gridRect: rect,
        isCustomPositioned: false,
        row: rowIdx,
        col: pos - start,
      );

      currentX += w + hGap;
      if (h > rowMaxHeight) rowMaxHeight = h;
    }

    lastRowTop = currentY;
    lastRowHeight = rowMaxHeight;
    lastRowNextX = currentX;
    lastRowColCount = end - start;
    gridRowCount = rowIdx + 1;
    currentY += rowMaxHeight + vGap;
  }

  // 计算「+ 新建一页」尾卡尺寸与位置：跟随最后一页单页比例，自动接在行尾或折到下一行。
  final Size addCardSize;
  if (pages.isEmpty) {
    addCardSize = Size(
      comicOverviewFallbackPageSize.width * scale,
      comicOverviewFallbackPageSize.height * scale,
    );
  } else {
    final tail = pages.last;
    final singleW = tail.layout.isSpread
        ? (tail.layout == ComicLayoutType.spreadPortrait
              ? tail.width / 2.0
              : tail.width.toDouble())
        : tail.width.toDouble();
    final singleH = tail.layout.isSpread
        ? (tail.layout == ComicLayoutType.spreadLandscape
              ? tail.height / 2.0
              : tail.height.toDouble())
        : tail.height.toDouble();
    addCardSize = Size(
      math.max(64.0, singleW) * scale,
      math.max(64.0, singleH) * scale,
    );
  }

  final Rect addCardRect;
  if (gridIndices.isEmpty) {
    addCardRect = Rect.fromLTWH(0.0, 0.0, addCardSize.width, addCardSize.height);
  } else if (lastRowColCount < cols) {
    addCardRect = Rect.fromLTWH(
      lastRowNextX,
      lastRowTop,
      addCardSize.width,
      addCardSize.height,
    );
  } else {
    addCardRect = Rect.fromLTWH(
      0.0,
      lastRowTop + lastRowHeight + vGap,
      addCardSize.width,
      addCardSize.height,
    );
  }

  // 为自定义摆放坐标的页面生成槽位（保留逻辑页序，同时给出默认归位参考矩形）。
  for (var i = 0; i < pages.length; i++) {
    if (slots[i] != null) continue;
    final page = pages[i];
    final customPos = page.canvasPosition!;
    final w = math.max(64.0, page.width.toDouble()) * scale;
    final h = math.max(64.0, page.height.toDouble()) * scale;
    final worldRect = Rect.fromLTWH(
      customPos.dx * scale,
      customPos.dy * scale,
      w,
      h,
    );
    final fallbackRow = i ~/ cols;
    final fallbackCol = i % cols;
    final refRect = Rect.fromLTWH(
      fallbackCol * (w + hGap),
      fallbackRow * (h + vGap),
      w,
      h,
    );
    slots[i] = ComicOverviewPageSlot(
      pageId: page.id,
      pageIndex: i,
      rect: worldRect,
      gridRect: refRect,
      isCustomPositioned: true,
      row: fallbackRow,
      col: fallbackCol,
    );
  }

  final resolvedSlots = [for (final s in slots) s!];

  // 计算包含所有页面与新建尾卡的总世界包围盒。
  var bounds = addCardRect;
  for (final slot in resolvedSlots) {
    bounds = bounds.expandToInclude(slot.rect);
  }

  final effectiveRowCount = math.max(1, gridRowCount);

  return ComicOverviewLayout(
    slots: resolvedSlots,
    addCardRect: addCardRect,
    contentBounds: bounds,
    columnsPerRow: cols,
    rowCount: effectiveRowCount,
    horizontalGap: hGap,
    verticalGap: vGap,
    baseScale: scale,
  );
}

/// 根据长按拖拽时的世界坐标，判定本次落点是「吸附回逐排网格重排」还是「自由放置在无限画布」。
///
/// 返回的 [ComicOverviewDropResult.insertIndex] 已经是最终 0-based 目标索引
/// （即把 `draggingPageId` 从原位置移除后再插入该位置即可得到预期视觉顺序），
/// 可直接传给 `ComicWorkspaceNotifier.reorderPageFromOverview(pageId, insertIndex)`。
ComicOverviewDropResult computeComicOverviewDropTarget({
  required ComicOverviewLayout layout,
  required String draggingPageId,
  required Offset draggedTopLeftWorld,
  required Offset pointerWorld,
}) {
  if (layout.slots.isEmpty) {
    return ComicOverviewDropResult.freePlace(freePosition: draggedTopLeftWorld);
  }

  final draggingIndex = layout.slots.indexWhere(
    (s) => s.pageId == draggingPageId,
  );
  final hGap = layout.horizontalGap;
  final vGap = layout.verticalGap;
  final indicatorWidth = (hGap * 0.14).clamp(16.0, 32.0);
  final hSnapPad = math.max(96.0, hGap * 0.9);
  final vSnapPad = math.max(96.0, vGap * 0.45);

  // 将所有逐排网格槽位按行分组。
  final rowsMap = <int, List<ComicOverviewPageSlot>>{};
  for (final slot in layout.slots) {
    if (slot.isCustomPositioned) continue;
    rowsMap.putIfAbsent(slot.row, () => <ComicOverviewPageSlot>[]).add(slot);
  }

  final sortedRowKeys = rowsMap.keys.toList()..sort();
  final lastRowKey = sortedRowKeys.isEmpty ? -1 : sortedRowKeys.last;

  int toFinalInsertIndex(int gapIndex) {
    final maxIdx = math.max(0, layout.slots.length - 1);
    if (draggingIndex < 0) return gapIndex.clamp(0, maxIdx);
    final adjusted = gapIndex > draggingIndex ? gapIndex - 1 : gapIndex;
    return adjusted.clamp(0, maxIdx);
  }

  // 1. 优先检查指针是否落在任意横向逐排网格行的吸附带内。
  for (final rowKey in sortedRowKeys) {
    final rowSlots = rowsMap[rowKey]!
      ..sort((a, b) => a.rect.left.compareTo(b.rect.left));
    final minX = rowSlots.first.rect.left;
    var maxX = rowSlots.last.rect.right;
    var minY = rowSlots.first.rect.top;
    var maxY = rowSlots.first.rect.bottom;
    for (final s in rowSlots) {
      if (s.rect.top < minY) minY = s.rect.top;
      if (s.rect.bottom > maxY) maxY = s.rect.bottom;
    }

    final addCardOnThisRow =
        rowKey == lastRowKey &&
        (layout.addCardRect.top - minY).abs() < (maxY - minY) * 0.5 &&
        layout.addCardRect.left >= maxX - 1.0;
    if (addCardOnThisRow) {
      maxX = math.max(maxX, layout.addCardRect.right);
      if (layout.addCardRect.bottom > maxY) {
        maxY = layout.addCardRect.bottom;
      }
    }

    final band = Rect.fromLTRB(
      minX - hSnapPad,
      minY - vSnapPad,
      maxX + hSnapPad,
      maxY + vSnapPad,
    );
    if (!band.contains(pointerWorld)) continue;

    // 命中该行：根据指针 X 落在每张卡片的左半区或右半区确定精确插入缝隙。
    for (var i = 0; i < rowSlots.length; i++) {
      final slot = rowSlots[i];
      if (pointerWorld.dx < slot.rect.center.dx) {
        final gapIndex = slot.pageIndex;
        final double indicatorX = i == 0
            ? slot.rect.left - hGap * 0.35
            : (rowSlots[i - 1].rect.right + slot.rect.left) / 2.0;
        return ComicOverviewDropResult.reorder(
          insertIndex: toFinalInsertIndex(gapIndex),
          indicatorRect: Rect.fromCenter(
            center: Offset(indicatorX, slot.rect.center.dy),
            width: indicatorWidth,
            height: slot.rect.height,
          ),
        );
      }
    }

    // 指针落在当前行最后一张卡片的右半区或行尾。
    final lastSlot = rowSlots.last;
    final gapIndex = lastSlot.pageIndex + 1;
    final double indicatorX = addCardOnThisRow
        ? (lastSlot.rect.right + layout.addCardRect.left) / 2.0
        : lastSlot.rect.right + hGap * 0.35;
    return ComicOverviewDropResult.reorder(
      insertIndex: toFinalInsertIndex(gapIndex),
      indicatorRect: Rect.fromCenter(
        center: Offset(indicatorX, lastSlot.rect.center.dy),
        width: indicatorWidth,
        height: lastSlot.rect.height,
      ),
    );
  }

  // 2. 检查是否落在「+ 新建一页」尾卡（例如整行满 10 页后折行的新排，或全部页被自由拖走后的空网格起点）。
  final addBand = Rect.fromLTRB(
    layout.addCardRect.left - hSnapPad,
    layout.addCardRect.top - vSnapPad,
    layout.addCardRect.right + hSnapPad,
    layout.addCardRect.bottom + vSnapPad,
  );
  if (addBand.contains(pointerWorld)) {
    final targetIndex = sortedRowKeys.isEmpty
        ? 0
        : toFinalInsertIndex(layout.slots.length);
    final indicatorX = layout.addCardRect.left - hGap * 0.35;
    return ComicOverviewDropResult.reorder(
      insertIndex: targetIndex,
      indicatorRect: Rect.fromCenter(
        center: Offset(indicatorX, layout.addCardRect.center.dy),
        width: indicatorWidth,
        height: layout.addCardRect.height,
      ),
    );
  }

  // 3. 拖出逐排吸附带：自由定位到当前画布世界坐标。
  return ComicOverviewDropResult.freePlace(freePosition: draggedTopLeftWorld);
}
