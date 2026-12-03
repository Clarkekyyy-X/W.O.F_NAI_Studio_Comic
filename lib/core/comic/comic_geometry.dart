import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:uuid/uuid.dart';

import '../../data/models/comic/comic_models.dart';

const double comicPageMargin = 32.0;
const double comicDefaultFrameWidth = 3.0;
const double comicDefaultGutter = 14.0;
const double _eps = 1e-5;
const double _hitEps = 1e-7;
const _uuid = Uuid();

/// 对齐参考线（拖拽或旋转吸附时供画布覆盖层绘制）。
class ComicSnapGuide {
  const ComicSnapGuide({
    required this.a,
    required this.b,
    this.isMeasure = false,
  });

  final Offset a;
  final Offset b;
  final bool isMeasure;
}

/// 切割点吸附命中结果。
class ComicCutHit {
  const ComicCutHit({
    required this.panelId,
    required this.edgeIndex,
    required this.point,
    required this.distance,
  });

  final String panelId;
  final int edgeIndex;
  final Offset point;
  final double distance;
}

/// 画框拖动吸附结果。
class ComicSnapResult {
  const ComicSnapResult({required this.delta, this.guides = const []});

  final Offset delta;
  final List<ComicSnapGuide> guides;
}

/// 角度吸附结果。
class ComicAngleSnapResult {
  const ComicAngleSnapResult({required this.angleDeg, required this.snapped});

  final double angleDeg;
  final bool snapped;
}

/// 画框内编号徽章的自适应落点。
class ComicBadgePlacement {
  const ComicBadgePlacement({
    required this.x,
    required this.y,
    required this.scale,
  });

  final double x;
  final double y;
  final double scale;
}

/// 画框内图像变换结果（位置 + 缩放 + 旋转）。
class ComicPanelImagePlacement {
  const ComicPanelImagePlacement({
    required this.offset,
    required this.scale,
    this.rotationDeg = 0.0,
  });

  final Offset offset;
  final double scale;
  final double rotationDeg;
}

/// 统一渲染队列中的单个可绘项（混合面板/元素/笔迹 z-order）。
sealed class ComicRenderItem {
  const ComicRenderItem({required this.layer, required this.order});

  final ComicLayer layer;
  final double order;
}

final class ComicPanelRenderItem extends ComicRenderItem {
  const ComicPanelRenderItem({
    required this.panel,
    required super.layer,
    required super.order,
  });

  final ComicPanel panel;
}

final class ComicElementRenderItem extends ComicRenderItem {
  const ComicElementRenderItem({
    required this.element,
    required super.layer,
    required super.order,
  });

  final ComicElement element;
}

final class ComicStrokeRenderItem extends ComicRenderItem {
  const ComicStrokeRenderItem({
    required this.stroke,
    required super.layer,
    required super.order,
  });

  final ComicStroke stroke;
}

/// 生成矩形四顶点（顺时针）。
List<Offset> rectPolygon(double x, double y, double width, double height) => [
  Offset(x, y),
  Offset(x + width, y),
  Offset(x + width, y + height),
  Offset(x, y + height),
];

/// 计算多边形的外接包围盒。
Rect panelBounds(List<Offset> points) {
  if (points.isEmpty) return Rect.zero;
  var minX = points.first.dx;
  var maxX = points.first.dx;
  var minY = points.first.dy;
  var maxY = points.first.dy;
  for (var i = 1; i < points.length; i++) {
    final p = points[i];
    if (p.dx < minX) minX = p.dx;
    if (p.dx > maxX) maxX = p.dx;
    if (p.dy < minY) minY = p.dy;
    if (p.dy > maxY) maxY = p.dy;
  }
  return Rect.fromLTRB(minX, minY, maxX, maxY);
}

/// 获取单页或跨页指定半页范围（`section == -1` 返回整页）。
Rect sectionBounds(ComicPage page, [int section = 0]) {
  final pw = page.width.toDouble();
  final ph = page.height.toDouble();
  if (section == -1) return Rect.fromLTWH(0, 0, pw, ph);
  final w = page.layout == ComicLayoutType.spreadPortrait ? pw / 2 : pw;
  final h = page.layout == ComicLayoutType.spreadLandscape ? ph / 2 : ph;
  final x = page.layout == ComicLayoutType.spreadPortrait ? section * w : 0.0;
  final y = page.layout == ComicLayoutType.spreadLandscape ? section * h : 0.0;
  return Rect.fromLTWH(x, y, w, h);
}

/// 获取漫画内容区（扣除四边自适应留白，常规 32px，小画布按比例缩小）。
Rect comicContentBounds(ComicPage page, [int section = 0]) {
  final bounds = sectionBounds(page, section);
  final refW = page.layout.sectionWidth.toDouble();
  final refH = page.layout.sectionHeight.toDouble();
  final scale = math.min(
    1.0,
    math.min(bounds.width / refW, bounds.height / refH),
  );
  final margin = comicPageMargin * scale;
  return Rect.fromLTWH(
    bounds.left + margin,
    bounds.top + margin,
    math.max(1.0, bounds.width - margin * 2),
    math.max(1.0, bounds.height - margin * 2),
  );
}

/// 多边形有向面积（屏幕坐标下顺时针为正）。
double signedArea(List<Offset> points) {
  if (points.length < 3) return 0.0;
  var sum = 0.0;
  for (var i = 0; i < points.length; i++) {
    final a = points[i];
    final b = points[(i + 1) % points.length];
    sum += a.dx * b.dy - b.dx * a.dy;
  }
  return sum / 2.0;
}

double _sideOfLine(Offset start, Offset end, Offset point) {
  return (end.dx - start.dx) * (point.dy - start.dy) -
      (end.dy - start.dy) * (point.dx - start.dx);
}

bool _onSegment(Offset start, Offset end, Offset point) {
  return _sideOfLine(start, end, point).abs() <= _eps &&
      point.dx >= math.min(start.dx, end.dx) - _eps &&
      point.dx <= math.max(start.dx, end.dx) + _eps &&
      point.dy >= math.min(start.dy, end.dy) - _eps &&
      point.dy <= math.max(start.dy, end.dy) + _eps;
}

bool _segmentsIntersect(Offset a, Offset b, Offset c, Offset d) {
  return _onSegment(a, b, c) ||
      _onSegment(a, b, d) ||
      _onSegment(c, d, a) ||
      _onSegment(c, d, b) ||
      ((_sideOfLine(a, b, c) > 0) != (_sideOfLine(a, b, d) > 0) &&
          (_sideOfLine(c, d, a) > 0) != (_sideOfLine(c, d, b) > 0));
}

/// 判断点是否严格在多边形内部（支持凸/凹多边形；边界点由 [includeBoundary] 控制）。
bool isPointInPolygon(
  List<Offset> points,
  Offset point, {
  bool includeBoundary = false,
}) {
  if (points.length < 3) return false;
  var inside = false;
  for (var i = 0; i < points.length; i++) {
    final start = points[i];
    final end = points[(i + 1) % points.length];
    if (_onSegment(start, end, point)) return includeBoundary;
    if ((start.dy > point.dy) != (end.dy > point.dy) &&
        point.dx <
            start.dx +
                (end.dx - start.dx) *
                    (point.dy - start.dy) /
                    (end.dy - start.dy)) {
      inside = !inside;
    }
  }
  return inside;
}

