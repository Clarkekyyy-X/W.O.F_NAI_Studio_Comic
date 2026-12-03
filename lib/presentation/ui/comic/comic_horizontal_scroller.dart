import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';

/// Windows 桌面端友好横向滚动行为：允许鼠标左键直接按住拖拽，且保留单击按钮不误触。
class _ComicDesktopHorizontalScrollBehavior extends MaterialScrollBehavior {
  const _ComicDesktopHorizontalScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
    PointerDeviceKind.unknown,
  };

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}

/// 漫画工作台统一桌面端横向滚动容器。
///
/// 彻底解决 Flutter Desktop 横向胶囊栏/预设条「无法鼠标拖拽、无法滚轮横滚、不知后方还有选项」问题：
/// 1. 覆写 `ScrollBehavior.dragDevices` 包含 `PointerDeviceKind.mouse`，支持鼠标左键直接横向拖拽（走手势竞技场，不误伤单击）；
/// 2. 捕获垂直鼠标滚轮 `scrollDelta.dy`（兼容横向触控板 `dx`）自动转为横向滚动，并用 `pointerSignalResolver` 拦截穿透；
/// 3. 左右存在溢出时自动浮现克制的 WOF 风格边缘渐隐 + 可点击 `‹` / `›` 步进小箭头（默认平滑步进 `140px`）。
class ComicHorizontalScroller extends StatefulWidget {
  const ComicHorizontalScroller({
    super.key,
    required this.builder,
    this.controller,
    this.step = 140.0,
    this.showEdgeArrows = true,
    this.fadeColor,
    this.arrowButtonWidth = 22.0,
    this.fadeWidth = 28.0,
  });

  /// 快捷构造：横向 `ListView` 胶囊条。
  factory ComicHorizontalScroller.list({
    Key? key,
    required List<Widget> children,
    EdgeInsetsGeometry? padding,
    ScrollController? controller,
    double step = 140.0,
    bool showEdgeArrows = true,
    Color? fadeColor,
    double arrowButtonWidth = 22.0,
    double fadeWidth = 28.0,
  }) {
    return ComicHorizontalScroller(
      key: key,
      controller: controller,
      step: step,
      showEdgeArrows: showEdgeArrows,
      fadeColor: fadeColor,
      arrowButtonWidth: arrowButtonWidth,
      fadeWidth: fadeWidth,
      builder: (context, ctrl) => ListView(
        controller: ctrl,
        primary: false,
        scrollDirection: Axis.horizontal,
        padding: padding,
        children: children,
      ),
    );
  }

  /// 快捷构造：横向 `SingleChildScrollView` 工具条。
  factory ComicHorizontalScroller.child({
    Key? key,
    required Widget child,
    EdgeInsetsGeometry? padding,
    ScrollController? controller,
    double step = 140.0,
    bool showEdgeArrows = true,
    Color? fadeColor,
    double arrowButtonWidth = 22.0,
    double fadeWidth = 28.0,
  }) {
    return ComicHorizontalScroller(
      key: key,
      controller: controller,
      step: step,
      showEdgeArrows: showEdgeArrows,
      fadeColor: fadeColor,
      arrowButtonWidth: arrowButtonWidth,
      fadeWidth: fadeWidth,
      builder: (context, ctrl) => SingleChildScrollView(
        controller: ctrl,
        primary: false,
        scrollDirection: Axis.horizontal,
        padding: padding,
        child: child,
      ),
    );
  }

  final Widget Function(BuildContext context, ScrollController controller)
  builder;
  final ScrollController? controller;
  final double step;
  final bool showEdgeArrows;

  /// 左右边缘渐隐底色；默认取 `context.ui.panel`，透明浮条可传 `Colors.transparent`。
  final Color? fadeColor;
  final double arrowButtonWidth;
  final double fadeWidth;

  @override
  State<ComicHorizontalScroller> createState() =>
      _ComicHorizontalScrollerState();
}

class _ComicHorizontalScrollerState extends State<ComicHorizontalScroller> {
  static const _desktopBehavior = _ComicDesktopHorizontalScrollBehavior();

  ScrollController? _ownedController;
  bool _canScrollLeft = false;
  bool _canScrollRight = false;
  bool _refreshScheduled = false;

  ScrollController get _ctrl => widget.controller ?? _ownedController!;

  @override
  void initState() {
    super.initState();
    if (widget.controller == null) {
      _ownedController = ScrollController();
    }
    _ctrl.addListener(_refreshMetrics);
    _scheduleRefresh();
  }