/// 将点约束在多边形内部（已在内部原样返回；在外部时投影至最近边并向质心内拉 3%）。
Offset clampPointToPolygon(List<Offset> points, Offset point) {
  if (points.length < 3) return point;
  var inside = false;
  Offset nearest = points.first;
  var minDist = double.infinity;

  for (var i = 0, j = points.length - 1; i < points.length; j = i++) {
    final a = points[j];
    final b = points[i];
    if ((a.dy > point.dy) != (b.dy > point.dy) &&
        point.dx <
            (b.dx - a.dx) * (point.dy - a.dy) / (b.dy - a.dy) + a.dx) {
      inside = !inside;
    }
    final dx = b.dx - a.dx;
    final dy = b.dy - a.dy;
    final lenSq = dx * dx + dy * dy;
    final t = lenSq > 0
        ? (((point.dx - a.dx) * dx + (point.dy - a.dy) * dy) / lenSq).clamp(
            0.0,
            1.0,
          )
        : 0.0;
    final proj = Offset(a.dx + t * dx, a.dy + t * dy);
    final dist = (proj - point).distance;
    if (dist < minDist) {
      minDist = dist;
      nearest = proj;
    }
  }

  if (inside) return point;
  var cx = 0.0;
  var cy = 0.0;
  for (final p in points) {
    cx += p.dx / points.length;
    cy += p.dy / points.length;
  }
  return Offset(nearest.dx * 0.97 + cx * 0.03, nearest.dy * 0.97 + cy * 0.03);
}

/// 校验多边形是否有效（顶点数 >= 3、面积/尺寸达标、无短废边、无共线三点、无自交）。
bool isUsablePolygon(List<Offset> points, {double minimumSize = 12.0}) {
  if (points.length < 3 ||
      signedArea(points).abs() < minimumSize * minimumSize) {
    return false;
  }
  final box = panelBounds(points);
  if (box.width < minimumSize || box.height < minimumSize) return false;
  for (var i = 0; i < points.length; i++) {
    final a = points[i];
    final b = points[(i + 1) % points.length];
    final c = points[(i + 2) % points.length];
    if ((a - b).distance < minimumSize / 12.0) return false;
    if (_onSegment(a, b, c) || _onSegment(b, c, a)) return false;
    for (var other = i + 2; other < points.length; other++) {
      if (i == 0 && other == points.length - 1) continue;
      if (_segmentsIntersect(
        a,
        b,
        points[other],
        points[(other + 1) % points.length],
      )) {
        return false;
      }
    }
  }
  return true;
}

/// 使用半平面裁剪多边形（Sutherland-Hodgman）。
List<Offset> clipPolygon(
  List<Offset> points,
  Offset start,
  Offset end,
  double offset,
  double side,
) {
  if (points.isEmpty) return const [];
  final dx = end.dx - start.dx;
  final dy = end.dy - start.dy;
  final length = math.sqrt(dx * dx + dy * dy);
  if (length <= _eps) return const [];

  double distance(Offset p) =>
      side * (((dx * (p.dy - start.dy) - dy * (p.dx - start.dx)) / length) - offset);

  final result = <Offset>[];
  for (var i = 0; i < points.length; i++) {
    final p = points[i];
    final next = points[(i + 1) % points.length];
    final here = distance(p);
    final there = distance(next);
    if (here >= -_eps) result.add(p);
    if ((here >= 0) != (there >= 0)) {
      final ratio = here / (here - there);
      result.add(
        Offset(p.dx + (next.dx - p.dx) * ratio, p.dy + (next.dy - p.dy) * ratio),
      );
    }
  }
  if (result.length < 3) return result;
  return [
    for (var i = 0; i < result.length; i++)
      if ((result[i] - result[(i + result.length - 1) % result.length]).distance >
          _eps)
        result[i],
  ];
}

/// 多边形各边向内收缩 [amount]；若提供 [outerBounds]，则贴合外沿的边不收缩（仅留内部沟槽）。
List<Offset> insetPolygon(
  List<Offset> points,
  double amount, {
  Rect? outerBounds,
}) {
  if (points.length < 3 || amount <= 0) return points;
  final direction = signedArea(points) >= 0 ? 1.0 : -1.0;
  var result = points;
  for (var i = 0; i < points.length; i++) {
    final start = points[i];
    final end = points[(i + 1) % points.length];
    final isOuter =
        outerBounds != null &&
        (((start.dx - outerBounds.left).abs() < _eps &&
                (end.dx - outerBounds.left).abs() < _eps) ||
            ((start.dx - outerBounds.right).abs() < _eps &&
                (end.dx - outerBounds.right).abs() < _eps) ||
            ((start.dy - outerBounds.top).abs() < _eps &&
                (end.dy - outerBounds.top).abs() < _eps) ||
            ((start.dy - outerBounds.bottom).abs() < _eps &&
                (end.dy - outerBounds.bottom).abs() < _eps));
    result = clipPolygon(
      result,
      start,
      end,
      (isOuter ? 0.0 : amount) * direction,
      direction,
    );
    if (result.length < 3) return const [];
  }
  return result;
}

/// 将多边形裁剪到指定矩形边界内。
List<Offset> clipToBounds(List<Offset> points, Rect bounds) {
  final border = rectPolygon(
    bounds.left,
    bounds.top,
    bounds.width,
    bounds.height,
  );
  var result = points;
  for (var i = 0; i < border.length; i++) {
    result = clipPolygon(
      result,
      border[i],
      border[(i + 1) % border.length],
      0.0,
      1.0,
    );
    if (result.length < 3) return const [];
  }
  return result;
}

/// 沿两点直线切割凸多边形并按 [gutter] 留出沟槽，返回两块新顶点列表；无效切割返回 null。
List<List<Offset>>? splitPolygon(
  List<Offset> points,
  Offset start,
  Offset end, {
  double gutter = comicDefaultGutter,
}) {
  if ((end - start).distance < 1.0) return null;
  final first = clipPolygon(points, start, end, gutter / 2.0, 1.0);
  final second = clipPolygon(points, start, end, -gutter / 2.0, -1.0);
  if (!isUsablePolygon(first) || !isUsablePolygon(second)) return null;
  return [first, second];
}

bool _cutStaysInside(List<Offset> border, List<Offset> path) {
  for (var i = 0; i < path.length - 1; i++) {
    final start = path[i];
    final end = path[i + 1];
    final mid = Offset((start.dx + end.dx) / 2, (start.dy + end.dy) / 2);
    if (!isPointInPolygon(border, mid)) return false;
    for (var edgeIndex = 0; edgeIndex < border.length; edgeIndex++) {
      final a = border[edgeIndex];
      final b = border[(edgeIndex + 1) % border.length];
      final hit = _segmentsIntersect(start, end, a, b);
      if (hit &&
          !(i == 0 && _onSegment(a, b, start)) &&
          !(i == path.length - 2 && _onSegment(a, b, end))) {
        return false;
      }
    }
  }
  return true;
}

/// 沿多段折线（起点和终点在边界、中间转折点在框内）切割任意多边形并留出 [gutter]。
List<List<Offset>>? splitPolygonAlongPath(
  List<Offset> border,
  List<Offset> path, {
  double gutter = comicDefaultGutter,
}) {
  if (path.length < 2 || border.length < 3) return null;
  // 若仅两点直线且为凸框，也可统一走折线算法以支持凹多边形。
  if (!_cutStaysInside(border, path)) {
    if (path.length == 2) {
      return splitPolygon(border, path[0], path[1], gutter: gutter);
    }
    return null;
  }

  int boundaryPosition(Offset point) {
    for (var i = 0; i < border.length; i++) {
      if (_onSegment(border[i], border[(i + 1) % border.length], point)) {
        return i;
      }
    }
    return -1;
  }

  List<Offset>? walkBorder(Offset start, Offset end) {
    final edge = boundaryPosition(start);
    final endEdge = boundaryPosition(end);
    if (edge < 0 || endEdge < 0) return null;
    final arc = <Offset>[];
    final nextVertex = border[(edge + 1) % border.length];
    final sameEdgeForward =
        edge == endEdge &&
        (end - nextVertex).distance < (start - nextVertex).distance;
    if (sameEdgeForward) return arc;
    for (var step = 1; step <= border.length; step++) {
      final index = (edge + step) % border.length;
      final p = border[index];
      if ((p - end).distance <= _eps) break;
      if ((p - start).distance > _eps) arc.add(p);
      if (index == endEdge) break;
    }
    return arc;
  }

  final halves = <List<Offset>>[];
  for (final cutPath in [path, path.reversed.toList()]) {
    final arc = walkBorder(cutPath.last, cutPath.first);
    if (arc == null) return null;
    final outline = [...cutPath, ...arc];
    if (!isUsablePolygon(outline)) return null;
    if (gutter <= 0) {
      halves.add(outline);
      continue;
    }

    final direction = signedArea(outline) >= 0 ? 1.0 : -1.0;
    final edges = <({double x, double y, double dx, double dy})>[];
    for (var i = 0; i < outline.length; i++) {
      final p = outline[i];
      final next = outline[(i + 1) % outline.length];
      final dx = next.dx - p.dx;
      final dy = next.dy - p.dy;
      final len = math.sqrt(dx * dx + dy * dy);
      if (len <= _eps) return null;
      final offset = i < cutPath.length - 1
          ? direction * gutter / (2.0 * len)
          : 0.0;
      edges.add((x: p.dx - dy * offset, y: p.dy + dx * offset, dx: dx, dy: dy));
    }
    final inset = <Offset>[];
    for (var i = 0; i < edges.length; i++) {
      final edge = edges[i];
      final prev = edges[(i + edges.length - 1) % edges.length];
      final det = prev.dx * edge.dy - prev.dy * edge.dx;
      if (det.abs() <= _eps) {
        inset.add(Offset(edge.x, edge.y));
      } else {
        final along =
            ((edge.x - prev.x) * prev.dy - (edge.y - prev.y) * prev.dx) / det;
        inset.add(Offset(edge.x + along * edge.dx, edge.y + along * edge.dy));
      }
    }
    var reversedEdge = false;
    for (var i = 0; i < inset.length; i++) {
      final s = inset[i];
      final e = inset[(i + 1) % inset.length];
      if ((e.dx - s.dx) * edges[i].dx + (e.dy - s.dy) * edges[i].dy <= 0) {
        reversedEdge = true;
        break;
      }
    }
    if (reversedEdge ||
        !_cutStaysInside(border, inset.sublist(0, cutPath.length)) ||
        !isUsablePolygon(inset)) {
      return null;
    }
    halves.add(inset);
  }
  return halves;
}

/// 将单个 [ComicPanel] 沿折线/直线切分为两个新分镜格（分配新 UUID，清空生图配置或保留图片构图）。
List<ComicPanel>? splitComicPanel(
  ComicPanel panel,
  List<Offset> path, {
  double gutter = comicDefaultGutter,
  double? nextOrder,
}) {
  final halves = splitPolygonAlongPath(panel.points, path, gutter: gutter);
  if (halves == null || halves.length != 2) return null;
  final secondOrder = nextOrder != null
      ? (panel.order + nextOrder) / 2.0
      : panel.order + 0.5;
  return [
    panel.copyWith(
      id: _uuid.v4(),
      points: halves[0],
      clearInitialPoints: true,
      genConfig: const ComicPanelGenConfig(),
      imageHistoryPaths: const [],
    ),
    panel.copyWith(
      id: _uuid.v4(),
      order: secondOrder,
      points: halves[1],
      clearInitialPoints: true,
      genConfig: const ComicPanelGenConfig(),
      imageHistoryPaths: const [],
    ),
  ];
}

/// 移动画框单个顶点（校验自交与半页边界）。
ComicPanel movePanelVertex(
  ComicPanel panel,
  int index,
  Offset target,
  Rect bounds,
) {
  if (index < 0 || index >= panel.points.length) return panel;
  final clamped = Offset(
    target.dx.clamp(bounds.left, bounds.right),
    target.dy.clamp(bounds.top, bounds.bottom),
  );
  final nextPoints = [
    for (var i = 0; i < panel.points.length; i++)
      i == index ? clamped : panel.points[i],
  ];
  return isUsablePolygon(nextPoints)
      ? panel.copyWith(points: nextPoints, clearInitialPoints: true)
      : panel;
}

/// 同时移动画框某条边的两个端点。
ComicPanel movePanelEdge(
  ComicPanel panel,
  int index,
  Offset delta,
  Rect bounds,
) {
  if (index < 0 || index >= panel.points.length) return panel;
  final nextIdx = (index + 1) % panel.points.length;
  final a = panel.points[index];
  final b = panel.points[nextIdx];
  final minX = math.min(a.dx, b.dx);
  final maxX = math.max(a.dx, b.dx);
  final minY = math.min(a.dy, b.dy);
  final maxY = math.max(a.dy, b.dy);
  final dx = delta.dx.clamp(bounds.left - minX, bounds.right - maxX);
  final dy = delta.dy.clamp(bounds.top - minY, bounds.bottom - maxY);
  final nextPoints = [
    for (var i = 0; i < panel.points.length; i++)
      (i == index || i == nextIdx)
          ? Offset(panel.points[i].dx + dx, panel.points[i].dy + dy)
          : panel.points[i],
  ];
  return isUsablePolygon(nextPoints)
      ? panel.copyWith(points: nextPoints, clearInitialPoints: true)
      : panel;
}

/// 整体平移画框与内部图像，保持多边形形状。
ComicPanel movePanel(ComicPanel panel, Offset delta, Rect bounds) {
  final frame = panelBounds(panel.points);
  final left = bounds.left - frame.left;
  final right = bounds.right - frame.right;
  final top = bounds.top - frame.top;
  final bottom = bounds.bottom - frame.bottom;
  final minDx = math.min(math.min(left, right), 0.0);
  final maxDx = math.max(math.max(left, right), 0.0);
  final minDy = math.min(math.min(top, bottom), 0.0);
  final maxDy = math.max(math.max(top, bottom), 0.0);
  final dx = delta.dx.clamp(minDx, maxDx);
  final dy = delta.dy.clamp(minDy, maxDy);
  if (dx == 0 && dy == 0) return panel;
  return panel.copyWith(
    points: panel.points.map((p) => Offset(p.dx + dx, p.dy + dy)).toList(),
    clearInitialPoints: true,
    imageOffset: panel.hasImage
        ? Offset(panel.imageOffset.dx + dx, panel.imageOffset.dy + dy)
        : panel.imageOffset,
  );
}

/// 将图像跟随画框的刚性平移与旋转变换。
ComicPanelImagePlacement transformPanelImage(
  ComicPanel panel,
  List<Offset> beforePoints,
  List<Offset> afterPoints,
) {
  final size = panel.imageNaturalSize;
  if (size == null || beforePoints.length < 2 || afterPoints.length < 2) {
    return ComicPanelImagePlacement(
      offset: panel.imageOffset,
      scale: panel.imageScale,
      rotationDeg: panel.imageRotationDeg,
    );
  }
  final angle =
      math.atan2(
        afterPoints[1].dy - afterPoints[0].dy,
        afterPoints[1].dx - afterPoints[0].dx,
      ) -
      math.atan2(
        beforePoints[1].dy - beforePoints[0].dy,
        beforePoints[1].dx - beforePoints[0].dx,
      );
  final halfW = size.width * panel.imageScale / 2.0;
  final halfH = size.height * panel.imageScale / 2.0;
  final dx = panel.imageOffset.dx + halfW - beforePoints[0].dx;
  final dy = panel.imageOffset.dy + halfH - beforePoints[0].dy;
  final cosA = math.cos(angle);
  final sinA = math.sin(angle);
  return ComicPanelImagePlacement(
    offset: Offset(
      afterPoints[0].dx + dx * cosA - dy * sinA - halfW,
      afterPoints[0].dy + dx * sinA + dy * cosA - halfH,
    ),
    scale: panel.imageScale,
    rotationDeg: panel.imageRotationDeg + angle * 180.0 / math.pi,
  );
}