  @override
  void didUpdateWidget(ComicHorizontalScroller oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      (oldWidget.controller ?? _ownedController)?.removeListener(
        _refreshMetrics,
      );
      if (widget.controller == null && _ownedController == null) {
        _ownedController = ScrollController();
      } else if (widget.controller != null && _ownedController != null) {
        _ownedController!.dispose();
        _ownedController = null;
      }
      _ctrl.addListener(_refreshMetrics);
    }
    _scheduleRefresh();
  }

  @override
  void dispose() {
    _ctrl.removeListener(_refreshMetrics);
    _ownedController?.dispose();
    super.dispose();
  }

  void _scheduleRefresh() {
    if (_refreshScheduled) return;
    _refreshScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshScheduled = false;
      _refreshMetrics();
    });
  }

  void _refreshMetrics() {
    if (!mounted || !_ctrl.hasClients) return;
    final pos = _ctrl.position;
    if (!pos.hasContentDimensions) return;
    final canLeft = pos.extentBefore > 1.0;
    final canRight = pos.extentAfter > 1.0;
    if (canLeft == _canScrollLeft && canRight == _canScrollRight) return;
    setState(() {
      _canScrollLeft = canLeft;
      _canScrollRight = canRight;
    });
  }

  bool _onMetricsNotification(ScrollMetricsNotification notification) {
    if (notification.depth != 0) return false;
    _scheduleRefresh();
    return false;
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    if (!_ctrl.hasClients) return;
    final pos = _ctrl.position;
    if (!pos.hasContentDimensions || pos.maxScrollExtent <= 0.5) return;

    final dx = event.scrollDelta.dx;
    final dy = event.scrollDelta.dy;
    // 若水平触控板已发 dx，内层水平 Scrollable 会自行处理；
    // 这里专门捕获 Windows 桌面最常见的普通垂直滚轮 dy，并兜底纯 dx。
    final rawDelta = dy.abs() >= dx.abs() ? dy : dx;
    if (rawDelta.abs() < 0.01) return;

    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      if (!mounted || !_ctrl.hasClients) return;
      final p = _ctrl.position;
      if (!p.hasContentDimensions) return;
      final target = (p.pixels + rawDelta).clamp(
        p.minScrollExtent,
        p.maxScrollExtent,
      );
      if ((target - p.pixels).abs() > 0.1) {
        _ctrl.jumpTo(target);
      }
    });
  }

  void _stepBy(double delta) {
    if (!_ctrl.hasClients) return;
    final p = _ctrl.position;
    if (!p.hasContentDimensions) return;
    final target = (p.pixels + delta).clamp(
      p.minScrollExtent,
      p.maxScrollExtent,
    );
    _ctrl.animateTo(
      target,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final baseFade = widget.fadeColor ?? c.panel;
    final showFade = baseFade.a > 0.01;

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerSignal: _onPointerSignal,
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: _onMetricsNotification,
        child: ScrollConfiguration(
          behavior: _desktopBehavior,
          child: Stack(
            children: [
              widget.builder(context, _ctrl),
              if (widget.showEdgeArrows && _canScrollLeft)
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  child: _EdgeScrollAffordance(
                    isLeft: true,
                    fadeColor: baseFade,
                    showFade: showFade,
                    fadeWidth: widget.fadeWidth,
                    buttonWidth: widget.arrowButtonWidth,
                    onTap: () => _stepBy(-math.max(48.0, widget.step)),
                  ),
                ),
              if (widget.showEdgeArrows && _canScrollRight)
                Positioned(
                  right: 0,
                  top: 0,
                  bottom: 0,
                  child: _EdgeScrollAffordance(
                    isLeft: false,
                    fadeColor: baseFade,
                    showFade: showFade,
                    fadeWidth: widget.fadeWidth,
                    buttonWidth: widget.arrowButtonWidth,
                    onTap: () => _stepBy(math.max(48.0, widget.step)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EdgeScrollAffordance extends StatelessWidget {
  const _EdgeScrollAffordance({
    required this.isLeft,
    required this.fadeColor,
    required this.showFade,
    required this.fadeWidth,
    required this.buttonWidth,
    required this.onTap,
  });

  final bool isLeft;
  final Color fadeColor;
  final bool showFade;
  final double fadeWidth;
  final double buttonWidth;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final width = math.max(fadeWidth, buttonWidth);

    return SizedBox(
      width: width,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (showFade)
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: isLeft
                        ? Alignment.centerLeft
                        : Alignment.centerRight,
                    end: isLeft ? Alignment.centerRight : Alignment.centerLeft,
                    colors: [
                      fadeColor.withValues(alpha: 0.96),
                      fadeColor.withValues(alpha: 0.72),
                      fadeColor.withValues(alpha: 0.0),
                    ],
                    stops: const [0.0, 0.55, 1.0],
                  ),
                ),
              ),
            ),
          Align(
            alignment: isLeft ? Alignment.centerLeft : Alignment.centerRight,
            child: Tooltip(
              message: isLeft ? '向左滚动' : '向右滚动',
              waitDuration: const Duration(milliseconds: 500),
              child: UiPressable(
                onTap: onTap,
                builder: (_, hover) => Container(
                  width: buttonWidth,
                  height: 22,
                  margin: EdgeInsets.only(
                    left: isLeft ? 2 : 0,
                    right: isLeft ? 0 : 2,
                  ),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: hover
                        ? c.hover
                        : c.raised.withValues(alpha: showFade ? 0.92 : 0.86),
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(
                      color: hover ? c.accent : c.line.withValues(alpha: 0.9),
                    ),
                  ),
                  child: UiGlyph(
                    isLeft ? UiGlyphs.chevronLeft : UiGlyphs.chevronRight,
                    size: 11,
                    strokeWidth: 2.0,
                    color: hover ? c.ink : c.muted,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