/// 绕画框中心旋转并平移，整体限制在 [bounds] 内。
ComicPanel? rotatePanel(
  ComicPanel panel,
  double angleRad,
  Offset delta,
  Rect bounds,
) {
  final box = panelBounds(panel.points);
  final cx = box.center.dx;
  final cy = box.center.dy;
  final cosA = math.cos(angleRad);
  final sinA = math.sin(angleRad);
  var points = panel.points
      .map(
        (p) => Offset(
          cx + (p.dx - cx) * cosA - (p.dy - cy) * sinA + delta.dx,
          cy + (p.dx - cx) * sinA + (p.dy - cy) * cosA + delta.dy,
        ),
      )
      .toList();
  final rotated = panelBounds(points);
  if (rotated.width > bounds.width + _eps ||
      rotated.height > bounds.height + _eps) {
    return null;
  }
  final dx = (bounds.left - rotated.left).clamp(
    double.negativeInfinity,
    0.0,
  ) == 0.0
      ? math.min(0.0, bounds.right - rotated.right)
      : math.max(bounds.left - rotated.left, math.min(0.0, bounds.right - rotated.right));
  final dy = (bounds.top - rotated.top).clamp(
    double.negativeInfinity,
    0.0,
  ) == 0.0
      ? math.min(0.0, bounds.bottom - rotated.bottom)
      : math.max(bounds.top - rotated.top, math.min(0.0, bounds.bottom - rotated.bottom));
  points = points.map((p) => Offset(p.dx + dx, p.dy + dy)).toList();
  final transformed = transformPanelImage(panel, panel.points, points);
  return panel.copyWith(
    points: points,
    clearInitialPoints: true,
    imageOffset: transformed.offset,
    imageScale: transformed.scale,
    imageRotationDeg: transformed.rotationDeg,
  );
}

/// 计算图片居中铺满/完整放入画框后的初始位置和缩放。
ComicPanelImagePlacement fitPanelImage(
  List<Offset> panelPoints,
  Size imageSize, {
  ComicImageFit fit = ComicImageFit.cover,
}) {
  final box = panelBounds(panelPoints);
  if (imageSize.width <= 0 ||
      imageSize.height <= 0 ||
      box.width <= 0 ||
      box.height <= 0) {
    return ComicPanelImagePlacement(offset: box.topLeft, scale: 1.0);
  }
  final sx = box.width / imageSize.width;
  final sy = box.height / imageSize.height;
  final scale = fit == ComicImageFit.contain
      ? math.min(sx, sy)
      : math.max(sx, sy);
  return ComicPanelImagePlacement(
    offset: Offset(
      box.left + (box.width - imageSize.width * scale) / 2.0,
      box.top + (box.height - imageSize.height * scale) / 2.0,
    ),
    scale: scale,
  );
}

/// 吸附切割点到最近画框边，靠近角点直接落到角点。
ComicCutHit? snapComicCutPoint(
  List<ComicPanel> panels,
  Offset point,
  double threshold,
) {
  ComicCutHit? nearest;
  ComicPanel? nearestPanel;
  for (final panel in panels) {
    final pts = panel.points;
    for (var i = 0; i < pts.length; i++) {
      final start = pts[i];
      final end = pts[(i + 1) % pts.length];
      final dx = end.dx - start.dx;
      final dy = end.dy - start.dy;
      final lenSq = dx * dx + dy * dy;
      final fraction = lenSq > 0
          ? (((point.dx - start.dx) * dx + (point.dy - start.dy) * dy) / lenSq)
                .clamp(0.0, 1.0)
          : 0.0;
      final snapped = Offset(start.dx + fraction * dx, start.dy + fraction * dy);
      final dist = (snapped - point).distance;
      if (dist <= threshold && (nearest == null || dist < nearest.distance)) {
        nearest = ComicCutHit(
          panelId: panel.id,
          edgeIndex: i,
          point: snapped,
          distance: dist,
        );
        nearestPanel = panel;
      }
    }
  }
  if (nearest == null || nearestPanel == null) return null;
  for (final vertex in nearestPanel.points) {
    if ((vertex - point).distance <= threshold) {
      return ComicCutHit(
        panelId: nearest.panelId,
        edgeIndex: nearest.edgeIndex,
        point: vertex,
        distance: (vertex - point).distance,
      );
    }
  }
  return nearest;
}

/// 找出指针轨迹真正穿过的画框边界交点。
List<ComicCutHit> comicCutIntersections(
  ComicPanel panel,
  Offset start,
  Offset end, {
  double cornerThreshold = 0.0,
}) {
  final dx = end.dx - start.dx;
  final dy = end.dy - start.dy;
  if (dx == 0 && dy == 0) return const [];
  final hits = <ComicCutHit>[];
  final pts = panel.points;
  for (var i = 0; i < pts.length; i++) {
    final a = pts[i];
    final b = pts[(i + 1) % pts.length];
    final ex = b.dx - a.dx;
    final ey = b.dy - a.dy;
    final denom = dx * ey - dy * ex;
    if (denom.abs() < _hitEps) continue;
    final ox = a.dx - start.dx;
    final oy = a.dy - start.dy;
    final along = (ox * ey - oy * ex) / denom;
    final across = (ox * dy - oy * dx) / denom;
    if (along < -_hitEps ||
        along > 1 + _hitEps ||
        across < -_hitEps ||
        across > 1 + _hitEps) {
      continue;
    }
    if (across <= _hitEps || across >= 1 - _hitEps) {
      final vertex = across <= _hitEps ? i : (i + 1) % pts.length;
      final prev = pts[(vertex + pts.length - 1) % pts.length];
      final next = pts[(vertex + 1) % pts.length];
      final prevSide = dx * (prev.dy - start.dy) - dy * (prev.dx - start.dx);
      final nextSide = dx * (next.dy - start.dy) - dy * (next.dx - start.dx);
      if (!(prevSide > _hitEps && nextSide < -_hitEps) &&
          !(prevSide < -_hitEps && nextSide > _hitEps)) {
        continue;
      }
    }
    final crossing = Offset(start.dx + along * dx, start.dy + along * dy);
    var snappedPoint = crossing;
    if (cornerThreshold > 0) {
      for (final v in pts) {
        if ((v - crossing).distance <= cornerThreshold) {
          snappedPoint = v;
          break;
        }
      }
    }
    if (hits.any((h) => (h.point - snappedPoint).distance <= _hitEps)) continue;
    hits.add(
      ComicCutHit(
        panelId: panel.id,
        edgeIndex: i,
        point: snappedPoint,
        distance: (crossing - start).distance,
      ),
    );
  }
  hits.sort((a, b) => a.distance.compareTo(b.distance));
  return hits;
}

/// 计算画框/元素拖动时的对齐与等距留白吸附（含参考线）。
ComicSnapResult snapPanelDrag({
  required List<Offset> points,
  required String kind, // 'move' | 'edge' | 'vertex'
  int index = 0,
  required Offset delta,
  required List<List<Offset>> referencePolygons,
  required Rect bounds,
  required double threshold,
  bool shift = false,
}) {
  var adjDx = delta.dx;
  var adjDy = delta.dy;
  String? lockedAxis;
  if (shift) {
    lockedAxis = delta.dx.abs() > delta.dy.abs() ? 'y' : 'x';
    if (lockedAxis == 'x') adjDx = 0;
    if (lockedAxis == 'y') adjDy = 0;
  }

  final moving = kind == 'vertex'
      ? [points[index]]
      : kind == 'edge'
      ? [points[index], points[(index + 1) % points.length]]
      : points;
  final anchors = moving
      .map((p) => Offset(p.dx + adjDx, p.dy + adjDy))
      .toList();
  if (kind != 'vertex') {
    anchors.add(panelBounds(anchors).center);
  }

  final pagePoly = rectPolygon(
    bounds.left,
    bounds.top,
    bounds.width,
    bounds.height,
  );
  final targets = <List<Offset>>[pagePoly, ...referencePolygons];
  final targetPoints = <Offset>[];
  if (kind != 'move') {
    for (var i = 0; i < points.length; i++) {
      if (i == index) continue;
      if (kind == 'edge' && i == (index + 1) % points.length) continue;
      targetPoints.add(points[i]);
    }
  }
  for (final poly in targets) {
    final box = panelBounds(poly);
    targetPoints.addAll(poly);
    targetPoints.add(box.topLeft);
    targetPoints.add(box.bottomRight);
    targetPoints.add(box.center);
  }

  Offset? symmetric;
  if (kind == 'vertex' && points.length == 4) {
    final prev = points[(index + 3) % 4];
    final next = points[(index + 1) % 4];
    final opp = points[(index + 2) % 4];
    symmetric = Offset(prev.dx + next.dx - opp.dx, prev.dy + next.dy - opp.dy);
    targetPoints.add(symmetric);
  }

  ({double offset, Offset anchor, Offset target})? bestX;
  ({double offset, Offset anchor, Offset target})? bestY;

  if (lockedAxis != 'x') {
    for (final anchor in anchors) {
      for (final target in targetPoints) {
        final off = target.dx - anchor.dx;
        if (off.abs() <= threshold &&
            (bestX == null || off.abs() < bestX.offset.abs())) {
          bestX = (offset: off, anchor: anchor, target: target);
        }
      }
    }
  }
  if (lockedAxis != 'y') {
    for (final anchor in anchors) {
      for (final target in targetPoints) {
        final off = target.dy - anchor.dy;
        if (off.abs() <= threshold &&
            (bestY == null || off.abs() < bestY.offset.abs())) {
          bestY = (offset: off, anchor: anchor, target: target);
        }
      }
    }
  }

  if (bestX != null) adjDx += bestX.offset;
  if (bestY != null) adjDy += bestY.offset;

  final guides = <ComicSnapGuide>[];
  if (bestX != null) {
    final cross = bestX.anchor.dy + (bestY?.offset ?? 0);
    guides.add(
      ComicSnapGuide(
        a: Offset(
          bestX.target.dx,
          math.min(cross, bestX.target.dy) - threshold * 2,
        ),
        b: Offset(
          bestX.target.dx,
          math.max(cross, bestX.target.dy) + threshold * 2,
        ),
      ),
    );
  }
  if (bestY != null) {
    final cross = bestY.anchor.dx + (bestX?.offset ?? 0);
    guides.add(
      ComicSnapGuide(
        a: Offset(
          math.min(cross, bestY.target.dx) - threshold * 2,
          bestY.target.dy,
        ),
        b: Offset(
          math.max(cross, bestY.target.dx) + threshold * 2,
          bestY.target.dy,
        ),
      ),
    );
  }

  if (kind == 'vertex' && lockedAxis == null) {
    final anchor = anchors.first;
    if (symmetric != null && (anchor - symmetric).distance <= threshold) {
      return ComicSnapResult(
        delta: Offset(
          symmetric.dx - points[index].dx,
          symmetric.dy - points[index].dy,
        ),
        guides: [
          ComicSnapGuide(a: points[(index + 3) % 4], b: symmetric),
          ComicSnapGuide(a: symmetric, b: points[(index + 1) % 4]),
        ],
      );
    }
    ({Offset p, double dist, Offset a, Offset b})? nearestEdge;
    for (final poly in targets) {
      for (var i = 0; i < poly.length; i++) {
        final a = poly[i];
        final b = poly[(i + 1) % poly.length];
        final dx = b.dx - a.dx;
        final dy = b.dy - a.dy;
        final lenSq = dx * dx + dy * dy;
        if (lenSq <= 0) continue;
        final t = (((anchor.dx - a.dx) * dx + (anchor.dy - a.dy) * dy) / lenSq)
            .clamp(0.0, 1.0);
        final proj = Offset(a.dx + t * dx, a.dy + t * dy);
        final dist = (proj - anchor).distance;
        if (dist <= threshold &&
            (nearestEdge == null || dist < nearestEdge.dist)) {
          nearestEdge = (p: proj, dist: dist, a: a, b: b);
        }
      }
    }
    if (nearestEdge != null &&
        ((bestX == null && bestY == null) ||
            nearestEdge.dist <
                Offset(bestX?.offset ?? 0, bestY?.offset ?? 0).distance)) {
      return ComicSnapResult(
        delta: Offset(
          nearestEdge.p.dx - points[index].dx,
          nearestEdge.p.dy - points[index].dy,
        ),
        guides: [ComicSnapGuide(a: nearestEdge.a, b: nearestEdge.b)],
      );
    }
  }

  if (lockedAxis != null) {
    guides.add(
      ComicSnapGuide(
        a: moving.first,
        b: Offset(moving.first.dx + adjDx, moving.first.dy + adjDy),
      ),
    );
  }
  return ComicSnapResult(delta: Offset(adjDx, adjDy), guides: guides);
}

/// 旋转角度吸附：普通吸附 0°/90° 与参考画框边线（±3°）；按 Shift 强制 15° 步进。
ComicAngleSnapResult snapPanelAngle(
  double angleDeg,
  List<List<Offset>> referencePolygons, {
  bool shift = false,
}) {
  if (shift) {
    return ComicAngleSnapResult(
      angleDeg: (angleDeg / 15.0).round() * 15.0,
      snapped: true,
    );
  }
  final targets = <double>[0.0, 90.0];
  for (final poly in referencePolygons) {
    for (var i = 0; i < poly.length; i++) {
      final a = poly[i];
      final b = poly[(i + 1) % poly.length];
      targets.add(math.atan2(b.dy - a.dy, b.dx - a.dx) * 180.0 / math.pi);
    }
  }
  var correction = 3.0;
  var snapped = false;
  for (final target in targets) {
    final diff = ((target - angleDeg) % 180.0 + 270.0) % 180.0 - 90.0;
    if (diff.abs() <= correction.abs()) {
      correction = diff;
      snapped = true;
    }
  }
  return ComicAngleSnapResult(
    angleDeg: snapped ? angleDeg + correction : angleDeg,
    snapped: snapped,
  );
}

/// 在画框内部自适应寻找编号徽章位置（优先左上角，狭长/凹形框扫描最大内切净空）。
ComicBadgePlacement? placeComicPanelBadge(
  List<Offset> points, {
  double width = 29.0,
  double height = 26.0,
}) {
  if (points.length < 3) return null;
  final bounds = panelBounds(points);
  final edges = [
    for (var i = 0; i < points.length; i++)
      (points[i], points[(i + 1) % points.length]),
  ];
  final radius = math.sqrt(width * width + height * height) / 2.0;
  ComicBadgePlacement? best;

  ComicBadgePlacement? check(double x, double y) {
    final pt = Offset(x, y);
    if (!isPointInPolygon(points, pt)) return null;
    var clearance = double.infinity;
    for (final (start, end) in edges) {
      final dx = end.dx - start.dx;
      final dy = end.dy - start.dy;
      final lenSq = dx * dx + dy * dy;
      final t = lenSq > 0
          ? (((x - start.dx) * dx + (y - start.dy) * dy) / lenSq).clamp(
              0.0,
              1.0,
            )
          : 0.0;
      final dist = Offset(
        x - start.dx - t * dx,
        y - start.dy - t * dy,
      ).distance;
      if (dist < clearance) clearance = dist;
    }
    final scale = math.min(1.0, clearance / (radius + 0.5));
    final placed = ComicBadgePlacement(
      x: x - width * scale / 2.0,
      y: y - height * scale / 2.0,
      scale: scale,
    );
    if (best == null || placed.scale > best!.scale) best = placed;
    return scale == 1.0 ? placed : null;
  }

  final top = bounds.top + 7.0 + height / 2.0;
  final topLeft = check(bounds.left + 7.0 + width / 2.0, top);
  if (topLeft != null) return topLeft;

  final levels = points.map((p) => p.dy).toSet().toList()..sort();
  final rows = <double>[
    top,
    for (var i = 1; i < levels.length; i++) (levels[i - 1] + levels[i]) / 2.0,
  ]..sort();

  for (final y in rows) {
    final crossings = <double>[];
    for (final (a, b) in edges) {
      if ((a.dy > y) != (b.dy > y)) {
        crossings.add(a.dx + (b.dx - a.dx) * (y - a.dy) / (b.dy - a.dy));
      }
    }
    crossings.sort();
    for (var i = 0; i + 1 < crossings.length; i += 2) {
      final left = crossings[i];
      final mid = (left + crossings[i + 1]) / 2.0;
      final placed = check(math.min(left + radius + 7.0, mid), y) ?? check(mid, y);
      if (placed != null) return placed;
    }
  }
  return best;
}

/// 按图层底→顶与层内统一 [order] 返回页面所有可见绘制项（画布渲染与离线导出共用）。
List<ComicRenderItem> comicRenderItems(ComicPage page) {
  final ready = page.ensureLayers();
  final visibleLayers = <String, (int, ComicLayer)>{};
  var layerPos = 0;
  for (final layer in ready.layers) {
    if (layer.visible) {
      visibleLayers[layer.id] = (layerPos++, layer);
    }
  }

  final items = <(int, ComicRenderItem)>[];
  for (final panel in ready.panels) {
    final entry = visibleLayers[panel.layerId];
    if (entry != null) {
      items.add((
        entry.$1,
        ComicPanelRenderItem(panel: panel, layer: entry.$2, order: panel.order),
      ));
    }
  }
  for (final element in ready.elements) {
    final entry = visibleLayers[element.layerId];
    if (entry != null) {
      items.add((
        entry.$1,
        ComicElementRenderItem(
          element: element,
          layer: entry.$2,
          order: element.order,
        ),
      ));
    }
  }
  for (final stroke in ready.strokes) {
    final entry = visibleLayers[stroke.layerId];
    if (entry != null) {
      items.add((
        entry.$1,
        ComicStrokeRenderItem(
          stroke: stroke,
          layer: entry.$2,
          order: stroke.order,
        ),
      ));
    }
  }

  items.sort((a, b) {
    final layerCmp = a.$1.compareTo(b.$1);
    if (layerCmp != 0) return layerCmp;
    return a.$2.order.compareTo(b.$2.order);
  });
  return items.map((e) => e.$2).toList();
}

/// 计算元素的 2D 仿射变换矩阵（绕中心旋转、倾斜、翻转），等价于 NovelAI Local `comicElementMatrix`。
Matrix4 comicElementMatrix(ComicElement element) {
  const rad = math.pi / 180.0;
  final cosA = math.cos(element.rotationDeg * rad);
  final sinA = math.sin(element.rotationDeg * rad);
  final skX = math.tan(element.skewXDeg * rad);
  final skY = math.tan(element.skewYDeg * rad);
  final fx = element.flipX ? -1.0 : 1.0;
  final fy = element.flipY ? -1.0 : 1.0;

  final a = fx * (cosA * (1.0 + skX * skY) - sinA * skY);
  final b = fx * (sinA * (1.0 + skX * skY) + cosA * skY);
  final c = fy * (cosA * skX - sinA);
  final d = fy * (sinA * skX + cosA);
  final e =
      element.x + element.width / 2.0 - a * element.width / 2.0 - c * element.height / 2.0;
  final f =
      element.y + element.height / 2.0 - b * element.width / 2.0 - d * element.height / 2.0;

  return Matrix4(
    a, b, 0, 0,
    c, d, 0, 0,
    0, 0, 1, 0,
    e, f, 0, 1,
  );
}

// ============================================================================
// 21 种漫画对话框气泡贝塞尔轮廓引擎（0..100 坐标系）
// ============================================================================

List<BezierNode> _ellipseContour(double cx, double cy, double rx, double ry) {
  const k = 0.5522847498307936;
  return [
    BezierNode(
      x: cx,
      y: cy - ry,
      inX: cx - rx * k,
      inY: cy - ry,
      outX: cx + rx * k,
      outY: cy - ry,
      smooth: true,
    ),
    BezierNode(
      x: cx + rx,
      y: cy,
      inX: cx + rx,
      inY: cy - ry * k,
      outX: cx + rx,
      outY: cy + ry * k,
      smooth: true,
    ),
    BezierNode(
      x: cx,
      y: cy + ry,
      inX: cx + rx * k,
      inY: cy + ry,
      outX: cx - rx * k,
      outY: cy + ry,
      smooth: true,
    ),
    BezierNode(
      x: cx - rx,
      y: cy,
      inX: cx - rx,
      inY: cy + ry * k,
      outX: cx - rx,
      outY: cy - ry * k,
      smooth: true,
    ),
  ];
}

/// 获取全部 21 种内置漫画气泡的闭合贝塞尔轮廓（0..100 空间）。
List<List<BezierNode>> comicBalloonContours(ComicSpeechBubblePreset preset) {
  final speech = <BezierNode>[
    const BezierNode(x: 25, y: 76, inX: 25, inY: 76, outX: 9, outY: 70),
    const BezierNode(x: 4, y: 43, inX: 4, inY: 58, outX: 4, outY: 17),
    const BezierNode(x: 50, y: 4, inX: 24, inY: 4, outX: 78, outY: 4),
    const BezierNode(x: 96, y: 43, inX: 96, inY: 18, outX: 96, outY: 69),
    const BezierNode(x: 46, y: 81, inX: 73, inY: 82),
    const BezierNode(x: 18, y: 96),
  ];

  final cloud = <BezierNode>[
    const BezierNode(x: 19, y: 20, inX: 4, inY: 21, outX: 17, outY: 8),
    const BezierNode(x: 44, y: 10, inX: 36, inY: 1, outX: 56, outY: 0),
    const BezierNode(x: 76, y: 17, inX: 72, inY: 5, outX: 92, outY: 13),
    const BezierNode(x: 92, y: 39, inX: 101, inY: 28, outX: 104, outY: 51),
    const BezierNode(x: 83, y: 70, inX: 96, inY: 69, outX: 86, outY: 88),
    const BezierNode(x: 54, y: 86, inX: 65, inY: 97, outX: 40, outY: 101),
    const BezierNode(x: 20, y: 78, inX: 20, inY: 91, outX: 2, outY: 81),
    const BezierNode(x: 9, y: 50, inX: -2, inY: 58, outX: -1, outY: 37),
  ];

  switch (preset) {
    case ComicSpeechBubblePreset.ellipse:
    case ComicSpeechBubblePreset.speedOval:
      return [_ellipseContour(50, 50, 46, 45)];
    case ComicSpeechBubblePreset.caption:
    case ComicSpeechBubblePreset.speed:
      return [
        const [
          BezierNode(x: 4, y: 5),
          BezierNode(x: 96, y: 5),
          BezierNode(x: 96, y: 95),
          BezierNode(x: 4, y: 95),
        ],
      ];
    case ComicSpeechBubblePreset.roundBox:
      return [
        const [
          BezierNode(x: 15, y: 5, inX: 8, inY: 5),
          BezierNode(x: 85, y: 5, inX: 85, inY: 5, outX: 93, outY: 5),
          BezierNode(x: 96, y: 17, inX: 96, inY: 9),
          BezierNode(x: 96, y: 68, inX: 96, inY: 68, outX: 96, outY: 76),
          BezierNode(x: 84, y: 80, inX: 92, inY: 80),
          BezierNode(x: 45, y: 80),
          BezierNode(x: 21, y: 96),
          BezierNode(x: 24, y: 80),
          BezierNode(x: 15, y: 80, inX: 15, inY: 80, outX: 8, outY: 80),
          BezierNode(x: 4, y: 68, inX: 4, inY: 76),
          BezierNode(x: 4, y: 17, inX: 4, inY: 17, outX: 4, outY: 9),
        ],
      ];
    case ComicSpeechBubblePreset.cloud:
      return [cloud];
    case ComicSpeechBubblePreset.thought:
      return [
        cloud
            .map(
              (p) => BezierNode(
                x: p.x * 0.94 + 3,
                y: p.y * 0.8 + 1,
                inX: p.inX * 0.94 + 3,
                inY: p.inY * 0.8 + 1,
                outX: p.outX * 0.94 + 3,
                outY: p.outY * 0.8 + 1,
              ),
            )
            .toList(),
        _ellipseContour(24, 85, 7, 5),
        _ellipseContour(14, 94, 3, 2.5),
      ];
    case ComicSpeechBubblePreset.shout:
    case ComicSpeechBubblePreset.impact:
    case ComicSpeechBubblePreset.burstFine:
    case ComicSpeechBubblePreset.jaggedStar:
      final count = switch (preset) {
        ComicSpeechBubblePreset.burstFine => 60,
        ComicSpeechBubblePreset.jaggedStar => 34,
        ComicSpeechBubblePreset.shout => 28,
        _ => 18,
      };
      return [
        List<BezierNode>.generate(count, (i) {
          final angle = i * math.pi * 2 / count - math.pi / 2;
          final varied = (math.sin(i * 12.9898 + 4.1) + 1) / 2;
          final radius = i.isOdd
              ? switch (preset) {
                  ComicSpeechBubblePreset.impact => 0.58,
                  ComicSpeechBubblePreset.shout => 0.77,
                  ComicSpeechBubblePreset.burstFine => 0.33 + varied * 0.2,
                  _ => 0.72 + varied * 0.08,
                }
              : (preset == ComicSpeechBubblePreset.burstFine ||
                      preset == ComicSpeechBubblePreset.jaggedStar
                  ? 0.82 + varied * 0.18
                  : 1.0);
          return BezierNode(
            x: 50 + math.cos(angle) * 47 * radius,
            y: 50 + math.sin(angle) * 46 * radius,
          );
        }),
      ];
    case ComicSpeechBubblePreset.electric:
      const pts = [
        [12.0, 14.0], [29.0, 9.0], [38.0, 15.0], [53.0, 4.0], [64.0, 12.0],
        [85.0, 9.0], [88.0, 26.0], [97.0, 36.0], [89.0, 51.0], [95.0, 67.0],
        [79.0, 77.0], [56.0, 73.0], [31.0, 96.0], [38.0, 76.0], [17.0, 78.0],
        [13.0, 65.0], [3.0, 52.0], [12.0, 38.0], [6.0, 26.0],
      ];
      return [pts.map((p) => BezierNode(x: p[0], y: p[1])).toList()];
    case ComicSpeechBubblePreset.jaggySmall:
      return [
        const [
          BezierNode(x: 19, y: 5, inX: 23, inY: 25, outX: 28, outY: 16),
          BezierNode(x: 52, y: 11, inX: 39, inY: 15, outX: 65, outY: 15),
          BezierNode(x: 82, y: 3, inX: 72, inY: 15, outX: 74, outY: 26),
          BezierNode(x: 84, y: 42, inX: 78, inY: 34, outX: 88, outY: 45),
          BezierNode(x: 96, y: 48, inX: 94, inY: 48, outX: 84, outY: 52),
          BezierNode(x: 82, y: 91, inX: 80, inY: 71, outX: 68, outY: 87),
          BezierNode(x: 59, y: 94, inX: 65, inY: 88, outX: 55, outY: 86),
          BezierNode(x: 22, y: 94, inX: 36, inY: 89, outX: 23, outY: 74),
          BezierNode(x: 5, y: 51, inX: 20, inY: 61, outX: 23, outY: 49),
        ],
      ];
    case ComicSpeechBubblePreset.jaggyWide:
      return [
        const [
          BezierNode(x: 5, y: 5, inX: 19, inY: 22, outX: 23, outY: 21),
          BezierNode(x: 47, y: 6, inX: 33, inY: 16, outX: 53, outY: 17),
          BezierNode(x: 74, y: 5, inX: 62, inY: 19, outX: 77, outY: 14),
          BezierNode(x: 95, y: 7, inX: 88, inY: 15, outX: 84, outY: 31),
          BezierNode(x: 96, y: 50, inX: 84, inY: 40, outX: 84, outY: 62),
          BezierNode(x: 96, y: 94, inX: 85, inY: 77, outX: 81, outY: 85),
          BezierNode(x: 57, y: 95, inX: 71, inY: 85, outX: 45, outY: 85),
          BezierNode(x: 5, y: 94, inX: 29, inY: 85, outX: 19, outY: 74),
          BezierNode(x: 4, y: 48, inX: 16, inY: 58, outX: 19, outY: 32),
        ],
      ];
    case ComicSpeechBubblePreset.announcement:
      return [
        const [
          BezierNode(x: 4, y: 13, inX: 11, inY: 37, outX: 15, outY: 18),
          BezierNode(x: 23, y: 15, inX: 18, inY: 18),
          BezierNode(x: 23, y: 3),
          BezierNode(x: 41, y: 16),
          BezierNode(x: 77, y: 16, inX: 59, inY: 19),
          BezierNode(x: 92, y: 4),
          BezierNode(x: 86, y: 25),
          BezierNode(x: 96, y: 24),
          BezierNode(x: 89, y: 49, inX: 91, inY: 37, outX: 90, outY: 63),
          BezierNode(x: 98, y: 73),
          BezierNode(x: 84, y: 72),
          BezierNode(x: 87, y: 96),
          BezierNode(x: 69, y: 88, inX: 75, inY: 89, outX: 51, outY: 85),
          BezierNode(x: 10, y: 94, inX: 28, inY: 89, outX: 16, outY: 71),
          BezierNode(x: 3, y: 66),
          BezierNode(x: 13, y: 54, inX: 11, inY: 60, outX: 12, outY: 37),
        ],
      ];
    case ComicSpeechBubblePreset.whisperOval:
      return [_ellipseContour(50, 50, 42, 46)];
    case ComicSpeechBubblePreset.vibration:
    case ComicSpeechBubblePreset.mumble:
      final count = preset == ComicSpeechBubblePreset.vibration ? 24 : 16;
      final pts = List<Offset>.generate(count, (i) {
        final angle = i * math.pi * 2 / count - math.pi / 2;
        final radius = preset == ComicSpeechBubblePreset.vibration
            ? (i.isOdd ? 0.92 : 1.0)
            : 0.96 + math.sin(i * 2.3) * 0.045;
        final rx = preset == ComicSpeechBubblePreset.mumble ? 38.0 : 45.0;
        return Offset(
          50 + math.cos(angle) * rx * radius,
          50 + math.sin(angle) * 46 * radius,
        );
      });
      return [
        List<BezierNode>.generate(count, (i) {
          final p = pts[i];
          final prev = pts[(i + count - 1) % count];
          final next = pts[(i + 1) % count];
          return BezierNode(
            x: p.dx,
            y: p.dy,
            inX: p.dx - (next.dx - prev.dx) / 6,
            inY: p.dy - (next.dy - prev.dy) / 6,
            outX: p.dx + (next.dx - prev.dx) / 6,
            outY: p.dy + (next.dy - prev.dy) / 6,
            smooth: true,
          );
        }),
      ];
    case ComicSpeechBubblePreset.speechRight:
      return [
        speech
            .map(
              (p) => BezierNode(
                x: 100 - p.x,
                y: p.y,
                inX: 100 - p.inX,
                inY: p.inY,
                outX: 100 - p.outX,
                outY: p.outY,
              ),
            )
            .toList(),
      ];
    case ComicSpeechBubblePreset.speech:
    case ComicSpeechBubblePreset.whisper:
      return [speech];
  }
}

/// 将 [SpeechBubbleSpec] 转为指定像素尺寸 `(width, height)` 的 Flutter [Path] 列表。
List<Path> buildSpeechBubblePaths(SpeechBubbleSpec spec, Size size) {
  final rawContours =
      spec.customContours ?? comicBalloonContours(spec.preset);
  final contours = _applyTailOverride(rawContours, spec);
  final sx = size.width / 100.0;
  final sy = size.height / 100.0;
  return contours.map((contour) {
    final path = Path();
    if (contour.length < 3) return path;
    path.moveTo(contour.first.x * sx, contour.first.y * sy);
    for (var i = 0; i < contour.length; i++) {
      final curr = contour[i];
      final next = contour[(i + 1) % contour.length];
      path.cubicTo(
        curr.outX * sx,
        curr.outY * sy,
        next.inX * sx,
        next.inY * sy,
        next.x * sx,
        next.y * sy,
      );
    }
    path.close();
    return path;
  }).toList();
}

/// 合并气泡所有轮廓为单一 [Path]（便于命中测试与剪裁）。
Path buildSpeechBubblePath(SpeechBubbleSpec spec, Size size) {
  final combined = Path();
  for (final p in buildSpeechBubblePaths(spec, size)) {
    combined.addPath(p, Offset.zero);
  }
  return combined;
}

List<List<BezierNode>> _applyTailOverride(
  List<List<BezierNode>> contours,
  SpeechBubbleSpec spec,
) {
  if (spec.tailTip == null || contours.isEmpty) return contours;
  final tip = spec.tailTip!;
  // 对带尾部的默认预设（speech / speechRight / whisper / roundBox）直接改写尾尖节点。
  if (spec.customContours == null) {
    final primary = List<BezierNode>.from(contours.first);
    int? tipIndex;
    if (spec.preset == ComicSpeechBubblePreset.speech ||
        spec.preset == ComicSpeechBubblePreset.speechRight ||
        spec.preset == ComicSpeechBubblePreset.whisper) {
      tipIndex = 5;
    } else if (spec.preset == ComicSpeechBubblePreset.roundBox) {
      tipIndex = 6;
    }
    if (tipIndex != null && tipIndex < primary.length) {
      primary[tipIndex] = BezierNode(x: tip.dx, y: tip.dy);
      if (spec.tailRootA != null && tipIndex > 0) {
        final a = spec.tailRootA!;
        final orig = primary[tipIndex - 1];
        primary[tipIndex - 1] = orig.copyWith(x: a.dx, y: a.dy);
      }
      if (spec.tailRootB != null) {
        final b = spec.tailRootB!;
        final nextIdx = (tipIndex + 1) % primary.length;
        final orig = primary[nextIdx];
        primary[nextIdx] = orig.copyWith(x: b.dx, y: b.dy);
      }
      return [primary, ...contours.skip(1)];
    }
  }
  return contours;
}

/// 生成气泡内的确定性 84 条集中射线路径（与 NovelAI Local `balloonShape` 算法一致）。
Path buildBubbleSpeedLinesPath(
  ComicSpeechBubblePreset preset,
  Size size,
  double strokeWidth,
) {
  final path = Path();
  final sx = size.width / 100.0;
  final sy = size.height / 100.0;
  final isRect = preset == ComicSpeechBubblePreset.speed;
  for (var i = 0; i < 84; i++) {
    final varied = (math.sin(i * 12.9898 + 7.23) + 1) / 2;
    final angle = (i + varied * 0.55) * math.pi * 2 / 84;
    final cosA = math.cos(angle);
    final sinA = math.sin(angle);
    final edge = isRect
        ? 50.0 / math.max(cosA.abs(), sinA.abs())
        : 48.0;
    final length = 0.24 + ((math.sin(i * 4.73) + 1) / 2) * 0.38;
    final tip = edge * (1 - length);
    final base = (0.12 + varied * 0.75) * math.max(1.0, strokeWidth) / 2.0;
    final x = 50.0 + cosA * (edge + 2.0);
    final y = 50.0 + sinA * (edge + 2.0);
    path.moveTo((x - sinA * base) * sx, (y + cosA * base) * sy);
    path.lineTo((50.0 + cosA * tip) * sx, (50.0 + sinA * tip) * sy);
    path.lineTo((x + sinA * base) * sx, (y - cosA * base) * sy);
    path.close();
  }
  return path;
}

/// De Casteljau 中点拆分气泡贝塞尔曲线，增加节点且完全保持原轮廓。
List<BezierNode> splitComicBalloonCurve(List<BezierNode> contour, int index) {
  final pts = List<BezierNode>.from(contour);
  final start = pts[index];
  final nextIdx = (index + 1) % pts.length;
  final end = pts[nextIdx];
  final ax = (start.x + start.outX) / 2, ay = (start.y + start.outY) / 2;
  final bx = (start.outX + end.inX) / 2, by = (start.outY + end.inY) / 2;
  final cx = (end.inX + end.x) / 2, cy = (end.inY + end.y) / 2;
  final dx = (ax + bx) / 2, dy = (ay + by) / 2;
  final ex = (bx + cx) / 2, ey = (by + cy) / 2;
  final middle = BezierNode(
    x: (dx + ex) / 2,
    y: (dy + ey) / 2,
    inX: dx,
    inY: dy,
    outX: ex,
    outY: ey,
    smooth: true,
  );
  pts[index] = start.copyWith(outX: ax, outY: ay);
  pts[nextIdx] = end.copyWith(inX: cx, inY: cy);
  pts.insert(index + 1, middle);
  return pts;
}

/// 移动气泡曲线锚点或控制柄（[handle]: `'anchor' | 'in' | 'out'`）。
List<List<BezierNode>> moveComicBalloonPoint(
  List<List<BezierNode>> contours, {
  required int contourIndex,
  required int nodeIndex,
  required String handle,
  required Offset position,
  bool separate = false,
}) {
  final isAnchor = handle == 'anchor';
  final x = position.dx.clamp(isAnchor ? 0.0 : -20.0, isAnchor ? 100.0 : 120.0);
  final y = position.dy.clamp(isAnchor ? 0.0 : -20.0, isAnchor ? 100.0 : 120.0);
  return [
    for (var ci = 0; ci < contours.length; ci++)
      if (ci != contourIndex)
        contours[ci]
      else
        [
          for (var ni = 0; ni < contours[ci].length; ni++)
            if (ni != nodeIndex)
              contours[ci][ni]
            else
              () {
                final pt = contours[ci][ni];
                if (isAnchor) {
                  final dx = x - pt.x;
                  final dy = y - pt.y;
                  return pt.copyWith(
                    x: x,
                    y: y,
                    inX: pt.inX + dx,
                    inY: pt.inY + dy,
                    outX: pt.outX + dx,
                    outY: pt.outY + dy,
                  );
                }
                final isIn = handle == 'in';
                var changed = pt.copyWith(
                  inX: isIn ? x : pt.inX,
                  inY: isIn ? y : pt.inY,
                  outX: isIn ? pt.outX : x,
                  outY: isIn ? pt.outY : y,
                  smooth: separate ? false : pt.smooth,
                );
                if (changed.smooth) {
                  final oppX = isIn ? pt.outX : pt.inX;
                  final oppY = isIn ? pt.outY : pt.inY;
                  final oppLen = Offset(oppX - pt.x, oppY - pt.y).distance;
                  final dist = Offset(x - pt.x, y - pt.y).distance;
                  if (dist > _eps) {
                    final nx = pt.x - (x - pt.x) * oppLen / dist;
                    final ny = pt.y - (y - pt.y) * oppLen / dist;
                    changed = isIn
                        ? changed.copyWith(outX: nx, outY: ny)
                        : changed.copyWith(inX: nx, inY: ny);
                  }
                }
                return changed;
              }(),
        ],
  ];
}
