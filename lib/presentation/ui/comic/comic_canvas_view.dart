import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../../../core/comic/comic_geometry.dart';
import '../../../core/comic/comic_overview_layout.dart';
import '../../../core/comic/comic_page_render_engine.dart';
import '../../../core/comic/comic_templates.dart';
import '../../../data/models/comic/comic_models.dart';
import '../../../data/services/comic/comic_font_repository.dart';
import '../../screens/generation/widgets/canvas/canvas_pixel_background.dart';
import '../../screens/generation/widgets/canvas/generation_canvas_controller.dart';
import '../../widgets/common/studio_glass_surface.dart';
import '../../widgets/navigation/window_chrome_layout.dart';
import '../channel/channel_contract.dart';
import '../channel/channel_layer.dart';
import '../gen/gen_format.dart';
import '../gen/gen_parts.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_keycap.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_slider.dart';
import '../kit/ui_text.dart';
import '../kit/ui_tip.dart';
import 'comic_color_picker.dart';
import 'comic_font_picker.dart';
import 'comic_horizontal_scroller.dart';
import 'comic_page_painter.dart';
import 'comic_ui_contract.dart';

const _uuid = Uuid();

enum _DragKind {
  none,
  pan,
  overviewDragPage,
  movePanel,
  panelVertex,
  panelEdge,
  panelRotate,
  adjustPanelImage,
  moveElement,
  elementResize,
  elementRotate,
  bubbleTail,
  cut,
  newPanel,
  drawStroke,
  characterMarker,
}

enum _TransitionPhase { none, enteringPageEdit, exitingToOverview }

/// 漫画工作台自定义线性图标路径（对齐 `UiGlyph` 24×24 圆头圆角规范）。
abstract final class ComicGlyphs {
  static const pointer = 'M5 3l6.5 17 2.4-6.1L20 11.5z';
  static const frame = 'M4 5h16v14H4z';
  static const overlayFrame = 'M4 4h11v11H4zM9 9h11v11H9z';
  static const textT = 'M5 6h14M12 6v13M9 19h6';
  static const sticker =
      'M15.5 3H5a2 2 0 00-2 2v14a2 2 0 002 2h14a2 2 0 002-2V8.5L15.5 3zM15 3v6h6';
  static const eraser =
      'M7 20h13M4.5 14.5l8.8-8.8a2 2 0 012.8 0l3.2 3.2a2 2 0 010 2.8L11.5 19.5a2 2 0 01-2.8 0l-4.2-4.2a1.1 1.1 0 010-.8z';
  static const hand =
      'M8 13V6a1.5 1.5 0 013 0v5M11 11V5a1.5 1.5 0 013 0v6M14 11V6.5a1.5 1.5 0 013 0V13M17 11.5a1.5 1.5 0 013 0V15a6 6 0 01-6 6h-2a6 6 0 01-5.2-3l-2.3-4a1.5 1.5 0 012.5-1.6L8 13';
  static const redo = 'M15 14l5-5-5-5M20 9H9a5 5 0 000 10h3';
  static const magnet = 'M6 4v8a6 6 0 0012 0V4M6 8h3M15 8h3';
  static const crop = 'M6 2v14a2 2 0 002 2h14M18 22V8a2 2 0 00-2-2H2';
  static const flipH = 'M12 3v18M8 7l-4 5 4 5zM16 7l4 5-4 5z';
  static const flipV = 'M3 12h18M7 8l5-4 5 4zM7 16l5 4 5-4z';
  static const exportIcon =
      'M12 15V4M7 9l5-5 5 5M4 17v2a2 2 0 002 2h12a2 2 0 002-2v-2';
  static const templateGrid = 'M4 4h16v6H4zM4 13h7v7H4zM14 13h6v7h-6z';
  static const overviewGrid =
      'M3 4h5v6H3zM9.5 4h5v6h-5zM16 4h5v6h-5zM3 14h5v6H3zM9.5 14h5v6h-5zM16 14h5v6h-5z';
  static const resetGrid =
      'M4 5h6v5H4zM14 5h6v5h-6zM4 14h6v5H4zM14 14h6v5h-6zM12 2v20';
}

/// 完整交互式无限画布漫画舞台：
/// - 共享统一世界坐标系与 WOF 原生视觉通道（`ChannelBackdrop` / `CanvasPixelBackgroundPainter`）；
/// - 支持「多页横向逐排总览（默认每排 10 页）+ 单击平滑放大进分页编辑 + 长按拖拽重排/自由定位」；
/// - 分页工作模式完整保留全部原版漫画编辑工具与悬浮浮岛。
class ComicCanvasView extends StatefulWidget {
  const ComicCanvasView({
    super.key,
    required this.state,
    required this.callbacks,
    this.cameraNotifier,
    this.onStaticPagePaint,
    this.onDraftLayerPaint,
    this.onOverlayPaint,
    this.onChromeBuild,
  });

  final ComicCanvasUiState state;
  final ComicCanvasCallbacks callbacks;

  /// 外部视觉通道宿主可传入此通知器；画布平移、缩放或平滑镜头动画每一帧均实时写入
  /// `ChannelCamera(offset, scale)`，零整页重建驱动全窗口 GPU/ASCII 视觉通道联动。
  final ValueNotifier<ChannelCamera>? cameraNotifier;

  /// 仅用于性能基准测试统计各隔离层重绘与外层工具栏重建次数（生产环境为 null，零开销）。
  @visibleForTesting
  final VoidCallback? onStaticPagePaint;
  @visibleForTesting
  final VoidCallback? onDraftLayerPaint;
  @visibleForTesting
  final VoidCallback? onOverlayPaint;
  @visibleForTesting
  final VoidCallback? onChromeBuild;

  @override
  State<ComicCanvasView> createState() => _ComicCanvasViewState();
}

class _ComicCanvasViewState extends State<ComicCanvasView>
    with SingleTickerProviderStateMixin {
  final _focusNode = FocusNode(debugLabel: 'comic-canvas');
  final _canvasKey = GlobalKey();

  // 统一无限画布世界相机：screen = world * _scale + _pan
  // 通过 _cameraTick 局部驱动相机视口与缩放读数，平移/缩放期间 0 次触发顶部/左侧/底部/属性卡重建。
  double _scale = 0.55;
  Offset _pan = Offset.zero;
  final ValueNotifier<int> _cameraTick = ValueNotifier<int>(0);
  bool _isCameraInteracting = false;
  Timer? _cameraIdleTimer;
  Size _viewportSize = Size.zero;
  bool _hasInitialFit = false;
  String? _fittedPageId;
  Size? _fittedPageSize;
  ComicViewMode? _lastHandledMode;

  // 总览布局缓存：仅在页面几何列表或每排列数变化时重算，避免 build/hover 每帧重复计算。
  ComicOverviewLayout? _cachedLayout;
  List<ComicPage>? _cachedLayoutPages;
  int _cachedLayoutColumns = -1;

  // 平滑镜头过渡动画（总览 ⇄ 分页精编，~280ms easeOutCubic）
  late final AnimationController _cameraAnimCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  );
  Offset _animFromPan = Offset.zero;
  Offset _animToPan = Offset.zero;
  double _animFromScale = 0.55;
  double _animToScale = 0.55;
  _TransitionPhase _transitionPhase = _TransitionPhase.none;
  Offset? _savedOverviewPan;
  double? _savedOverviewScale;

  // 实时交互暂态（分页精编 + 平移）
  _DragKind _dragKind = _DragKind.none;
  Offset _dragStartViewport = Offset.zero;
  Offset _dragStartPage = Offset.zero;
  Offset _panStart = Offset.zero;
  int _handleIndex = -1;
  ComicPanel? _originPanel;
  ComicPanel? _draftPanel;
  ComicElement? _originElement;
  ComicElement? _draftElement;
  List<ComicSnapGuide> _snapGuides = const [];
  Offset? _cutStart;
  Offset? _cutEnd;
  ComicCutHit? _cutHoverHit;
  Rect? _draftPanelRect;
  ComicStroke? _liveStroke;
  String? _draggingCharId;
  bool _spaceDown = false;
  DateTime? _lastTapTime;
  String? _lastTapTargetId;

  // 总览模式专属指针状态机（240ms 长按判定，长按绝不触发单击进入编辑！）
  static const _longPressDuration = Duration(milliseconds: 240);
  static const _dragSlopPx = 6.0;
  Timer? _overviewLongPressTimer;
  String? _overviewDownPageId;
  bool _overviewDownAddCard = false;
  Offset _overviewDownViewport = Offset.zero;
  Offset _overviewDragPointerOffsetWorld = Offset.zero;
  bool _overviewLongPressTriggered = false;
  String? _draggingOverviewPageId;
  Offset? _draggingOverviewOriginTopLeft;
  Offset? _draggingOverviewWorldTopLeft;
  ComicOverviewDropResult? _overviewDropResult;
  String? _hoveredOverviewPageId;
  bool _hoveredAddCard = false;

  // 按住 Tab 高亮全部分镜编号（像游戏计分板 + Windows Display 识别序号）
  bool _tabOverlayActive = false;

  // 右下角操作指南微卡本地兜底状态（当外部未提供 onToggleGuideCard 时仍可独立折叠）
  bool? _localGuideExpanded;

  // 画布吸管一次性取色态（通过 _eyedropperPreview 局部更新浮标，移动鼠标 0 次 rebuild 主画布）
  bool _eyedropperActive = false;
  ValueChanged<Color>? _eyedropperOnPicked;
  final ValueNotifier<({Offset? viewport, Color color})> _eyedropperPreview =
      ValueNotifier((viewport: null, color: const Color(0xFF111111)));
  ByteData? _eyedropperRgba;
  int _eyedropperWidth = 0;
  int _eyedropperHeight = 0;

  // 模板库拖放到总览画布的实时落点预览态
  ComicTemplate? _draggingTemplateHover;
  ComicOverviewDropResult? _templateDropPreview;

  @override
  void initState() {
    super.initState();
    _cameraAnimCtrl.addListener(_onCameraAnimTick);
    _cameraAnimCtrl.addStatusListener(_onCameraAnimStatus);
    _focusNode.addListener(_onFocusChanged);
  }

  void _onFocusChanged() {
    if (!_focusNode.hasFocus && _tabOverlayActive && mounted) {
      setState(() => _tabOverlayActive = false);
    }
  }

  @override
  void dispose() {
    _overviewLongPressTimer?.cancel();
    _cameraIdleTimer?.cancel();
    _cameraTick.dispose();
    _eyedropperPreview.dispose();
    _cameraAnimCtrl.removeListener(_onCameraAnimTick);
    _cameraAnimCtrl.removeStatusListener(_onCameraAnimStatus);
    _cameraAnimCtrl.dispose();
    _focusNode.removeListener(_onFocusChanged);
    _focusNode.dispose();
    super.dispose();
  }

  void _bumpCameraTick() {
    _cameraTick.value++;
  }

  void _markCameraInteracting() {
    _isCameraInteracting = true;
    _cameraIdleTimer?.cancel();
    _cameraIdleTimer = Timer(const Duration(milliseconds: 120), () {
      if (!mounted) return;
      if (_dragKind == _DragKind.pan || _cameraAnimCtrl.isAnimating) return;
      if (_isCameraInteracting) {
        _isCameraInteracting = false;
        _bumpCameraTick();
      }
    });
  }

  void _onCameraAnimTick() {
    final t = Curves.easeOutCubic.transform(_cameraAnimCtrl.value);
    final nextScale = _animFromScale + (_animToScale - _animFromScale) * t;
    final nextPan = Offset.lerp(_animFromPan, _animToPan, t) ?? _animToPan;
    _scale = nextScale;
    _pan = nextPan;
    _isCameraInteracting = true;
    _bumpCameraTick();
    _pushCameraNotifier();
  }

  void _onCameraAnimStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed ||
        status == AnimationStatus.dismissed) {
      if (mounted) {
        final changed =
            _transitionPhase != _TransitionPhase.none || _isCameraInteracting;
        _transitionPhase = _TransitionPhase.none;
        _isCameraInteracting = false;
        if (changed) _bumpCameraTick();
      }
    }
  }

  void _pushCameraNotifier() {
    final notifier = widget.cameraNotifier;
    if (notifier == null) return;
    final next = ChannelCamera(offset: _pan, scale: _scale);
    if (notifier.value != next) {
      notifier.value = next;
    }
  }

  void _setCameraImmediate(Offset pan, double scale) {
    if (_cameraAnimCtrl.isAnimating) {
      _cameraAnimCtrl.stop();
      _transitionPhase = _TransitionPhase.none;
    }
    if ((_pan - pan).distanceSquared < 1e-8 && (_scale - scale).abs() < 1e-8) {
      return;
    }
    _pan = pan;
    _scale = scale;
    _markCameraInteracting();
    _bumpCameraTick();
    _pushCameraNotifier();
  }

  void _animateCameraTo(
    Offset targetPan,
    double targetScale, {
    _TransitionPhase phase = _TransitionPhase.none,
    bool animate = true,
  }) {
    final reduce =
        !animate ||
        (mounted && MediaQuery.maybeDisableAnimationsOf(context) == true);
    if (reduce) {
      _cameraAnimCtrl.stop();
      _pan = targetPan;
      _scale = targetScale;
      _transitionPhase = _TransitionPhase.none;
      _isCameraInteracting = false;
      _bumpCameraTick();
      _pushCameraNotifier();
      return;
    }
    _animFromPan = _pan;
    _animFromScale = _scale;
    _animToPan = targetPan;
    _animToScale = targetScale;
    _transitionPhase = phase;
    _isCameraInteracting = true;
    _bumpCameraTick();
    _cameraAnimCtrl.forward(from: 0.0);
  }

  bool _sameOverviewLayoutInputs(List<ComicPage> a, List<ComicPage> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final pa = a[i];
      final pb = b[i];
      if (pa.id != pb.id ||
          pa.width != pb.width ||
          pa.height != pb.height ||
          pa.order != pb.order ||
          pa.canvasPosition != pb.canvasPosition) {
        return false;
      }
    }
    return true;
  }

  ComicOverviewLayout _computeLayout([ComicCanvasUiState? s]) {
    final st = s ?? widget.state;
    final pages = st.effectivePages;
    final cols = st.overviewColumns;
    final cached = _cachedLayout;
    final cachedPages = _cachedLayoutPages;
    if (cached != null &&
        cachedPages != null &&
        _cachedLayoutColumns == cols &&
        _sameOverviewLayoutInputs(cachedPages, pages)) {
      _cachedLayoutPages = pages;
      return cached;
    }
    final next = computeComicOverviewLayout(pages, columnsPerRow: cols);
    _cachedLayout = next;
    _cachedLayoutPages = pages;
    _cachedLayoutColumns = cols;
    return next;
  }

  Offset _activePageOrigin([ComicOverviewLayout? layout]) {
    final l = layout ?? _computeLayout();
    return l.slotForPage(widget.state.page.id)?.rect.topLeft ?? Offset.zero;
  }

  ComicPage get _effectivePage {
    var page = widget.state.page;
    if (_draftPanel != null) {
      page = page.copyWith(
        panels: [
          for (final p in page.panels)
            if (p.id == _draftPanel!.id) _draftPanel! else p,
        ],
      );
    }
    if (_draftElement != null) {
      page = page.copyWith(
        elements: [
          for (final e in page.elements)
            if (e.id == _draftElement!.id) _draftElement! else e,
        ],
      );
    }
    return page;
  }

  bool get _isOverview => widget.state.viewMode == ComicViewMode.overview;

  double get _minScale => _isOverview ? 0.08 : 0.14;
  double get _maxScale => _isOverview ? 2.5 : 5.0;

  /// 计算当前分页模式下 `Ctrl+滚轮` 缩小时无缝退回多页总览的缩放阈值（常规页为 35%）。
  double _pageZoomOutExitThreshold(ComicOverviewLayout layout, ComicPage page) {
    if (_viewportSize.width <= 40 || _viewportSize.height <= 40) return 0.35;
    final fitScale = _computePageEditFit(_viewportSize, layout, page.id).$2;
    return math.min(0.35, fitScale * 0.55);
  }

  /// 开启一次性画布吸管模式：离屏光栅化当前漫画页供实时像素取色。
  Future<void> _startCanvasEyedropper(ValueChanged<Color> onPicked) async {
    final page = _effectivePage;
    const maxDim = 1024.0;
    final scale = math.min(
      1.0,
      maxDim / math.max(1.0, math.max(page.width, page.height).toDouble()),
    );
    final w = math.max(1, (page.width * scale).round());
    final h = math.max(1, (page.height * scale).round());

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    ComicPagePainter.paintPage(
      canvas,
      Size(w.toDouble(), h.toDouble()),
      page,
      decodedImages: widget.state.decodedImages,
      drawPaperShadow: false,
      isDarkTheme: false,
    );
    final picture = recorder.endRecording();
    final img = await picture.toImage(w, h);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    img.dispose();
    picture.dispose();

    if (!mounted) return;
    _eyedropperPreview.value = (
      viewport: null,
      color: const Color(0xFF111111),
    );
    setState(() {
      _eyedropperActive = true;
      _eyedropperOnPicked = onPicked;
      _eyedropperRgba = bytes;
      _eyedropperWidth = w;
      _eyedropperHeight = h;
    });
  }

  void _cancelEyedropper() {
    if (!_eyedropperActive) return;
    _eyedropperPreview.value = (
      viewport: null,
      color: const Color(0xFF111111),
    );
    setState(() {
      _eyedropperActive = false;
      _eyedropperOnPicked = null;
      _eyedropperRgba = null;
    });
  }

  Color? _sampleEyedropperAt(Offset viewportPt) {
    final rgba = _eyedropperRgba;
    if (rgba == null || _eyedropperWidth <= 0 || _eyedropperHeight <= 0) {
      return null;
    }
    final page = _effectivePage;
    final pagePt = _viewportToPage(viewportPt);
    if (pagePt.dx < 0 ||
        pagePt.dy < 0 ||
        pagePt.dx >= page.width ||
        pagePt.dy >= page.height) {
      return null;
    }
    final px = (pagePt.dx / page.width * _eyedropperWidth).floor().clamp(
      0,
      _eyedropperWidth - 1,
    );
    final py = (pagePt.dy / page.height * _eyedropperHeight).floor().clamp(
      0,
      _eyedropperHeight - 1,
    );
    final offset = (py * _eyedropperWidth + px) * 4;
    if (offset + 3 >= rgba.lengthInBytes) return null;
    final r = rgba.getUint8(offset);
    final g = rgba.getUint8(offset + 1);
    final b = rgba.getUint8(offset + 2);
    final a = rgba.getUint8(offset + 3);
    return Color.fromARGB(a, r, g, b);
  }

  @override
  void didUpdateWidget(ComicCanvasView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_viewportSize == Size.zero) return;

    final modeChanged = oldWidget.state.viewMode != widget.state.viewMode;
    final nextPage = widget.state.page;
    final nextSize = Size(
      nextPage.width.toDouble(),
      nextPage.height.toDouble(),
    );

    if (modeChanged && _lastHandledMode != widget.state.viewMode) {
      _cancelAllInteractions();
      _lastHandledMode = widget.state.viewMode;
      final layout = _computeLayout();
      if (widget.state.viewMode == ComicViewMode.pageEdit) {
        final target = _computePageEditFit(
          _viewportSize,
          layout,
          nextPage.id,
        );
        _fittedPageId = nextPage.id;
        _fittedPageSize = nextSize;
        _animateCameraTo(
          target.$1,
          target.$2,
          phase: _TransitionPhase.enteringPageEdit,
        );
      } else {
        final target = _computeOverviewTargetCamera(_viewportSize, layout);
        _animateCameraTo(
          target.$1,
          target.$2,
          phase: _TransitionPhase.exitingToOverview,
        );
      }
      return;
    }

    if (widget.state.viewMode == ComicViewMode.pageEdit &&
        (nextPage.id != _fittedPageId || nextSize != _fittedPageSize)) {
      final layout = _computeLayout();
      final target = _computePageEditFit(_viewportSize, layout, nextPage.id);
      _fittedPageId = nextPage.id;
      _fittedPageSize = nextSize;
      _animateCameraTo(target.$1, target.$2, animate: _hasInitialFit);
    }
  }

  (Offset, double) _computePageEditFit(
    Size viewport,
    ComicOverviewLayout layout,
    String pageId,
  ) {
    final slot = layout.slotForPage(pageId);
    final rect =
        slot?.rect ??
        Rect.fromLTWH(
          0,
          0,
          math.max(1.0, widget.state.page.width.toDouble()),
          math.max(1.0, widget.state.page.height.toDouble()),
        );
    const padLeft = 64.0;
    const padRight = 24.0;
    const padTop = 64.0;
    const padBottom = 60.0;
    final availW = math.max(80.0, viewport.width - padLeft - padRight);
    final availH = math.max(80.0, viewport.height - padTop - padBottom);
    final s = math.min(availW / rect.width, availH / rect.height).clamp(
      0.2,
      5.0,
    );
    final screenLeft = padLeft + (availW - rect.width * s) / 2.0;
    final screenTop = padTop + (availH - rect.height * s) / 2.0;
    final pan = Offset(
      screenLeft - rect.left * s,
      screenTop - rect.top * s,
    );
    return (pan, s);
  }

  (Offset, double) _computeOverviewFit(
    Size viewport,
    ComicOverviewLayout layout, {
    required bool fitAll,
  }) {
    const padX = 48.0;
    const padTop = 86.0;
    const padBottom = 72.0;
    final availW = math.max(120.0, viewport.width - padX * 2);
    final availH = math.max(120.0, viewport.height - padTop - padBottom);

    // 留出顶部页标牌与柔和阴影的包围余量
    final worldBounds = layout.contentBounds.inflate(60.0);
    final fullScale = math
        .min(
          availW / math.max(1.0, worldBounds.width),
          availH / math.max(1.0, worldBounds.height),
        )
        .clamp(0.08, 0.52);

    if (fitAll || fullScale >= 0.20 || layout.slots.isEmpty) {
      final left = padX + (availW - worldBounds.width * fullScale) / 2.0;
      final top = padTop + (availH - worldBounds.height * fullScale) / 2.0;
      return (
        Offset(
          left - worldBounds.left * fullScale,
          top - worldBounds.top * fullScale,
        ),
        fullScale,
      );
    }

    // 页面很多（例如横向 10 页）初次进入总览时保持 0.24 舒适可读清晰度，从第一页自然向右铺开
    const comfortScale = 0.24;
    final first = layout.slots.first.rect;
    final pan = Offset(
      padX - first.left * comfortScale,
      padTop + 20.0 - first.top * comfortScale,
    );
    return (pan, comfortScale);
  }

  (Offset, double) _computeOverviewTargetCamera(
    Size viewport,
    ComicOverviewLayout layout,
  ) {
    if (_savedOverviewPan != null && _savedOverviewScale != null) {
      return (_savedOverviewPan!, _savedOverviewScale!);
    }
    return _computeOverviewFit(viewport, layout, fitAll: false);
  }

  void _fitCurrentMode({bool fitAll = true, bool animate = true}) {
    if (_viewportSize.width <= 40 || _viewportSize.height <= 40) return;
    final layout = _computeLayout();
    if (_isOverview) {
      final target = _computeOverviewFit(
        _viewportSize,
        layout,
        fitAll: fitAll,
      );
      _animateCameraTo(target.$1, target.$2, animate: animate);
    } else {
      final target = _computePageEditFit(
        _viewportSize,
        layout,
        widget.state.page.id,
      );
      _fittedPageId = widget.state.page.id;
      _fittedPageSize = widget.state.page.size;
      _animateCameraTo(target.$1, target.$2, animate: animate);
    }
  }

  void _enterPageEditSmoothly(String pageId) {
    _savedOverviewPan = _pan;
    _savedOverviewScale = _scale;
    _lastHandledMode = ComicViewMode.pageEdit;

    final layout = _computeLayout();
    final target = _computePageEditFit(_viewportSize, layout, pageId);
    final targetPage = widget.state.effectivePages
        .where((p) => p.id == pageId)
        .firstOrNull;
    _fittedPageId = pageId;
    _fittedPageSize = targetPage?.size;

    _animateCameraTo(
      target.$1,
      target.$2,
      phase: _TransitionPhase.enteringPageEdit,
    );
    widget.callbacks.onEnterPageEditMode?.call(pageId);
  }

  void _exitToOverviewSmoothly() {
    if (_isOverview) return;
    _cancelAllInteractions();
    _lastHandledMode = ComicViewMode.overview;

    final layout = _computeLayout();
    final target = _computeOverviewTargetCamera(_viewportSize, layout);
    _animateCameraTo(
      target.$1,
      target.$2,
      phase: _TransitionPhase.exitingToOverview,
    );
    widget.callbacks.onExitToOverviewMode?.call();
  }

  Offset _viewportToWorld(Offset vp) => (vp - _pan) / _scale;
  Offset _worldToViewport(Offset world) => world * _scale + _pan;

  Offset _viewportToPage(Offset vp) =>
      _viewportToWorld(vp) - _activePageOrigin();
  Offset _pageToViewport(Offset pagePt) =>
      _worldToViewport(pagePt + _activePageOrigin());

  void _zoomAt(Offset viewportFocal, double factor) {
    final worldFocal = _viewportToWorld(viewportFocal);
    final nextScale = (_scale * factor).clamp(_minScale, _maxScale);
    final nextPan = viewportFocal - worldFocal * nextScale;
    _setCameraImmediate(nextPan, nextScale);
  }

  bool get _isShiftPressed => HardwareKeyboard.instance.isShiftPressed;

  bool get _isPrimaryPressed =>
      HardwareKeyboard.instance.isControlPressed ||
      HardwareKeyboard.instance.isMetaPressed;

  Set<String> _unlockedVisibleLayerIds(ComicPage page) => {
    for (final l in page.ensureLayers().layers)
      if (l.visible && !l.locked) l.id,
  };

  ComicPanel? _activePanel(ComicPage page) {
    final id = widget.state.activePanelId;
    if (id == null) return null;
    for (final p in page.panels) {
      if (p.id == id) return p;
    }
    return null;
  }

  ComicElement? _activeElement(ComicPage page) {
    final id = widget.state.activeElementId;
    if (id == null) return null;
    for (final e in page.elements) {
      if (e.id == id) return e;
    }
    return null;
  }

  // ───────────────────────── 键盘快捷键 ─────────────────────────

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    // 分页工作模式按住 Tab 高亮全部分镜编号（阻止焦点跳转）
    if (event.logicalKey == LogicalKeyboardKey.tab && !_isOverview) {
      if (event is KeyDownEvent) {
        if (!_tabOverlayActive) setState(() => _tabOverlayActive = true);
        return KeyEventResult.handled;
      }
      if (event is KeyRepeatEvent) {
        return KeyEventResult.handled;
      }
      if (event is KeyUpEvent) {
        if (_tabOverlayActive) setState(() => _tabOverlayActive = false);
        return KeyEventResult.handled;
      }
    }

    if (event.logicalKey == LogicalKeyboardKey.space) {
      if (event is KeyDownEvent && !_spaceDown) {
        setState(() => _spaceDown = true);
        return KeyEventResult.handled;
      } else if (event is KeyUpEvent && _spaceDown) {
        setState(() => _spaceDown = false);
        return KeyEventResult.handled;
      }
    }
    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    final key = event.logicalKey;
    final cb = widget.callbacks;

    if (key == LogicalKeyboardKey.escape && _eyedropperActive) {
      _cancelEyedropper();
      return KeyEventResult.handled;
    }

    if (_isPrimaryPressed) {
      if (key == LogicalKeyboardKey.keyZ) {
        if (_isShiftPressed) {
          cb.onRedo?.call();
        } else {
          cb.onUndo?.call();
        }
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyY) {
        cb.onRedo?.call();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.digit0) {
        _fitCurrentMode(fitAll: true);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    // 总览模式快捷键
    if (_isOverview) {
      if (key == LogicalKeyboardKey.escape) {
        if (_overviewLongPressTriggered || _dragKind != _DragKind.none) {
          _cancelAllInteractions();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      }
      const panStep = 110.0;
      if (key == LogicalKeyboardKey.keyW ||
          key == LogicalKeyboardKey.arrowUp) {
        _setCameraImmediate(_pan + const Offset(0, panStep), _scale);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyS ||
          key == LogicalKeyboardKey.arrowDown) {
        _setCameraImmediate(_pan + const Offset(0, -panStep), _scale);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyA ||
          key == LogicalKeyboardKey.arrowLeft) {
        _setCameraImmediate(_pan + const Offset(panStep, 0), _scale);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyD ||
          key == LogicalKeyboardKey.arrowRight) {
        _setCameraImmediate(_pan + const Offset(-panStep, 0), _scale);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    // 分页精编模式快捷键（100% 保留原有快捷键 + 新增 G / Esc 退回总览）
    if (key == LogicalKeyboardKey.escape) {
      if (widget.state.isAdjustingImage) {
        cb.onToggleAdjustImage?.call(false);
        return KeyEventResult.handled;
      }
      if (_dragKind != _DragKind.none) {
        _cancelAllInteractions();
        return KeyEventResult.handled;
      }
      if (widget.state.activeElementId != null) {
        cb.onSelectElement?.call(null);
        return KeyEventResult.handled;
      }
      if (cb.onExitToOverviewMode != null) {
        _exitToOverviewSmoothly();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (key == LogicalKeyboardKey.keyG && cb.onExitToOverviewMode != null) {
      _exitToOverviewSmoothly();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.delete ||
        key == LogicalKeyboardKey.backspace) {
      if (widget.state.activeElementId != null) {
        cb.onDeleteElement?.call(widget.state.activeElementId!);
        return KeyEventResult.handled;
      }
      if (widget.state.activePanelId != null) {
        cb.onDeletePanel?.call(widget.state.activePanelId!);
        return KeyEventResult.handled;
      }
    }

    if (key == LogicalKeyboardKey.keyV) {
      cb.onToolChanged?.call(ComicTool.select);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyC) {
      if (_isShiftPressed && widget.state.activePanelId != null) {
        cb.onToggleAdjustImage?.call(!widget.state.isAdjustingImage);
      } else {
        cb.onToolChanged?.call(ComicTool.cut);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyU) {
      cb.onToolChanged?.call(
        _isShiftPressed ? ComicTool.overlay : ComicTool.rectangle,
      );
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyT) {
      cb.onToolChanged?.call(ComicTool.text);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyB) {
      cb.onToolChanged?.call(ComicTool.brush);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyE) {
      cb.onToolChanged?.call(ComicTool.eraser);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyH) {
      cb.onToolChanged?.call(ComicTool.hand);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyZ) {
      cb.onToolChanged?.call(ComicTool.zoom);
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  void _finishPanInteraction() {
    _cameraIdleTimer?.cancel();
    _cameraIdleTimer = null;
    if (_isCameraInteracting) {
      _isCameraInteracting = false;
      _bumpCameraTick();
    }
  }

  void _cancelAllInteractions() {
    _overviewLongPressTimer?.cancel();
    _overviewLongPressTimer = null;
    final wasPan = _dragKind == _DragKind.pan;
    if (!mounted) return;
    setState(() {
      _dragKind = _DragKind.none;
      _draftPanel = null;
      _originPanel = null;
      _draftElement = null;
      _originElement = null;
      _snapGuides = const [];
      _cutStart = null;
      _cutEnd = null;
      _draftPanelRect = null;
      _liveStroke = null;
      _draggingCharId = null;
      _handleIndex = -1;
      _overviewDownPageId = null;
      _overviewDownAddCard = false;
      _overviewLongPressTriggered = false;
      _draggingOverviewPageId = null;
      _draggingOverviewOriginTopLeft = null;
      _draggingOverviewWorldTopLeft = null;
      _overviewDropResult = null;
    });
    if (wasPan) {
      _finishPanInteraction();
    }
  }

  // ───────────────────────── 指针交互状态机（总览 + 精编） ─────────────────────────

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final dy = event.scrollDelta.dy;
    final dx = event.scrollDelta.dx;
    final ctrl = _isPrimaryPressed;
    final shift = _isShiftPressed;

    // 调构图模式下滚轮直接缩放画框内图片
    if (!_isOverview) {
      final panel = _activePanel(_effectivePage);
      if (widget.state.isAdjustingImage &&
          panel != null &&
          panel.hasImage &&
          panel.imageNaturalSize != null) {
        final factor = math.exp((-0.01 * dy).clamp(-0.25, 0.25));
        final pagePt = _viewportToPage(event.localPosition);
        final oldScale = panel.imageScale;
        final newScale = (oldScale * factor).clamp(0.05, 10.0);
        final ratio = newScale / oldScale;
        final newOffset = Offset(
          pagePt.dx - (pagePt.dx - panel.imageOffset.dx) * ratio,
          pagePt.dy - (pagePt.dy - panel.imageOffset.dy) * ratio,
        );
        widget.callbacks.onPanelUpdated?.call(
          panel.copyWith(imageOffset: newOffset, imageScale: newScale),
          commit: true,
        );
        return;
      }
    }

    // 对齐 WOF 生图画布：Ctrl + 滚轮定点缩放；裸滚轮平移画布（Shift 纵转横）
    if (ctrl) {
      if (dy == 0) return;
      final factor = math.exp((-0.01 * dy).clamp(-0.25, 0.25));
      _zoomAt(event.localPosition, factor);

      // 分页工作模式往外缩小至 <= exitThreshold（常规页 35%）时无缝承接相机退回总览
      if (!_isOverview &&
          dy > 0 &&
          !widget.state.isAdjustingImage &&
          _dragKind == _DragKind.none &&
          (widget.callbacks.onExitToOverviewKeepingCamera != null ||
              widget.callbacks.onExitToOverviewMode != null)) {
        final layout = _computeLayout();
        final exitThreshold = _pageZoomOutExitThreshold(layout, _effectivePage);
        if (_scale <= exitThreshold + 1e-4) {
          _savedOverviewPan = null;
          _savedOverviewScale = null;
          _lastHandledMode = ComicViewMode.overview;
          _tabOverlayActive = false;
          _cancelAllInteractions();
          (widget.callbacks.onExitToOverviewKeepingCamera ??
                  widget.callbacks.onExitToOverviewMode)
              ?.call();
        }
      }
      return;
    }

    final panDelta = shift ? Offset(-(dx + dy), 0) : Offset(-dx, -dy);
    _setCameraImmediate(_pan + panDelta, _scale);
  }

  void _onPointerHover(PointerHoverEvent event) {
    if (_eyedropperActive) {
      final sampled = _sampleEyedropperAt(event.localPosition);
      _eyedropperPreview.value = (
        viewport: event.localPosition,
        color: sampled ?? _eyedropperPreview.value.color,
      );
      return;
    }

    if (_isOverview) {
      final layout = _computeLayout();
      final worldPt = _viewportToWorld(event.localPosition);
      final hitSlot = _hitOverviewSlot(layout, worldPt);
      final hitAdd = hitSlot == null && layout.addCardRect.contains(worldPt);
      if (hitSlot?.pageId != _hoveredOverviewPageId ||
          hitAdd != _hoveredAddCard) {
        setState(() {
          _hoveredOverviewPageId = hitSlot?.pageId;
          _hoveredAddCard = hitAdd;
        });
      }
      return;
    }

    if (widget.state.activeTool == ComicTool.cut) {
      final pagePt = _viewportToPage(event.localPosition);
      final hit = snapComicCutPoint(
        widget.state.page.panels,
        pagePt,
        14.0 / _scale,
      );
      if (hit?.point != _cutHoverHit?.point) {
        setState(() => _cutHoverHit = hit);
      }
    } else if (_cutHoverHit != null) {
      setState(() => _cutHoverHit = null);
    }
  }

  ComicOverviewPageSlot? _hitOverviewSlot(
    ComicOverviewLayout layout,
    Offset worldPt,
  ) {
    // 自由摆放页在视觉最上层，优先命中，其次按逆序命中逐排页
    for (final slot in layout.customSlots.reversed) {
      if (slot.rect.contains(worldPt)) return slot;
    }
    for (final slot in layout.gridSlots.reversed) {
      if (slot.rect.contains(worldPt)) return slot;
    }
    return null;
  }

  void _onPointerDown(PointerDownEvent event) {
    _focusNode.requestFocus();
    if (_eyedropperActive) {
      if (event.buttons == kSecondaryMouseButton) {
        _cancelEyedropper();
        return;
      }
      final sampled = _sampleEyedropperAt(event.localPosition);
      final cb = _eyedropperOnPicked;
      _cancelEyedropper();
      if (sampled != null) {
        cb?.call(sampled);
        widget.callbacks.onColorCommitted?.call(sampled.toARGB32());
      }
      return;
    }
    if (!_isOverview && _tabOverlayActive) {
      // 按住 Tab 期间点击任意高亮分镜号直接秒切分镜
      final page = _effectivePage;
      final pagePt = _viewportToPage(event.localPosition);
      final items = comicRenderItems(page).reversed;
      for (final item in items) {
        if (item is ComicPanelRenderItem &&
            isPointInPolygon(item.panel.points, pagePt, includeBoundary: true)) {
          widget.callbacks.onSelectElement?.call(null);
          widget.callbacks.onSelectPanel?.call(item.panel.id);
          return;
        }
      }
      return;
    }
    if (_isOverview) {
      _onOverviewPointerDown(event);
      return;
    }
    _onPageEditPointerDown(event);
  }

  void _onOverviewPointerDown(PointerDownEvent event) {
    final vp = event.localPosition;
    final worldPt = _viewportToWorld(vp);

    // 右键：若正在长按拖拽则取消本次拖拽
    if (event.buttons == kSecondaryMouseButton) {
      if (_overviewLongPressTriggered) {
        _cancelAllInteractions();
      }
      return;
    }

    // 中键或按住空格：直接平移无限画布
    if (event.buttons == kMiddleMouseButton || _spaceDown) {
      _overviewLongPressTimer?.cancel();
      setState(() {
        _dragKind = _DragKind.pan;
        _dragStartViewport = vp;
        _panStart = _pan;
      });
      return;
    }

    if (event.buttons != kPrimaryMouseButton) return;

    final layout = _computeLayout();
    final hitSlot = _hitOverviewSlot(layout, worldPt);

    if (hitSlot != null) {
      _overviewLongPressTimer?.cancel();
      _overviewDownPageId = hitSlot.pageId;
      _overviewDownAddCard = false;
      _overviewDownViewport = vp;
      _overviewDragPointerOffsetWorld = worldPt - hitSlot.rect.topLeft;
      _overviewLongPressTriggered = false;

      // 240ms 长按计时器：按满即进入拖拽态，此后松手绝不触发单击进入单页编辑
      _overviewLongPressTimer = Timer(_longPressDuration, () {
        if (!mounted || _overviewDownPageId != hitSlot.pageId) return;
        final liveLayout = _computeLayout();
        final currentSlot = liveLayout.slotForPage(hitSlot.pageId) ?? hitSlot;
        final originTopLeft = currentSlot.rect.topLeft;
        final initialDrop = computeComicOverviewDropTarget(
          layout: liveLayout,
          draggingPageId: hitSlot.pageId,
          draggedTopLeftWorld: originTopLeft,
          pointerWorld: originTopLeft + _overviewDragPointerOffsetWorld,
        );
        setState(() {
          _overviewLongPressTriggered = true;
          _dragKind = _DragKind.overviewDragPage;
          _draggingOverviewPageId = hitSlot.pageId;
          _draggingOverviewOriginTopLeft = originTopLeft;
          _draggingOverviewWorldTopLeft = originTopLeft;
          _overviewDropResult = initialDrop;
        });
      });
      return;
    }

    if (layout.addCardRect.contains(worldPt)) {
      _overviewLongPressTimer?.cancel();
      _overviewDownPageId = null;
      _overviewDownAddCard = true;
      _overviewDownViewport = vp;
      _overviewLongPressTriggered = false;
      return;
    }

    // 点击空白背景：检测双击自适应全部，同时支持直接左键拖动平移无限画布
    final now = DateTime.now();
    if (_lastTapTargetId == '__overview_bg__' &&
        _lastTapTime != null &&
        now.difference(_lastTapTime!) < const Duration(milliseconds: 320)) {
      _lastTapTargetId = null;
      _fitCurrentMode(fitAll: true);
      return;
    }
    _lastTapTargetId = '__overview_bg__';
    _lastTapTime = now;

    setState(() {
      _dragKind = _DragKind.pan;
      _dragStartViewport = vp;
      _panStart = _pan;
    });
  }

  void _onOverviewPointerMove(PointerMoveEvent event) {
    final vp = event.localPosition;
    final worldPt = _viewportToWorld(vp);

    // 1. 已触发长按拖拽分页模块
    if (_overviewLongPressTriggered &&
        _dragKind == _DragKind.overviewDragPage &&
        _draggingOverviewPageId != null) {
      final draggedTopLeft = worldPt - _overviewDragPointerOffsetWorld;
      final layout = _computeLayout();
      final drop = computeComicOverviewDropTarget(
        layout: layout,
        draggingPageId: _draggingOverviewPageId!,
        draggedTopLeftWorld: draggedTopLeft,
        pointerWorld: worldPt,
      );
      setState(() {
        _draggingOverviewWorldTopLeft = draggedTopLeft;
        _overviewDropResult = drop;
      });
      return;
    }

    // 2. 按下卡片但尚未触发长按：位移 >= 6px 立即取消长按，转为平移整个无限画布
    if (_overviewDownPageId != null || _overviewDownAddCard) {
      if ((vp - _overviewDownViewport).distance >= _dragSlopPx) {
        _overviewLongPressTimer?.cancel();
        _overviewLongPressTimer = null;
        _overviewDownPageId = null;
        _overviewDownAddCard = false;
        _dragKind = _DragKind.pan;
        _dragStartViewport = _overviewDownViewport;
        _panStart = _pan;
        _setCameraImmediate(_panStart + (vp - _dragStartViewport), _scale);
      }
      return;
    }

    // 3. 普通平移无限画布
    if (_dragKind == _DragKind.pan) {
      _setCameraImmediate(_panStart + (vp - _dragStartViewport), _scale);
    }
  }

  void _onOverviewPointerUp(PointerUpEvent event) {
    _overviewLongPressTimer?.cancel();
    _overviewLongPressTimer = null;

    // 1. 长按拖拽结束（硬红线：绝不触发单击进入单页工作模式！）
    if (_overviewLongPressTriggered) {
      final draggingId = _draggingOverviewPageId;
      final originTopLeft = _draggingOverviewOriginTopLeft;
      final finalTopLeft = _draggingOverviewWorldTopLeft;
      final drop = _overviewDropResult;
      _cancelAllInteractions();

      if (draggingId != null &&
          originTopLeft != null &&
          finalTopLeft != null &&
          drop != null &&
          (finalTopLeft - originTopLeft).distance > 4.0) {
        if (drop.isReorder && drop.insertIndex != null) {
          widget.callbacks.onReorderPageFromOverview?.call(
            draggingId,
            drop.insertIndex!,
          );
        } else if (drop.freePosition != null) {
          widget.callbacks.onMovePageOnOverviewCanvas?.call(
            draggingId,
            drop.freePosition!,
          );
        }
      }
      return;
    }

    // 2. 240ms 内且位移 < 6px 的纯粹单击页面 → 平滑放大进入分页工作模式
    final clickedPageId = _overviewDownPageId;
    final clickedAddCard = _overviewDownAddCard;
    _overviewDownPageId = null;
    _overviewDownAddCard = false;

    if (clickedPageId != null) {
      _enterPageEditSmoothly(clickedPageId);
      return;
    }

    if (clickedAddCard) {
      widget.callbacks.onAddPageFromOverview?.call();
      return;
    }

    if (_dragKind == _DragKind.pan) {
      setState(() => _dragKind = _DragKind.none);
      _finishPanInteraction();
    }
  }

  // ───────────────────────── 分页精编模式指针逻辑（完整保留） ─────────────────────────

  void _onPageEditPointerDown(PointerDownEvent event) {
    final vp = event.localPosition;
    final pagePt = _viewportToPage(vp);
    final tool = widget.state.activeTool;

    if (event.buttons == kMiddleMouseButton ||
        _spaceDown ||
        tool == ComicTool.hand) {
      setState(() {
        _dragKind = _DragKind.pan;
        _dragStartViewport = vp;
        _panStart = _pan;
      });
      return;
    }

    if (tool == ComicTool.zoom) {
      final zoomOut =
          event.buttons == kSecondaryMouseButton ||
          HardwareKeyboard.instance.isAltPressed;
      _zoomAt(vp, zoomOut ? 0.8 : 1.25);
      return;
    }

    if (event.buttons != kPrimaryMouseButton) return;

    final page = widget.state.page;
    final unlocked = _unlockedVisibleLayerIds(page);

    switch (tool) {
      case ComicTool.cut:
        final hit = snapComicCutPoint(page.panels, pagePt, 14.0 / _scale);
        final start = hit?.point ?? pagePt;
        setState(() {
          _dragKind = _DragKind.cut;
          _dragStartPage = start;
          _cutStart = start;
          _cutEnd = start;
        });
        return;

      case ComicTool.rectangle:
      case ComicTool.overlay:
        setState(() {
          _dragKind = _DragKind.newPanel;
          _dragStartPage = pagePt;
          _draftPanelRect = Rect.fromPoints(pagePt, pagePt);
        });
        return;

      case ComicTool.bubble:
        _placeBubbleAt(pagePt);
        return;

      case ComicTool.text:
        _placeTextAt(pagePt);
        return;

      case ComicTool.sticker:
        final st = widget.state.activeSticker;
        if (st != null) {
          widget.callbacks.onDropStickerAt?.call(st, pagePt);
        } else {
          widget.callbacks.onOpenStickersTab?.call();
        }
        return;

      case ComicTool.brush:
      case ComicTool.eraser:
        final layerId = _resolveLayerId(page, ComicLayerKind.drawing);
        setState(() {
          _dragKind = _DragKind.drawStroke;
          _liveStroke = ComicStroke(
            id: _uuid.v4(),
            layerId: layerId,
            order: (page.strokes.length + 1).toDouble(),
            points: [pagePt],
            isEraser: tool == ComicTool.eraser,
            colorValue: widget.state.brushColorValue,
            strokeWidth: widget.state.brushWidth,
            opacity: widget.state.brushOpacity,
          );
        });
        return;

      case ComicTool.select:
        _handleSelectDown(vp, pagePt, page, unlocked);
        return;

      case ComicTool.hand:
      case ComicTool.zoom:
        return;
    }
  }

  void _handleSelectDown(
    Offset vp,
    Offset pagePt,
    ComicPage page,
    Set<String> unlocked,
  ) {
    final hitTol = 11.0 / _scale;
    final activePanel = _activePanel(page);
    final activeElement = _activeElement(page);

    // 1. V5 角色自由坐标落点优先命中
    if (widget.state.showCharacterMarkers &&
        activePanel != null &&
        widget.state.characterMarkers.isNotEmpty) {
      final bounds = panelBounds(activePanel.points);
      for (final m in widget.state.characterMarkers.reversed) {
        if (!m.enabled) continue;
        final raw = Offset(
          bounds.left + m.position.dx.clamp(0.0, 1.0) * bounds.width,
          bounds.top + m.position.dy.clamp(0.0, 1.0) * bounds.height,
        );
        final pos = clampPointToPolygon(activePanel.points, raw);
        if ((pos - pagePt).distance <= 15.0 / _scale) {
          setState(() {
            _dragKind = _DragKind.characterMarker;
            _draggingCharId = m.id;
            _originPanel = activePanel;
          });
          return;
        }
      }
    }

    // 2. 调构图模式：直接平移画框内图片
    if (widget.state.isAdjustingImage &&
        activePanel != null &&
        activePanel.hasImage &&
        isPointInPolygon(activePanel.points, pagePt, includeBoundary: true)) {
      setState(() {
        _dragKind = _DragKind.adjustPanelImage;
        _dragStartPage = pagePt;
        _originPanel = activePanel;
        _draftPanel = activePanel;
      });
      return;
    }

    // 3. 选中元素的控制柄（气泡尾尖 / 旋转 / 8向缩放）
    if (activeElement != null && unlocked.contains(activeElement.layerId)) {
      final matrix = comicElementMatrix(activeElement);
      Offset toPage(Offset local) => MatrixUtils.transformPoint(matrix, local);

      if (activeElement.kind == ComicElementKind.bubble) {
        final spec = activeElement.bubble ?? const SpeechBubbleSpec();
        final tailNorm = ComicOverlayPainter.resolveBubbleTailTip(spec);
        if (tailNorm != null) {
          final tailPt = toPage(
            Offset(
              tailNorm.dx / 100.0 * activeElement.width,
              tailNorm.dy / 100.0 * activeElement.height,
            ),
          );
          if ((tailPt - pagePt).distance <= hitTol * 1.2) {
            setState(() {
              _dragKind = _DragKind.bubbleTail;
              _dragStartPage = pagePt;
              _originElement = activeElement;
              _draftElement = activeElement;
            });
            return;
          }
        }
      }

      final rotPt = toPage(Offset(activeElement.width / 2, -26.0 / _scale));
      if ((rotPt - pagePt).distance <= hitTol * 1.2) {
        setState(() {
          _dragKind = _DragKind.elementRotate;
          _dragStartPage = pagePt;
          _originElement = activeElement;
          _draftElement = activeElement;
        });
        return;
      }

      final resizeHandles = [
        toPage(Offset.zero),
        toPage(Offset(activeElement.width / 2, 0)),
        toPage(Offset(activeElement.width, 0)),
        toPage(Offset(activeElement.width, activeElement.height / 2)),
        toPage(Offset(activeElement.width, activeElement.height)),
        toPage(Offset(activeElement.width / 2, activeElement.height)),
        toPage(Offset(0, activeElement.height)),
        toPage(Offset(0, activeElement.height / 2)),
      ];
      for (var i = 0; i < resizeHandles.length; i++) {
        if ((resizeHandles[i] - pagePt).distance <= hitTol) {
          setState(() {
            _dragKind = _DragKind.elementResize;
            _handleIndex = i;
            _dragStartPage = pagePt;
            _originElement = activeElement;
            _draftElement = activeElement;
          });
          return;
        }
      }
    }

    // 4. 选中画框的控制柄（顶点 / 边中点 / 旋转）
    if (activePanel != null &&
        !widget.state.isAdjustingImage &&
        unlocked.contains(activePanel.layerId)) {
      final box = panelBounds(activePanel.points);
      final rotPt = Offset(box.center.dx, box.top - 26.0 / _scale);
      if ((rotPt - pagePt).distance <= hitTol * 1.2) {
        setState(() {
          _dragKind = _DragKind.panelRotate;
          _dragStartPage = pagePt;
          _originPanel = activePanel;
          _draftPanel = activePanel;
        });
        return;
      }

      for (var i = 0; i < activePanel.points.length; i++) {
        if ((activePanel.points[i] - pagePt).distance <= hitTol) {
          setState(() {
            _dragKind = _DragKind.panelVertex;
            _handleIndex = i;
            _dragStartPage = pagePt;
            _originPanel = activePanel;
            _draftPanel = activePanel;
          });
          return;
        }
      }

      for (var i = 0; i < activePanel.points.length; i++) {
        final a = activePanel.points[i];
        final b = activePanel.points[(i + 1) % activePanel.points.length];
        final mid = Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
        if ((mid - pagePt).distance <= hitTol) {
          setState(() {
            _dragKind = _DragKind.panelEdge;
            _handleIndex = i;
            _dragStartPage = pagePt;
            _originPanel = activePanel;
            _draftPanel = activePanel;
          });
          return;
        }
      }
    }

    // 5. 命中气泡/文字/贴纸元素
    final items = comicRenderItems(page).reversed;
    for (final item in items) {
      if (item is ComicElementRenderItem) {
        final el = item.element;
        if (!unlocked.contains(el.layerId)) continue;
        if (_hitElement(el, pagePt)) {
          final now = DateTime.now();
          final isDoubleTap =
              _lastTapTargetId == el.id &&
              _lastTapTime != null &&
              now.difference(_lastTapTime!) < const Duration(milliseconds: 320);
          _lastTapTargetId = el.id;
          _lastTapTime = now;

          widget.callbacks.onSelectElement?.call(el.id);
          if (isDoubleTap &&
              (el.kind == ComicElementKind.bubble ||
                  el.kind == ComicElementKind.text)) {
            _openInlineTextEditor(el);
            return;
          }
          setState(() {
            _dragKind = _DragKind.moveElement;
            _dragStartPage = pagePt;
            _originElement = el;
            _draftElement = el;
          });
          return;
        }
      }
    }

    // 6. 命中分镜画框
    for (final item in items) {
      if (item is ComicPanelRenderItem) {
        final p = item.panel;
        if (!unlocked.contains(p.layerId)) continue;
        if (isPointInPolygon(p.points, pagePt, includeBoundary: true)) {
          widget.callbacks.onSelectElement?.call(null);
          widget.callbacks.onSelectPanel?.call(p.id);
          if (page.layout.isSpread && p.section >= 0) {
            widget.callbacks.onSelectSection?.call(p.section);
          }
          setState(() {
            _dragKind = _DragKind.movePanel;
            _dragStartPage = pagePt;
            _originPanel = p;
            _draftPanel = p;
          });
          return;
        }
      }
    }

    // 7. 点击空白区域
    final pageRect = Rect.fromLTWH(
      0,
      0,
      page.width.toDouble(),
      page.height.toDouble(),
    );
    if (pageRect.contains(pagePt)) {
      widget.callbacks.onSelectElement?.call(null);
      if (page.layout.isSpread) {
        final sec0 = sectionBounds(page, 0);
        widget.callbacks.onSelectSection?.call(sec0.contains(pagePt) ? 0 : 1);
      }
    } else {
      final now = DateTime.now();
      if (_lastTapTargetId == '__bg__' &&
          _lastTapTime != null &&
          now.difference(_lastTapTime!) < const Duration(milliseconds: 320)) {
        _fitCurrentMode(fitAll: true);
        _lastTapTargetId = null;
        return;
      }
      _lastTapTargetId = '__bg__';
      _lastTapTime = now;
      widget.callbacks.onSelectElement?.call(null);
    }
  }

  bool _hitElement(ComicElement el, Offset pagePt) {
    final matrix = comicElementMatrix(el);
    final inv = Matrix4.tryInvert(matrix);
    if (inv == null) return false;
    final local = MatrixUtils.transformPoint(inv, pagePt);
    return local.dx >= 0 &&
        local.dx <= el.width &&
        local.dy >= 0 &&
        local.dy <= el.height;
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (_isOverview) {
      _onOverviewPointerMove(event);
      return;
    }
    if (_dragKind == _DragKind.none) return;
    final vp = event.localPosition;
    final pagePt = _viewportToPage(vp);
    final page = widget.state.page;
    final pageRect = Rect.fromLTWH(
      0,
      0,
      page.width.toDouble(),
      page.height.toDouble(),
    );

    switch (_dragKind) {
      case _DragKind.pan:
        _setCameraImmediate(_panStart + (vp - _dragStartViewport), _scale);
        return;

      case _DragKind.characterMarker:
        final panel = _originPanel;
        final charId = _draggingCharId;
        if (panel == null || charId == null) return;
        final bounds = panelBounds(panel.points);
        if (bounds.isEmpty) return;
        final clamped = clampPointToPolygon(panel.points, pagePt);
        final norm = Offset(
          ((clamped.dx - bounds.left) / bounds.width).clamp(0.0, 1.0),
          ((clamped.dy - bounds.top) / bounds.height).clamp(0.0, 1.0),
        );
        widget.callbacks.onCharacterPositionChanged?.call(charId, norm);
        return;

      case _DragKind.adjustPanelImage:
        final origin = _originPanel;
        if (origin == null) return;
        final delta = pagePt - _dragStartPage;
        final updated = origin.copyWith(imageOffset: origin.imageOffset + delta);
        setState(() => _draftPanel = updated);
        return;

      case _DragKind.movePanel:
        final origin = _originPanel;
        if (origin == null) return;
        var delta = pagePt - _dragStartPage;
        var guides = const <ComicSnapGuide>[];
        if (widget.state.snapEnabled) {
          final refs = [
            for (final p in page.panels)
              if (p.id != origin.id) p.points,
          ];
          final snapped = snapPanelDrag(
            points: origin.points,
            kind: 'move',
            delta: delta,
            referencePolygons: refs,
            bounds: pageRect,
            threshold: 10.0 / _scale,
            shift: _isShiftPressed,
          );
          delta = snapped.delta;
          guides = snapped.guides;
        }
        final updated = movePanel(origin, delta, pageRect);
        setState(() {
          _draftPanel = updated;
          _snapGuides = guides;
        });
        return;

      case _DragKind.panelVertex:
        final origin = _originPanel;
        if (origin == null) return;
        var delta = pagePt - _dragStartPage;
        var guides = const <ComicSnapGuide>[];
        if (widget.state.snapEnabled) {
          final refs = [
            for (final p in page.panels)
              if (p.id != origin.id) p.points,
          ];
          final snapped = snapPanelDrag(
            points: origin.points,
            kind: 'vertex',
            index: _handleIndex,
            delta: delta,
            referencePolygons: refs,
            bounds: pageRect,
            threshold: 10.0 / _scale,
            shift: _isShiftPressed,
          );
          delta = snapped.delta;
          guides = snapped.guides;
        }
        final target = origin.points[_handleIndex] + delta;
        final updated = movePanelVertex(origin, _handleIndex, target, pageRect);
        setState(() {
          _draftPanel = updated;
          _snapGuides = guides;
        });
        return;

      case _DragKind.panelEdge:
        final origin = _originPanel;
        if (origin == null) return;
        var delta = pagePt - _dragStartPage;
        var guides = const <ComicSnapGuide>[];
        if (widget.state.snapEnabled) {
          final refs = [
            for (final p in page.panels)
              if (p.id != origin.id) p.points,
          ];
          final snapped = snapPanelDrag(
            points: origin.points,
            kind: 'edge',
            index: _handleIndex,
            delta: delta,
            referencePolygons: refs,
            bounds: pageRect,
            threshold: 10.0 / _scale,
            shift: _isShiftPressed,
          );
          delta = snapped.delta;
          guides = snapped.guides;
        }
        final updated = movePanelEdge(origin, _handleIndex, delta, pageRect);
        setState(() {
          _draftPanel = updated;
          _snapGuides = guides;
        });
        return;

      case _DragKind.panelRotate:
        final origin = _originPanel;
        if (origin == null) return;
        final center = panelBounds(origin.points).center;
        final startAngle = math.atan2(
          _dragStartPage.dy - center.dy,
          _dragStartPage.dx - center.dx,
        );
        final currAngle = math.atan2(
          pagePt.dy - center.dy,
          pagePt.dx - center.dx,
        );
        var deg = (currAngle - startAngle) * 180.0 / math.pi;
        if (widget.state.snapEnabled || _isShiftPressed) {
          final refs = [
            for (final p in page.panels)
              if (p.id != origin.id) p.points,
          ];
          deg = snapPanelAngle(deg, refs, shift: _isShiftPressed).angleDeg;
        }
        final rotated = rotatePanel(
          origin,
          deg * math.pi / 180.0,
          Offset.zero,
          pageRect,
        );
        if (rotated != null) {
          setState(() => _draftPanel = rotated);
        }
        return;

      case _DragKind.moveElement:
        final origin = _originElement;
        if (origin == null) return;
        var delta = pagePt - _dragStartPage;
        var guides = const <ComicSnapGuide>[];
        if (widget.state.snapEnabled) {
          final elPoly = rectPolygon(
            origin.x,
            origin.y,
            origin.width,
            origin.height,
          );
          final refs = [
            for (final p in page.panels) p.points,
          ];
          final snapped = snapPanelDrag(
            points: elPoly,
            kind: 'move',
            delta: delta,
            referencePolygons: refs,
            bounds: pageRect,
            threshold: 8.0 / _scale,
            shift: _isShiftPressed,
          );
          delta = snapped.delta;
          guides = snapped.guides;
        }
        setState(() {
          _draftElement = origin.copyWith(
            x: origin.x + delta.dx,
            y: origin.y + delta.dy,
          );
          _snapGuides = guides;
        });
        return;

      case _DragKind.elementResize:
        final origin = _originElement;
        if (origin == null) return;
        final updated = _resizeElement(origin, _handleIndex, pagePt);
        setState(() => _draftElement = updated);
        return;

      case _DragKind.elementRotate:
        final origin = _originElement;
        if (origin == null) return;
        final center = Offset(
          origin.x + origin.width / 2.0,
          origin.y + origin.height / 2.0,
        );
        final startAngle = math.atan2(
          _dragStartPage.dy - center.dy,
          _dragStartPage.dx - center.dx,
        );
        final currAngle = math.atan2(
          pagePt.dy - center.dy,
          pagePt.dx - center.dx,
        );
        var deg =
            origin.rotationDeg + (currAngle - startAngle) * 180.0 / math.pi;
        if (_isShiftPressed) {
          deg = (deg / 15.0).round() * 15.0;
        } else if (widget.state.snapEnabled && (deg % 90).abs() < 3.0) {
          deg = (deg / 90.0).round() * 90.0;
        }
        setState(() => _draftElement = origin.copyWith(rotationDeg: deg));
        return;

      case _DragKind.bubbleTail:
        final origin = _originElement;
        if (origin == null) return;
        final inv = Matrix4.tryInvert(comicElementMatrix(origin));
        if (inv == null) return;
        final local = MatrixUtils.transformPoint(inv, pagePt);
        final normX = (local.dx / math.max(1.0, origin.width) * 100.0).clamp(
          -60.0,
          160.0,
        );
        final normY = (local.dy / math.max(1.0, origin.height) * 100.0).clamp(
          -60.0,
          160.0,
        );
        final spec = (origin.bubble ?? const SpeechBubbleSpec()).copyWith(
          tailTip: Offset(normX, normY),
        );
        setState(() => _draftElement = origin.copyWith(bubble: spec));
        return;

      case _DragKind.cut:
        var end = pagePt;
        if (_isShiftPressed && _cutStart != null) {
          final dx = end.dx - _cutStart!.dx;
          final dy = end.dy - _cutStart!.dy;
          final angle = math.atan2(dy, dx);
          final snappedAngle =
              (angle / (math.pi / 4)).round() * (math.pi / 4);
          final dist = Offset(dx, dy).distance;
          end =
              _cutStart! +
              Offset(
                math.cos(snappedAngle) * dist,
                math.sin(snappedAngle) * dist,
              );
        } else {
          final hit = snapComicCutPoint(page.panels, end, 14.0 / _scale);
          if (hit != null) end = hit.point;
        }
        setState(() => _cutEnd = end);
        return;

      case _DragKind.newPanel:
        setState(() {
          _draftPanelRect = Rect.fromPoints(_dragStartPage, pagePt);
        });
        return;

      case _DragKind.drawStroke:
        final stroke = _liveStroke;
        if (stroke == null) return;
        if ((stroke.points.last - pagePt).distance >= 2.0 / _scale) {
          setState(() {
            _liveStroke = stroke.copyWith(points: [...stroke.points, pagePt]);
          });
        }
        return;

      case _DragKind.overviewDragPage:
      case _DragKind.none:
        return;
    }
  }

  ComicElement _resizeElement(ComicElement origin, int idx, Offset pagePt) {
    final inv = Matrix4.tryInvert(comicElementMatrix(origin));
    if (inv == null) return origin;
    final startLocal = MatrixUtils.transformPoint(inv, _dragStartPage);
    final currLocal = MatrixUtils.transformPoint(inv, pagePt);
    final d = currLocal - startLocal;

    var left = 0.0;
    var top = 0.0;
    var right = origin.width;
    var bottom = origin.height;
    const minSize = 24.0;

    if (idx == 0 || idx == 6 || idx == 7) {
      left = math.min(right - minSize, d.dx);
    }
    if (idx == 2 || idx == 3 || idx == 4) {
      right = math.max(left + minSize, origin.width + d.dx);
    }
    if (idx == 0 || idx == 1 || idx == 2) {
      top = math.min(bottom - minSize, d.dy);
    }
    if (idx == 4 || idx == 5 || idx == 6) {
      bottom = math.max(top + minSize, origin.height + d.dy);
    }

    final newW = right - left;
    final newH = bottom - top;
    final oldCenter = Offset(origin.width / 2.0, origin.height / 2.0);
    final newCenterLocal = Offset(left + newW / 2.0, top + newH / 2.0);
    final worldCenter = MatrixUtils.transformPoint(
      comicElementMatrix(origin),
      newCenterLocal,
    );
    final oldWorldCenter = MatrixUtils.transformPoint(
      comicElementMatrix(origin),
      oldCenter,
    );
    final centerShift = worldCenter - oldWorldCenter;
    final nextCenter = Offset(
      origin.x + origin.width / 2.0 + centerShift.dx,
      origin.y + origin.height / 2.0 + centerShift.dy,
    );

    return origin.copyWith(
      x: nextCenter.dx - newW / 2.0,
      y: nextCenter.dy - newH / 2.0,
      width: newW,
      height: newH,
    );
  }

  void _onPointerUp(PointerUpEvent event) {
    if (_isOverview) {
      _onOverviewPointerUp(event);
      return;
    }

    final kind = _dragKind;
    if (kind == _DragKind.none) return;

    final draftPanel = _draftPanel;
    final draftElement = _draftElement;
    final cutStart = _cutStart;
    final cutEnd = _cutEnd;
    final draftRect = _draftPanelRect;
    final liveStroke = _liveStroke;

    _cancelAllInteractions();

    switch (kind) {
      case _DragKind.movePanel:
      case _DragKind.panelVertex:
      case _DragKind.panelEdge:
      case _DragKind.panelRotate:
      case _DragKind.adjustPanelImage:
        if (draftPanel != null) {
          widget.callbacks.onPanelUpdated?.call(draftPanel, commit: true);
        }
        return;

      case _DragKind.moveElement:
      case _DragKind.elementResize:
      case _DragKind.elementRotate:
      case _DragKind.bubbleTail:
        if (draftElement != null) {
          widget.callbacks.onElementUpdated?.call(draftElement, commit: true);
        }
        return;

      case _DragKind.cut:
        if (cutStart != null &&
            cutEnd != null &&
            (cutEnd - cutStart).distance >= 8.0) {
          _commitCut(cutStart, cutEnd);
        }
        return;

      case _DragKind.newPanel:
        if (draftRect != null) {
          _commitNewPanel(draftRect);
        }
        return;

      case _DragKind.drawStroke:
        if (liveStroke != null && liveStroke.points.isNotEmpty) {
          widget.callbacks.onAddStroke?.call(liveStroke);
        }
        return;

      case _DragKind.pan:
      case _DragKind.characterMarker:
      case _DragKind.overviewDragPage:
      case _DragKind.none:
        return;
    }
  }

  void _commitCut(Offset start, Offset end) {
    final page = widget.state.page;
    final unlocked = _unlockedVisibleLayerIds(page);
    for (final panel in page.panels) {
      if (!unlocked.contains(panel.layerId)) continue;
      final hits = comicCutIntersections(
        panel,
        start,
        end,
        cornerThreshold: 12.0 / _scale,
      );
      if (hits.length >= 2) {
        final cutPath = [hits.first.point, hits.last.point];
        if (splitPolygonAlongPath(
              panel.points,
              cutPath,
              gutter: widget.state.gutter,
            ) !=
            null) {
          widget.callbacks.onSplitPanel?.call(panel.id, cutPath);
          continue;
        }
      }
      if (splitPolygon(
            panel.points,
            start,
            end,
            gutter: widget.state.gutter,
          ) !=
          null) {
        widget.callbacks.onSplitPanel?.call(panel.id, [start, end]);
      }
    }
  }

  void _commitNewPanel(Rect rawRect) {
    final page = widget.state.page;
    final pageRect = Rect.fromLTWH(
      0,
      0,
      page.width.toDouble(),
      page.height.toDouble(),
    );
    final clipped = rawRect.intersect(pageRect);
    if (clipped.width < 28 || clipped.height < 28) return;

    final isOverlay = widget.state.activeTool == ComicTool.overlay;
    final layerId = _resolveLayerId(
      page,
      isOverlay ? ComicLayerKind.overlay : ComicLayerKind.panel,
    );
    final points = rectPolygon(
      clipped.left,
      clipped.top,
      clipped.width,
      clipped.height,
    );
    if (!isUsablePolygon(points)) return;

    final panel = ComicPanel(
      id: _uuid.v4(),
      type: isOverlay ? ComicPanelType.overlay : ComicPanelType.normal,
      layerId: layerId,
      order: (page.panels.length + 1).toDouble(),
      section: isOverlay ? -1 : widget.state.activeSection,
      points: points,
      borderWidth: comicDefaultFrameWidth,
    );
    widget.callbacks.onAddPanel?.call(panel);
    widget.callbacks.onToolChanged?.call(ComicTool.select);
  }

  void _placeBubbleAt(Offset pagePt) {
    final page = widget.state.page;
    final preset = widget.state.activeBubblePreset;
    const w = 220.0;
    final h = (w / preset.aspectRatio).clamp(110.0, 320.0);
    final el = ComicElement(
      id: _uuid.v4(),
      kind: ComicElementKind.bubble,
      name: preset.nameZh,
      layerId: _resolveLayerId(page, ComicLayerKind.bubble),
      order: (page.elements.length + 1).toDouble(),
      x: (pagePt.dx - w / 2).clamp(0.0, math.max(0.0, page.width - w)),
      y: (pagePt.dy - h / 2).clamp(0.0, math.max(0.0, page.height - h)),
      width: w,
      height: h,
      bubble: SpeechBubbleSpec(preset: preset),
      text: '台词文本',
      writingMode: widget.state.activeWritingMode,
      fontSize: 24.0,
    );
    widget.callbacks.onAddElement?.call(el);
    widget.callbacks.onToolChanged?.call(ComicTool.select);
  }

  void _placeTextAt(Offset pagePt) {
    final page = widget.state.page;
    final isVert = widget.state.activeWritingMode == ComicWritingMode.verticalRl;
    final w = isVert ? 120.0 : 240.0;
    final h = isVert ? 240.0 : 96.0;
    final el = ComicElement(
      id: _uuid.v4(),
      kind: ComicElementKind.text,
      name: '文字',
      layerId: _resolveLayerId(page, ComicLayerKind.text),
      order: (page.elements.length + 1).toDouble(),
      x: (pagePt.dx - w / 2).clamp(0.0, math.max(0.0, page.width - w)),
      y: (pagePt.dy - h / 2).clamp(0.0, math.max(0.0, page.height - h)),
      width: w,
      height: h,
      text: '双击编辑文字',
      writingMode: widget.state.activeWritingMode,
      fontSize: 28.0,
      textStrokeWidth: 2.0,
    );
    widget.callbacks.onAddElement?.call(el);
    widget.callbacks.onToolChanged?.call(ComicTool.select);
  }

  String _resolveLayerId(ComicPage page, ComicLayerKind preferred) {
    final ready = page.ensureLayers();
    if (widget.state.activeLayerId != null) {
      for (final l in ready.layers) {
        if (l.id == widget.state.activeLayerId && !l.locked && l.visible) {
          return l.id;
        }
      }
    }
    for (final l in ready.layers) {
      if (l.kind == preferred && !l.locked) return l.id;
    }
    return ready.layers.last.id;
  }

  Future<void> _openInlineTextEditor(ComicElement el) async {
    final controller = TextEditingController(text: el.text);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final c = ctx.ui;
        return Dialog(
          backgroundColor: c.raised,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: c.line),
          ),
          child: SizedBox(
            width: 340,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  Text(
                    el.kind == ComicElementKind.bubble ? '编辑气泡台词' : '编辑漫画文字',
                    style: UiText.sans(
                      14,
                      weight: FontWeight.w700,
                      color: c.ink,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: GenFormat.promptBg(c),
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(color: c.line),
                    ),
                    child: TextField(
                      controller: controller,
                      autofocus: true,
                      maxLines: 5,
                      style: UiText.sans(13, color: c.ink),
                      decoration: uiBareDecoration(hintText: '输入台词，支持回车换行…'),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    spacing: 8,
                    children: [
                      UiBtn(
                        onTap: () => Navigator.of(ctx).pop(),
                        children: const [Text('取消')],
                      ),
                      UiBtn(
                        tone: UiBtnTone.primary,
                        onTap: () => Navigator.of(ctx).pop(controller.text),
                        children: const [Text('确定')],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    controller.dispose();
    if (result != null && mounted) {
      widget.callbacks.onElementUpdated?.call(
        el.copyWith(text: result),
        commit: true,
      );
    }
  }

  Future<void> _openPageSizeDialog() async {
    final page = widget.state.page;
    final wCtrl = TextEditingController(text: '${page.width}');
    final hCtrl = TextEditingController(text: '${page.height}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final c = ctx.ui;
        return Dialog(
          backgroundColor: c.raised,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: c.line),
          ),
          child: SizedBox(
            width: 300,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  Text(
                    '自定义漫画页尺寸',
                    style: UiText.sans(
                      14,
                      weight: FontWeight.w700,
                      color: c.ink,
                    ),
                  ),
                  Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: _LabeledMonoInput(
                          label: '宽 (px)',
                          controller: wCtrl,
                        ),
                      ),
                      Expanded(
                        child: _LabeledMonoInput(
                          label: '高 (px)',
                          controller: hCtrl,
                        ),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final preset in const [
                        ('竖版标清', 896, 1280),
                        ('横版标清', 1280, 896),
                        ('日漫 B5', 1448, 2048),
                        ('条漫长页', 960, 2400),
                      ])
                        UiFilterChip(
                          label: '${preset.$1} ${preset.$2}×${preset.$3}',
                          selected:
                              page.width == preset.$2 &&
                              page.height == preset.$3,
                          onTap: () {
                            wCtrl.text = '${preset.$2}';
                            hCtrl.text = '${preset.$3}';
                          },
                        ),
                    ],
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    spacing: 8,
                    children: [
                      UiBtn(
                        onTap: () => Navigator.of(ctx).pop(false),
                        children: const [Text('取消')],
                      ),
                      UiBtn(
                        tone: UiBtnTone.primary,
                        onTap: () => Navigator.of(ctx).pop(true),
                        children: const [Text('应用')],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (ok == true && mounted) {
      final w = int.tryParse(wCtrl.text.trim())?.clamp(256, 8192);
      final h = int.tryParse(hCtrl.text.trim())?.clamp(256, 8192);
      if (w != null && h != null) {
        widget.callbacks.onPageSizeChanged?.call(w, h);
      }
    }
    wCtrl.dispose();
    hCtrl.dispose();
  }

  MouseCursor _cursorForState() {
    if (_eyedropperActive) {
      return SystemMouseCursors.precise;
    }
    if (_tabOverlayActive) {
      return SystemMouseCursors.click;
    }
    if (_dragKind == _DragKind.overviewDragPage) {
      return SystemMouseCursors.grabbing;
    }
    if (_dragKind == _DragKind.pan ||
        _spaceDown ||
        (!_isOverview && widget.state.activeTool == ComicTool.hand)) {
      return _dragKind == _DragKind.pan
          ? SystemMouseCursors.grabbing
          : SystemMouseCursors.grab;
    }
    if (_isOverview) {
      if (_hoveredOverviewPageId != null || _hoveredAddCard) {
        return SystemMouseCursors.click;
      }
      return SystemMouseCursors.grab;
    }
    if (widget.state.isAdjustingImage) return SystemMouseCursors.move;
    return switch (widget.state.activeTool) {
      ComicTool.cut ||
      ComicTool.rectangle ||
      ComicTool.overlay ||
      ComicTool.brush ||
      ComicTool.eraser => SystemMouseCursors.precise,
      ComicTool.text => SystemMouseCursors.text,
      ComicTool.zoom => SystemMouseCursors.zoomIn,
      _ => SystemMouseCursors.basic,
    };
  }

  Rect _elementWorldAabb(ComicElement el) {
    final m = comicElementMatrix(el);
    final p0 = MatrixUtils.transformPoint(m, Offset.zero);
    final p1 = MatrixUtils.transformPoint(m, Offset(el.width, 0));
    final p2 = MatrixUtils.transformPoint(m, Offset(el.width, el.height));
    final p3 = MatrixUtils.transformPoint(m, Offset(0, el.height));
    final minX = math.min(math.min(p0.dx, p1.dx), math.min(p2.dx, p3.dx));
    final minY = math.min(math.min(p0.dy, p1.dy), math.min(p2.dy, p3.dy));
    final maxX = math.max(math.max(p0.dx, p1.dx), math.max(p2.dx, p3.dx));
    final maxY = math.max(math.max(p0.dy, p1.dy), math.max(p2.dy, p3.dy));
    final pad = el.featherPx + el.textStrokeWidth + 4.0;
    return Rect.fromLTRB(minX - pad, minY - pad, maxX + pad, maxY + pad);
  }

  Rect _renderItemWorldBounds(ComicRenderItem item) {
    switch (item) {
      case ComicPanelRenderItem(:final panel):
        return panelBounds(panel.points).inflate(panel.borderWidth + 2.0);
      case ComicElementRenderItem(:final element):
        return _elementWorldAabb(element);
      case ComicStrokeRenderItem(:final stroke):
        if (stroke.points.isEmpty) return Rect.zero;
        var minX = stroke.points.first.dx;
        var minY = stroke.points.first.dy;
        var maxX = minX;
        var maxY = minY;
        for (final pt in stroke.points) {
          if (pt.dx < minX) minX = pt.dx;
          if (pt.dy < minY) minY = pt.dy;
          if (pt.dx > maxX) maxX = pt.dx;
          if (pt.dy > maxY) maxY = pt.dy;
        }
        return Rect.fromLTRB(minX, minY, maxX, maxY).inflate(
          stroke.strokeWidth / 2.0 + 2.0,
        );
    }
  }

  /// 仅当当前拖拽对象上方不存在任何与其重叠的可见绘制项时，才启用独立顶层草稿层（Layer 0.5）；
  /// 否则回退到 Layer 0 按真实 z-order 有序绘制，避免拖底层分镜时遮挡上层气泡/贴纸/叠格。
  bool _canIsolateDraftInTopLayer(ComicPage committedPage) {
    final draftPanel = _draftPanel;
    final draftElement = _draftElement;
    if (draftPanel == null && draftElement == null) return false;

    final items = comicRenderItems(committedPage);
    var targetIdx = -1;
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (draftPanel != null &&
          item is ComicPanelRenderItem &&
          item.panel.id == draftPanel.id) {
        targetIdx = i;
        break;
      }
      if (draftElement != null &&
          item is ComicElementRenderItem &&
          item.element.id == draftElement.id) {
        targetIdx = i;
        break;
      }
    }
    if (targetIdx < 0) return false;
    if (targetIdx == items.length - 1) return true;

    final draftBounds = draftPanel != null
        ? panelBounds(draftPanel.points).inflate(draftPanel.borderWidth + 2.0)
        : _elementWorldAabb(draftElement!);

    for (var i = targetIdx + 1; i < items.length; i++) {
      final upper = items[i];
      if (upper.layer.opacity <= 0) continue;
      if (_renderItemWorldBounds(upper).overlaps(draftBounds)) {
        return false;
      }
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    widget.onChromeBuild?.call();
    final c = context.ui;
    final theme = Theme.of(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final layout = _computeLayout();
    final pages = widget.state.effectivePages;
    final committedPage = widget.state.page;
    final page = _effectivePage;
    final activePanel = _activePanel(page);
    final activeElement = _activeElement(page);
    final channelActive =
        widget.state.channelBackdropActive ||
        ChannelHostBackdropScope.activeOf(context);
    final guideExpanded = _localGuideExpanded ?? widget.state.showGuideCard;
    final textCacheVersion = ComicPageRenderEngine.textRenderCacheVersion;

    // 静态 Layer 0（预构建在相机 ValueListenableBuilder 之外，通过 child 参数透传）：
    // 仅当被拖拽对象上方无重叠可见项时剥离到 Layer 0.5（确保 0 遮挡上层气泡/贴纸）；
    // 否则 Layer 0 按真实 z-order 绘制 _effectivePage。
    final isolateDraft = !_isOverview && _canIsolateDraftInTopLayer(committedPage);
    final excludedPanels = (isolateDraft && _draftPanel != null)
        ? <String>{_draftPanel!.id}
        : const <String>{};
    final excludedElements = (isolateDraft && _draftElement != null)
        ? <String>{_draftElement!.id}
        : const <String>{};
    final staticPageBoundary = !_isOverview
        ? RepaintBoundary(
            key: const Key('comic-static-page-boundary'),
            child: CustomPaint(
              painter: ComicPagePainter(
                page: isolateDraft ? committedPage : page,
                decodedImages: widget.state.decodedImages,
                decodedImagesRevision: widget.state.decodedImagesRevision,
                textCacheVersion: textCacheVersion,
                drawPaperShadow: true,
                isDarkTheme: c.dark,
                imageFilterQuality:
                    (!isolateDraft &&
                            (_draftPanel != null || _draftElement != null))
                        ? FilterQuality.low
                        : FilterQuality.medium,
                excludedPanelIds: excludedPanels,
                excludedElementIds: excludedElements,
                onPaintCallback: widget.onStaticPagePaint,
              ),
            ),
          )
        : null;

    return Focus(
      focusNode: _focusNode,
      onKeyEvent: _handleKeyEvent,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          if (_viewportSize != size) {
            final needFirstFit =
                !_hasInitialFit && size.width > 40 && size.height > 40;
            _viewportSize = size;
            if (needFirstFit) {
              _hasInitialFit = true;
              _lastHandledMode = widget.state.viewMode;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted) return;
                _fitCurrentMode(fitAll: false, animate: false);
              });
            }
          }

          return DragTarget<ComicTemplate>(
            onWillAcceptWithDetails: (_) => _isOverview,
            onMove: (details) {
              if (!_isOverview) return;
              final box =
                  _canvasKey.currentContext?.findRenderObject() as RenderBox?;
              if (box == null) return;
              final local = box.globalToLocal(details.offset);
              final worldPt = _viewportToWorld(local);
              final cardSize = layout.addCardRect.size;
              final draggedTopLeft = Offset(
                worldPt.dx - cardSize.width / 2.0,
                worldPt.dy - cardSize.height / 2.0,
              );
              final drop = computeComicOverviewDropTarget(
                layout: layout,
                draggingPageId: '__dragging_template__',
                draggedTopLeftWorld: draggedTopLeft,
                pointerWorld: worldPt,
              );
              setState(() {
                _draggingTemplateHover = details.data;
                _templateDropPreview = drop;
              });
            },
            onLeave: (_) {
              if (_draggingTemplateHover != null ||
                  _templateDropPreview != null) {
                setState(() {
                  _draggingTemplateHover = null;
                  _templateDropPreview = null;
                });
              }
            },
            onAcceptWithDetails: (details) {
              final drop = _templateDropPreview;
              setState(() {
                _draggingTemplateHover = null;
                _templateDropPreview = null;
              });
              if (!_isOverview) return;
              if (drop != null && drop.isReorder && drop.insertIndex != null) {
                widget.callbacks.onDropTemplateOnOverview?.call(
                  details.data,
                  insertIndex: drop.insertIndex,
                );
              } else {
                final box =
                    _canvasKey.currentContext?.findRenderObject() as RenderBox?;
                Offset? worldPos = drop?.freePosition;
                if (worldPos == null && box != null) {
                  final local = box.globalToLocal(details.offset);
                  final worldPt = _viewportToWorld(local);
                  final cardSize = layout.addCardRect.size;
                  worldPos = Offset(
                    worldPt.dx - cardSize.width / 2.0,
                    worldPt.dy - cardSize.height / 2.0,
                  );
                }
                widget.callbacks.onDropTemplateOnOverview?.call(
                  details.data,
                  worldPosition: worldPos,
                );
              }
            },
            builder: (context, tplCandidates, _) =>
                DragTarget<ComicStickerViewItem>(
                  onWillAcceptWithDetails: (_) => !_isOverview,
                  onAcceptWithDetails: (details) {
                    if (_isOverview) return;
                    final box =
                        _canvasKey.currentContext?.findRenderObject()
                            as RenderBox?;
                    if (box == null) return;
                    final local = box.globalToLocal(details.offset);
                    final pagePt = _viewportToPage(local);
                    widget.callbacks.onDropStickerAt?.call(
                      details.data,
                      pagePt,
                    );
                  },
                  builder: (context, candidateData, _) {
                    final dropHover = !_isOverview && candidateData.isNotEmpty;
                    final tplHover = _isOverview && tplCandidates.isNotEmpty;
                    return Stack(
                      key: _canvasKey,
                      clipBehavior: Clip.hardEdge,
                      children: [
                        // 1~4. 相机响应视口层（由 _cameraTick 独立局部驱动，平移缩放绝不触发外层工具栏/属性卡重建）
                        Positioned.fill(
                          child: ValueListenableBuilder<int>(
                            valueListenable: _cameraTick,
                            child: staticPageBoundary,
                            builder: (context, _, cachedStaticPage) {
                              final exitThreshold = _pageZoomOutExitThreshold(
                                layout,
                                page,
                              );
                              final zoomOutPreviewOpacity =
                                  (!_isOverview &&
                                      _transitionPhase ==
                                          _TransitionPhase.none &&
                                      !widget.state.isAdjustingImage &&
                                      _scale <= exitThreshold + 0.10)
                                  ? (((exitThreshold + 0.10 - _scale) / 0.10)
                                            .clamp(0.0, 1.0) *
                                        0.45)
                                  : 0.0;
                              final baseSiblingOpacity =
                                  switch (_transitionPhase) {
                                    _TransitionPhase.enteringPageEdit =>
                                      (1.0 -
                                              Curves.easeOut.transform(
                                                _cameraAnimCtrl.value,
                                              ))
                                          .clamp(0.0, 1.0),
                                    _TransitionPhase.exitingToOverview =>
                                      Curves.easeInOut
                                          .transform(_cameraAnimCtrl.value)
                                          .clamp(0.0, 1.0),
                                    _TransitionPhase.none =>
                                      _isOverview ? 1.0 : 0.0,
                                  };
                              final siblingOpacity = math.max(
                                baseSiblingOpacity,
                                zoomOutPreviewOpacity,
                              );
                              final showOverviewWorld =
                                  _isOverview || siblingOpacity > 0.01;

                              return Stack(
                                clipBehavior: Clip.hardEdge,
                                children: [
                                  // 1. 统一无限画布底座 + 指针交互层
                                  Positioned.fill(
                                    child: MouseRegion(
                                      cursor: _cursorForState(),
                                      onHover: _onPointerHover,
                                      child: Listener(
                                        behavior: HitTestBehavior.opaque,
                                        onPointerSignal: _onPointerSignal,
                                        onPointerDown: _onPointerDown,
                                        onPointerMove: _onPointerMove,
                                        onPointerUp: _onPointerUp,
                                        onPointerCancel: (_) =>
                                            _cancelAllInteractions(),
                                        child: channelActive
                                            ? const SizedBox.expand()
                                            : RepaintBoundary(
                                                child: CustomPaint(
                                                  painter:
                                                      CanvasPixelBackgroundPainter(
                                                        camera: CanvasCamera(
                                                          offset: _pan,
                                                          scale: _scale,
                                                        ),
                                                        theme: theme,
                                                        devicePixelRatio: dpr,
                                                      ),
                                                  child:
                                                      const SizedBox.expand(),
                                                ),
                                              ),
                                      ),
                                    ),
                                  ),

                                  // 2. 无限画布多页总览世界（及进入/退出平滑过渡期可见的相邻页）
                                  if (showOverviewWorld)
                                    ..._buildOverviewWorldLayers(
                                      context,
                                      c: c,
                                      viewport: size,
                                      layout: layout,
                                      pages: pages,
                                      siblingOpacity: siblingOpacity,
                                    ),

                                  // 3. 分页精编三层隔离（Layer 0 GPU Transform 静态页 + Layer 0.5 单对象草稿 + Layer 1 交互覆层）
                                  if (!_isOverview && cachedStaticPage != null)
                                    ..._buildActivePageEditLayers(
                                      context,
                                      c: c,
                                      layout: layout,
                                      page: page,
                                      staticPageChild: cachedStaticPage,
                                      isolateDraft: isolateDraft,
                                    ),

                                  // 拖入贴纸高亮边界
                                  if (dropHover)
                                    Positioned.fill(
                                      child: IgnorePointer(
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: c.evo.withValues(
                                              alpha: 0.06,
                                            ),
                                            border: Border.all(
                                              color: c.evo,
                                              width: 2,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),

                                  // 模板拖入总览画布实时落点预览（蓝色插入条或自由落点轮廓）
                                  if (tplHover && _templateDropPreview != null)
                                    ..._buildTemplateDropPreviewOverlay(
                                      c: c,
                                      layout: layout,
                                      drop: _templateDropPreview!,
                                      template: _draggingTemplateHover,
                                    ),

                                  // 4. 分页精编：跟随选中画框的 4 键迷你悬浮操作条
                                  if (!_isOverview &&
                                      !_tabOverlayActive &&
                                      !_eyedropperActive &&
                                      activePanel != null &&
                                      activeElement == null &&
                                      _dragKind == _DragKind.none)
                                    _buildPanelFloatingBar(
                                      context,
                                      activePanel,
                                      size,
                                    ),
                                ],
                              );
                            },
                          ),
                        ),

                        // 4.5. WOF 无边框窗口顶部拖拽与双击最大化区（对齐 gen_canvas.dart:167-176，
                        // 位于画布 Listener 之上、顶部居中 GenFloat 浮岛之下）
                        if (WindowChromeScope.dragOf(context))
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            height: math.max(
                              44.0,
                              WindowChromeScope.heightOf(context),
                            ),
                            child: const WindowDragArea(
                              key: Key('comic-canvas-window-drag'),
                            ),
                          ),

                        // 5. 顶部居中 `GenFloat`（独立 RepaintBoundary 隔离 + 自动避让无边框窗口三键）
                        Positioned(
                          top: 10,
                          left: 10,
                          right: 10,
                          height: 96,
                          child: RepaintBoundary(
                            child: WindowSafeTopToolbar(
                              outsideRightWidth: widget.state.outsideRightWidth,
                              topInset: 10,
                              child: _isOverview
                                  ? _buildOverviewTopToolbar(
                                      context,
                                      layout,
                                      pages,
                                    )
                                  : _buildTopToolbar(
                                      context,
                                      page,
                                      activePanel,
                                    ),
                            ),
                          ),
                        ),

                        // 6. 长按拖拽分页态微型浮标提示
                        if (_isOverview && _overviewLongPressTriggered)
                          Positioned(
                            top: 56,
                            left: 0,
                            right: 0,
                            child: IgnorePointer(
                              child: Center(
                                child: GenFloat(
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        spacing: 6,
                                        children: [
                                          Container(
                                            width: 7,
                                            height: 7,
                                            decoration: BoxDecoration(
                                              color: c.brand,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                          Text(
                                            _overviewDropResult?.isReorder ==
                                                    true
                                                ? '松手插入至第 ${(_overviewDropResult!.insertIndex ?? 0) + 1} 页位 · Esc 取消'
                                                : '松手自由放置在画布当前坐标 · Esc 取消',
                                            style: UiText.sans(
                                              12,
                                              weight: FontWeight.w500,
                                              color: c.ink,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),

                        // 7. 分页精编：左侧竖排 `GenFloat` 工具条（独立 RepaintBoundary 隔离）
                        if (!_isOverview)
                          Positioned(
                            left: 10,
                            top: 60,
                            bottom: 60,
                            child: Align(
                              alignment: Alignment.topLeft,
                              child: RepaintBoundary(
                                child: _buildLeftToolRail(context),
                              ),
                            ),
                          ),

                        // 8. 底部居中 `GenFloat`（独立 RepaintBoundary 隔离）
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 10,
                          child: Center(
                            child: RepaintBoundary(
                              child: _isOverview
                                  ? _buildOverviewBottomBar(context)
                                  : _buildBottomNavBar(context),
                            ),
                          ),
                        ),

                        // 9. 分页精编：选中元素属性微调浮层（独立 RepaintBoundary 隔离）
                        if (!_isOverview && activeElement != null)
                          Positioned(
                            right: 12,
                            top: 60,
                            bottom: 58,
                            child: Align(
                              alignment: Alignment.topRight,
                              child: RepaintBoundary(
                                child: _ElementPropertyCard(
                                  element: activeElement,
                                  fonts: widget.state.fonts,
                                  textPresets: widget.state.textPresets,
                                  recentColors: widget.state.recentColors,
                                  onColorCommitted:
                                      widget.callbacks.onColorCommitted,
                                  onPickFromCanvas: (cb) =>
                                      _startCanvasEyedropper(cb),
                                  onImportCustomFont:
                                      widget.callbacks.onImportCustomFont,
                                  onOpenCustomFontsFolder:
                                      widget.callbacks.onOpenCustomFontsFolder,
                                  onRefreshFonts:
                                      widget.callbacks.onRefreshFonts,
                                  onDeleteCustomFont:
                                      widget.callbacks.onDeleteCustomFont,
                                  onSaveCustomTextPreset:
                                      widget.callbacks.onSaveCustomTextPreset,
                                  onDeleteCustomTextPreset:
                                      widget.callbacks.onDeleteCustomTextPreset,
                                  onChanged: (next) => widget
                                      .callbacks
                                      .onElementUpdated
                                      ?.call(next, commit: true),
                                  onDelete: () => widget
                                      .callbacks
                                      .onDeleteElement
                                      ?.call(activeElement.id),
                                  onEditText: () =>
                                      _openInlineTextEditor(activeElement),
                                ),
                              ),
                            ),
                          ),

                        // 10. 右下角 WOF 风格快捷键操作指南浮条（独立 RepaintBoundary 隔离）
                        Positioned(
                          right: 12,
                          bottom: 12,
                          child: RepaintBoundary(
                            child: _ComicShortcutGuideOverlay(
                              isOverview: _isOverview,
                              expanded: guideExpanded,
                              onToggle: (next) {
                                setState(() => _localGuideExpanded = next);
                                widget.callbacks.onToggleGuideCard?.call(next);
                              },
                            ),
                          ),
                        ),

                        // 11. 画布吸管实时取色放大预览浮标（ValueListenableBuilder 局部更新，0 次重建画布）
                        if (_eyedropperActive)
                          ValueListenableBuilder<
                            ({Offset? viewport, Color color})
                          >(
                            valueListenable: _eyedropperPreview,
                            builder: (context, preview, _) {
                              final vp = preview.viewport;
                              if (vp == null) return const SizedBox.shrink();
                              return Positioned(
                                left: (vp.dx + 18).clamp(
                                  12.0,
                                  math.max(12.0, size.width - 148),
                                ),
                                top: (vp.dy - 44).clamp(
                                  12.0,
                                  math.max(12.0, size.height - 48),
                                ),
                                child: IgnorePointer(
                                  child: GenFloat(
                                    children: [
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          spacing: 7,
                                          children: [
                                            Container(
                                              width: 18,
                                              height: 18,
                                              decoration: BoxDecoration(
                                                color: preview.color,
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                  color: Colors.white,
                                                  width: 2,
                                                ),
                                              ),
                                            ),
                                            Text(
                                              ComicColorPresets.toHex(
                                                preview.color,
                                                includeAlpha: false,
                                              ),
                                              style: UiText.mono(
                                                11.5,
                                                weight: FontWeight.w600,
                                                color: c.ink,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                      ],
                    );
                  },
                ),
          );
        },
      ),
    );
  }

  List<Widget> _buildTemplateDropPreviewOverlay({
    required UiColors c,
    required ComicOverviewLayout layout,
    required ComicOverviewDropResult drop,
    required ComicTemplate? template,
  }) {
    final result = <Widget>[];
    if (drop.isReorder && drop.indicatorRect != null) {
      final r = drop.indicatorRect!;
      final barScreen = Rect.fromLTWH(
        r.left * _scale + _pan.dx,
        r.top * _scale + _pan.dy,
        math.max(6.0, r.width * _scale),
        r.height * _scale,
      );
      result.add(
        Positioned(
          left: barScreen.center.dx - barScreen.width / 2,
          top: barScreen.top,
          width: barScreen.width,
          height: barScreen.height,
          child: IgnorePointer(
            child: Container(
              decoration: BoxDecoration(
                color: c.brand,
                borderRadius: BorderRadius.circular(99),
                boxShadow: [
                  BoxShadow(
                    color: c.brand.withValues(alpha: 0.55),
                    blurRadius: 12,
                    spreadRadius: 1,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    } else if (!drop.isReorder && drop.freePosition != null) {
      final fp = drop.freePosition!;
      final cardSize = layout.addCardRect.size;
      final freeScreen = Rect.fromLTWH(
        fp.dx * _scale + _pan.dx,
        fp.dy * _scale + _pan.dy,
        cardSize.width * _scale,
        cardSize.height * _scale,
      );
      result.add(
        Positioned(
          left: freeScreen.left,
          top: freeScreen.top,
          width: freeScreen.width,
          height: freeScreen.height,
          child: IgnorePointer(
            child: CustomPaint(
              painter: _DashedBoxPainter(
                color: c.brand,
                fillColor: c.brand.withValues(alpha: 0.10),
                radius: 8,
              ),
              child: template == null
                  ? null
                  : Padding(
                      padding: const EdgeInsets.all(6),
                      child: CustomPaint(
                        painter: ComicTemplateThumbPainter(
                          template: template,
                          colors: c,
                          mirrorRtl: widget.state.mirrorTemplateForRtl,
                        ),
                      ),
                    ),
            ),
          ),
        ),
      );
    }

    if (template != null) {
      result.add(
        Positioned(
          top: 56,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: Center(
              child: GenFloat(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    child: Text(
                      drop.isReorder
                          ? '松手在第 ${(drop.insertIndex ?? 0) + 1} 页位新建「${template.nameZh}」'
                          : '松手在画布自由位置新建「${template.nameZh}」',
                      style: UiText.sans(
                        12,
                        weight: FontWeight.w600,
                        color: c.brand,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return result;
  }

  // ───────────────────────── 多页总览世界渲染层 ─────────────────────────

  List<Widget> _buildOverviewWorldLayers(
    BuildContext context, {
    required UiColors c,
    required Size viewport,
    required ComicOverviewLayout layout,
    required List<ComicPage> pages,
    required double siblingOpacity,
  }) {
    final cullRect = (Offset.zero & viewport).inflate(180.0);
    final pageMap = {for (final p in pages) p.id: p};
    final orderedSlots = [...layout.gridSlots, ...layout.customSlots];

    final widgets = <Widget>[];

    // 1. 常规（未拖拽）页面槽位
    for (final slot in orderedSlots) {
      // 分页精编过渡期：当前页由精编层绘制，避免重影
      if (!_isOverview && slot.pageId == widget.state.page.id) continue;

      final page = pageMap[slot.pageId];
      if (page == null) continue;

      final screenRect = Rect.fromLTWH(
        slot.rect.left * _scale + _pan.dx,
        slot.rect.top * _scale + _pan.dy,
        slot.rect.width * _scale,
        slot.rect.height * _scale,
      );
      if (!screenRect.overlaps(cullRect)) continue;

      final isBeingDragged =
          _overviewLongPressTriggered && _draggingOverviewPageId == slot.pageId;
      final isActive = slot.pageId == widget.state.page.id;
      final isHover = _hoveredOverviewPageId == slot.pageId;

      if (isBeingDragged) {
        // 原位置显示虚线幽灵槽位轮廓
        widgets.add(
          Positioned(
            left: screenRect.left,
            top: screenRect.top,
            width: screenRect.width,
            height: screenRect.height,
            child: IgnorePointer(
              child: CustomPaint(
                painter: _DashedBoxPainter(
                  color: c.strong.withValues(alpha: 0.45),
                  fillColor: c.control.withValues(alpha: 0.14),
                  radius: 6,
                ),
              ),
            ),
          ),
        );
        continue;
      }

      widgets.add(
        _buildOverviewPageCard(
          c: c,
          page: page,
          slot: slot,
          screenRect: screenRect,
          isActive: isActive,
          isHover: isHover,
          opacity: _isOverview ? 1.0 : siblingOpacity,
        ),
      );
    }

    // 2. 末尾「+ 新建一页」虚线卡片
    final addScreenRect = Rect.fromLTWH(
      layout.addCardRect.left * _scale + _pan.dx,
      layout.addCardRect.top * _scale + _pan.dy,
      layout.addCardRect.width * _scale,
      layout.addCardRect.height * _scale,
    );
    if (addScreenRect.overlaps(cullRect) && siblingOpacity > 0.01) {
      widgets.add(
        Positioned(
          left: addScreenRect.left,
          top: addScreenRect.top,
          width: addScreenRect.width,
          height: addScreenRect.height,
          child: IgnorePointer(
            child: Opacity(
              opacity: _isOverview ? 1.0 : siblingOpacity,
              child: CustomPaint(
                painter: _DashedBoxPainter(
                  color: _hoveredAddCard
                      ? c.accent
                      : c.strong.withValues(alpha: 0.55),
                  fillColor: _hoveredAddCard
                      ? c.accent.withValues(alpha: 0.10)
                      : c.card.withValues(alpha: c.dark ? 0.32 : 0.45),
                  radius: 8,
                ),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 8,
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: _hoveredAddCard
                                  ? c.accent.withValues(alpha: 0.16)
                                  : c.control.withValues(alpha: 0.8),
                              shape: BoxShape.circle,
                            ),
                            child: UiGlyph(
                              UiGlyphs.plus,
                              size: 20,
                              color: _hoveredAddCard ? c.accent : c.muted,
                            ),
                          ),
                          Text(
                            '新建一页',
                            style: UiText.sans(
                              13,
                              weight: FontWeight.w600,
                              color: _hoveredAddCard ? c.accent : c.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    // 3. 长按拖拽时的蓝色插入指示条 / 自由落点轮廓
    if (_isOverview &&
        _overviewLongPressTriggered &&
        _overviewDropResult != null) {
      final drop = _overviewDropResult!;
      if (drop.isReorder && drop.indicatorRect != null) {
        final r = drop.indicatorRect!;
        final barScreen = Rect.fromLTWH(
          r.left * _scale + _pan.dx,
          r.top * _scale + _pan.dy,
          math.max(4.0, r.width * _scale),
          r.height * _scale,
        );
        widgets.add(
          Positioned(
            left: barScreen.center.dx - math.max(3.0, barScreen.width / 2),
            top: barScreen.top,
            width: math.max(6.0, barScreen.width),
            height: barScreen.height,
            child: IgnorePointer(
              child: Container(
                decoration: BoxDecoration(
                  color: c.brand,
                  borderRadius: BorderRadius.circular(99),
                  boxShadow: [
                    BoxShadow(
                      color: c.brand.withValues(alpha: 0.55),
                      blurRadius: 12,
                      spreadRadius: 1,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      } else if (!drop.isReorder &&
          drop.freePosition != null &&
          _draggingOverviewPageId != null) {
        final draggingPage = pageMap[_draggingOverviewPageId!];
        if (draggingPage != null) {
          final fp = drop.freePosition!;
          final freeScreen = Rect.fromLTWH(
            fp.dx * _scale + _pan.dx,
            fp.dy * _scale + _pan.dy,
            draggingPage.width * _scale,
            draggingPage.height * _scale,
          );
          widgets.add(
            Positioned(
              left: freeScreen.left,
              top: freeScreen.top,
              width: freeScreen.width,
              height: freeScreen.height,
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _DashedBoxPainter(
                    color: c.accent.withValues(alpha: 0.7),
                    fillColor: c.accent.withValues(alpha: 0.06),
                    radius: 6,
                  ),
                ),
              ),
            ),
          );
        }
      }
    }

    // 4. 正在被长按拖动的分页卡片（悬浮最顶层：1.03x 放大 + 品牌蓝光圈 + 加深阴影）
    if (_isOverview &&
        _overviewLongPressTriggered &&
        _draggingOverviewPageId != null &&
        _draggingOverviewWorldTopLeft != null) {
      final draggingPage = pageMap[_draggingOverviewPageId!];
      final slot = layout.slotForPage(_draggingOverviewPageId!);
      if (draggingPage != null && slot != null) {
        final tl = _draggingOverviewWorldTopLeft!;
        final screenRect = Rect.fromLTWH(
          tl.dx * _scale + _pan.dx,
          tl.dy * _scale + _pan.dy,
          slot.rect.width * _scale,
          slot.rect.height * _scale,
        );
        widgets.add(
          _buildOverviewPageCard(
            c: c,
            page: draggingPage,
            slot: slot,
            screenRect: screenRect,
            isActive: true,
            isHover: false,
            opacity: 1.0,
            isDraggingLift: true,
          ),
        );
      }
    }

    return widgets;
  }

  Widget _buildOverviewPageCard({
    required UiColors c,
    required ComicPage page,
    required ComicOverviewPageSlot slot,
    required Rect screenRect,
    required bool isActive,
    required bool isHover,
    required double opacity,
    bool isDraggingLift = false,
  }) {
    final pageNo = 'P${(slot.pageIndex + 1).toString().padLeft(2, '0')}';
    final pageTitle = page.title.trim().isNotEmpty
        ? page.title.trim()
        : '第 ${slot.pageIndex + 1} 页';
    const labelBarH = 26.0;
    final showHeader = screenRect.width >= 64.0;

    final cardContent = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showHeader)
          SizedBox(
            height: labelBarH,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                spacing: 5,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: isActive || isDraggingLift
                          ? c.brand
                          : c.raised.withValues(alpha: 0.88),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: isActive || isDraggingLift
                            ? c.brand
                            : c.line,
                      ),
                    ),
                    child: Text(
                      pageNo,
                      style: UiText.mono(
                        10.5,
                        weight: FontWeight.w700,
                        color: isActive || isDraggingLift
                            ? c.onBrand
                            : c.ink,
                        height: 1.0,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      pageTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(
                        11.5,
                        weight: isActive ? FontWeight.w600 : FontWeight.w500,
                        color: c.ink,
                        height: 1.0,
                      ),
                    ),
                  ),
                  if (slot.isCustomPositioned)
                    UiGlyph(UiGlyphs.pin, size: 11, color: c.amber),
                  if (screenRect.width >= 120.0)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: c.control.withValues(alpha: 0.88),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        '${page.panels.length}格',
                        style: UiText.mono(
                          10,
                          color: c.muted,
                          height: 1.0,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        Expanded(
          child: DecoratedBox(
            decoration: BoxDecoration(
              boxShadow: isDraggingLift
                  ? [
                      BoxShadow(
                        color: c.brand.withValues(alpha: 0.35),
                        blurRadius: 24,
                        spreadRadius: 2,
                      ),
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: c.dark ? 0.55 : 0.25,
                        ),
                        blurRadius: 28,
                        offset: const Offset(0, 14),
                      ),
                    ]
                  : null,
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(
                  child: CustomPaint(
                    painter: ComicPagePainter(
                      page: page,
                      decodedImages: widget.state.decodedImages,
                      decodedImagesRevision: widget.state.decodedImagesRevision,
                      textCacheVersion:
                          ComicPageRenderEngine.textRenderCacheVersion,
                      drawPaperShadow: !isDraggingLift,
                      isDarkTheme: c.dark,
                      imageFilterQuality:
                          (_isCameraInteracting ||
                              isDraggingLift ||
                              screenRect.width < 280.0)
                          ? FilterQuality.low
                          : FilterQuality.medium,
                    ),
                  ),
                ),
                if (isDraggingLift || isActive || isHover)
                  IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: isDraggingLift || isActive
                              ? c.brand
                              : c.accent.withValues(alpha: 0.65),
                          width: isDraggingLift ? 2.5 : (isActive ? 2.0 : 1.5),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );

    final totalTop = showHeader ? screenRect.top - labelBarH : screenRect.top;
    final totalHeight = showHeader
        ? screenRect.height + labelBarH
        : screenRect.height;

    return Positioned(
      left: screenRect.left,
      top: totalTop,
      width: screenRect.width,
      height: totalHeight,
      child: IgnorePointer(
        child: Opacity(
          opacity: opacity,
          child: isDraggingLift
              ? Transform.scale(scale: 1.03, child: cardContent)
              : cardContent,
        ),
      ),
    );
  }

  List<Widget> _buildActivePageEditLayers(
    BuildContext context, {
    required UiColors c,
    required ComicOverviewLayout layout,
    required ComicPage page,
    required Widget staticPageChild,
    required bool isolateDraft,
  }) {
    final origin = _activePageOrigin(layout);
    final tx = origin.dx * _scale + _pan.dx;
    final ty = origin.dy * _scale + _pan.dy;
    final pageW = page.width.toDouble();
    final pageH = page.height.toDouble();
    final screenW = pageW * _scale;
    final screenH = pageH * _scale;

    final hasActiveDraft =
        isolateDraft && (_draftPanel != null || _draftElement != null);
    double draftLayerOpacity = 1.0;
    if (hasActiveDraft) {
      final draftLayerId = _draftPanel?.layerId ?? _draftElement?.layerId;
      if (draftLayerId != null) {
        final match = page.ensureLayers().layers
            .where((l) => l.id == draftLayerId)
            .firstOrNull;
        if (match != null) {
          draftLayerOpacity = match.opacity;
        }
      }
    }

    return [
      // Layer 0：静态漫画页（独立 RepaintBoundary + GPU 矩阵变换，平移/缩放/悬停/拖拽期间 0 重绘）
      Positioned(
        left: 0,
        top: 0,
        width: pageW,
        height: pageH,
        child: IgnorePointer(
          child: Transform(
            alignment: Alignment.topLeft,
            transform: Matrix4(
              _scale, 0.0, 0.0, 0.0,
              0.0, _scale, 0.0, 0.0,
              0.0, 0.0, 1.0, 0.0,
              tx, ty, 0.0, 1.0,
            ),
            child: staticPageChild,
          ),
        ),
      ),

      // Layer 0.5：单对象拖拽草稿层（仅在拖动/缩放/旋转/调构图时挂载，低采样高速重绘）
      if (hasActiveDraft)
        Positioned(
          left: tx,
          top: ty,
          width: screenW,
          height: screenH,
          child: IgnorePointer(
            child: RepaintBoundary(
              key: const Key('comic-active-draft-boundary'),
              child: CustomPaint(
                painter: ComicSingleDraftPainter(
                  pageSize: Size(pageW, pageH),
                  paperColor: Color(page.backgroundColorValue),
                  decodedImages: widget.state.decodedImages,
                  decodedImagesRevision: widget.state.decodedImagesRevision,
                  draftPanel: _draftPanel,
                  draftElement: _draftElement,
                  layerOpacity: draftLayerOpacity,
                  imageFilterQuality: FilterQuality.low,
                  onPaintCallback: widget.onDraftLayerPaint,
                ),
              ),
            ),
          ),
        ),

      // Layer 1：交互覆盖层（独立 RepaintBoundary，选框/句柄/切割线/吸附线/手绘/Tab 序号保持矢量锐利）
      Positioned(
        left: tx,
        top: ty,
        width: screenW,
        height: screenH,
        child: IgnorePointer(
          child: RepaintBoundary(
            key: const Key('comic-overlay-boundary'),
            child: Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(
                  painter: ComicOverlayPainter(
                    page: page,
                    colors: c,
                    viewportScale: _scale,
                    activePanelId: widget.state.activePanelId,
                    activeElementId: widget.state.activeElementId,
                    generatingPanelId: widget.state.generatingPanelId,
                    activeSection: widget.state.activeSection,
                    showGrid: widget.state.showGrid,
                    showPanelBadges: widget.state.showPanelBadges,
                    isAdjustingImage: widget.state.isAdjustingImage,
                    snapGuides: _snapGuides,
                    cutStart: _cutStart,
                    cutEnd: _cutEnd,
                    cutGutter: widget.state.gutter,
                    cutHoverHit: _cutHoverHit,
                    draftPanelRect: _draftPanelRect,
                    draftPanelType: widget.state.activeTool == ComicTool.overlay
                        ? ComicPanelType.overlay
                        : ComicPanelType.normal,
                    liveStroke: _liveStroke,
                    characterMarkers: widget.state.characterMarkers,
                    showCharacterMarkers: widget.state.showCharacterMarkers,
                    draggingCharacterId: _draggingCharId,
                    onPaintCallback: widget.onOverlayPaint,
                  ),
                ),
                if (_tabOverlayActive)
                  CustomPaint(
                    painter: ComicTabPanelOverlayPainter(
                      page: page,
                      colors: c,
                      viewportScale: _scale,
                      activePanelId: widget.state.activePanelId,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ];
  }

  // ───────────────────────── 总览模式顶部 / 底部 `GenFloat` ─────────────────────────

  Widget _buildOverviewTopToolbar(
    BuildContext context,
    ComicOverviewLayout layout,
    List<ComicPage> pages,
  ) {
    final c = context.ui;
    final cb = widget.callbacks;
    final hasCustomPositions = layout.customSlots.isNotEmpty;

    return ComicHorizontalScroller.child(
      fadeColor: Colors.transparent,
      child: GenFloat(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                UiGlyph(ComicGlyphs.overviewGrid, size: 14, color: c.accent),
                Text(
                  '多页总览',
                  style: UiText.sans(12, weight: FontWeight.w600, color: c.ink),
                ),
                GenCount('${pages.length} 页'),
              ],
            ),
          ),
          const GenFloatDivider(),

          // 每排页数快速切换（5 / 8 / 10 列，默认 10）
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                Text('每排', style: UiText.sans(11.5, color: c.muted)),
                for (final col in const [5, 8, 10])
                  GenFloatButton(
                    width: null,
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                    tooltip: '每排横向排列 $col 页',
                    selected: widget.state.overviewColumns == col,
                    onTap: () => cb.onOverviewColumnsChanged?.call(col),
                    child: Text(
                      '$col页',
                      style: UiText.mono(
                        11.5,
                        weight: widget.state.overviewColumns == col
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: widget.state.overviewColumns == col
                            ? c.accent
                            : c.ink,
                        height: 1.0,
                      ),
                    ),
                  ),
              ],
            ),
          ),

          if (hasCustomPositions) ...[
            const GenFloatDivider(),
            GenFloatButton(
              width: null,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              selected: true,
              tooltip: '清除所有页面的自由画布坐标，一键整齐归回横向逐排',
              onTap: cb.onResetAllPageOverviewPositions,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 5,
                children: [
                  UiGlyph(ComicGlyphs.resetGrid, size: 13, color: c.accent),
                  Text(
                    '逐排整齐归位',
                    style: UiText.sans(
                      11.5,
                      weight: FontWeight.w600,
                      color: c.accent,
                    ),
                  ),
                ],
              ),
            ),
          ],

          const GenFloatDivider(),

          GenFloatButton(
            width: null,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            tooltip: '在末尾新增一页漫画',
            onTap: cb.onAddPageFromOverview,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                UiGlyph(UiGlyphs.plus, size: 13, color: c.ink),
                Text('新建一页', style: UiText.sans(12, color: c.ink)),
              ],
            ),
          ),

          const GenFloatDivider(),

          _buildExportPopupButton(context),
        ],
      ),
    );
  }

  Widget _buildOverviewBottomBar(BuildContext context) {
    final c = context.ui;
    final cb = widget.callbacks;
    return GenFloat(
      children: [
        GenFloatButton(
          width: null,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          tooltip: '单击适配显示全部页面 (Ctrl+0)',
          onTap: () => _fitCurrentMode(fitAll: true),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 5,
            children: [
              ValueListenableBuilder<int>(
                valueListenable: _cameraTick,
                builder: (_, _, _) => Text(
                  '${(_scale * 100).round()}%',
                  style: UiText.mono(
                    11.5,
                    weight: FontWeight.w600,
                    color: c.ink,
                    height: 1.0,
                  ),
                ),
              ),
              Text('自适应全部', style: UiText.sans(11.5, color: c.muted)),
            ],
          ),
        ),
        const GenFloatDivider(),
        GenFloatButton(
          tooltip: '撤销 (Ctrl+Z)',
          onTap: widget.state.canUndo ? cb.onUndo : null,
          child: UiGlyph(UiGlyphs.undo, size: 14, color: c.ink),
        ),
        GenFloatButton(
          tooltip: '重做 (Ctrl+Y)',
          onTap: widget.state.canRedo ? cb.onRedo : null,
          child: UiGlyph(ComicGlyphs.redo, size: 14, color: c.ink),
        ),
        const GenFloatDivider(),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            '单击页面放大编辑 · 长按拖拽排序/自由摆放',
            style: UiText.sans(11, color: c.muted),
          ),
        ),
        if (cb.onOpenChannelSettings != null) ...[
          const GenFloatDivider(),
          _buildChannelQuickButton(context),
        ],
      ],
    );
  }

  Widget _buildChannelQuickButton(BuildContext context) {
    final c = context.ui;
    final active =
        widget.state.channelBackdropActive ||
        ChannelHostBackdropScope.activeOf(context);
    final label = widget.state.activeChannelLabel;
    return Builder(
      builder: (btnCtx) => GenFloatButton(
        key: const Key('comic-channel-settings-btn'),
        width: null,
        padding: const EdgeInsets.symmetric(horizontal: 7),
        selected: active,
        tooltip: label != null && label.isNotEmpty
            ? '视觉通道：$label（点击切换）'
            : (active ? '视觉通道：已开启（点击设置）' : '视觉通道：已关闭（点击开启）'),
        onTap: () => widget.callbacks.onOpenChannelSettings?.call(btnCtx),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            UiGlyph(
              GenGlyphs.sparkle,
              size: 14,
              color: active ? c.accent : c.muted,
            ),
            Text(
              '视觉通道',
              style: UiText.sans(
                11.5,
                color: active ? c.accent : c.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildExportPopupButton(BuildContext context) {
    final c = context.ui;
    final cb = widget.callbacks;
    return PopupMenuButton<String>(
      tooltip: '导出漫画或工程包',
      onSelected: (value) {
        switch (value) {
          case 'png':
            cb.onExport?.call(ComicExportFormat.singlePagePng);
          case 'zip':
            cb.onExport?.call(ComicExportFormat.allPagesZip);
          case 'pkg':
            cb.onExport?.call(ComicExportFormat.projectPackage);
          case 'import':
            cb.onImportProjectPackage?.call();
        }
      },
      itemBuilder: (_) => const [
        PopupMenuItem(value: 'png', child: Text('导出当前页 PNG')),
        PopupMenuItem(value: 'zip', child: Text('导出整本 ZIP')),
        PopupMenuDivider(),
        PopupMenuItem(value: 'pkg', child: Text('导出完整工程包 (.zip)')),
        PopupMenuItem(value: 'import', child: Text('导入工程包 (.zip)')),
      ],
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        alignment: Alignment.center,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 5,
          children: [
            UiGlyph(ComicGlyphs.exportIcon, size: 14, color: c.ink),
            Text('导出', style: UiText.sans(12, color: c.ink)),
          ],
        ),
      ),
    );
  }

  // ───────────────────────── 分页精编顶部 / 左侧 / 底部 `GenFloat`（完整保留） ─────────────────────────

  Widget _buildTopToolbar(
    BuildContext context,
    ComicPage page,
    ComicPanel? activePanel,
  ) {
    final c = context.ui;
    final cb = widget.callbacks;
    final tool = widget.state.activeTool;

    final layoutLabel = switch (page.layout) {
      ComicLayoutType.portrait => '竖版',
      ComicLayoutType.landscape => '横版',
      ComicLayoutType.spreadPortrait => '双列跨页',
      ComicLayoutType.spreadLandscape => '双行跨页',
    };

    return ComicHorizontalScroller.child(
      fadeColor: Colors.transparent,
      child: GenFloat(
        children: [
          // 返回全部页面（平滑缩回多页总览）
          if (cb.onExitToOverviewMode != null) ...[
            GenHoverTip(
              width: 176,
              gap: 10,
              tip: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                spacing: 8,
                children: [
                  Text('返回多页总览', style: UiTipStyle.strong(context)),
                  const UiKeycaps(['Esc', 'G'], style: UiKeycapStyle.tip),
                ],
              ),
              child: GenFloatButton(
                key: const Key('comic-exit-to-overview-btn'),
                width: null,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                onTap: _exitToOverviewSmoothly,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 4,
                  children: [
                    UiGlyph(UiGlyphs.arrowLeft, size: 13.5, color: c.accent),
                    Text(
                      '全部页面',
                      style: UiText.sans(
                        12,
                        weight: FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const GenFloatDivider(),
          ],

          // 版式菜单
          PopupMenuButton<ComicLayoutType>(
            tooltip: '切换页面版式',
            onSelected: (v) => cb.onLayoutChanged?.call(v),
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: ComicLayoutType.portrait,
                child: Text('单页竖版 (896×1280)'),
              ),
              PopupMenuItem(
                value: ComicLayoutType.landscape,
                child: Text('单页横版 (1280×896)'),
              ),
              PopupMenuItem(
                value: ComicLayoutType.spreadPortrait,
                child: Text('双列跨页 (2560×896)'),
              ),
              PopupMenuItem(
                value: ComicLayoutType.spreadLandscape,
                child: Text('双行跨页 (1280×1792)'),
              ),
            ],
            child: Container(
              height: 30,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              alignment: Alignment.center,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 4,
                children: [
                  UiGlyph(
                    page.layout == ComicLayoutType.portrait
                        ? UiGlyphs.portrait
                        : UiGlyphs.landscape,
                    size: 14,
                    color: c.ink,
                  ),
                  Text(layoutLabel, style: UiText.sans(12, color: c.ink)),
                  UiGlyph(UiGlyphs.chevronDown, size: 12, color: c.muted),
                ],
              ),
            ),
          ),

          // RTL / LTR 阅读方向切换
          GenFloatButton(
            width: null,
            padding: const EdgeInsets.symmetric(horizontal: 7),
            tooltip: page.readingDirection == ComicReadingDirection.rtl
                ? '当前：日漫从右向左 (RTL)，点击切换 LTR'
                : '当前：条漫/美漫从左向右 (LTR)，点击切换 RTL',
            selected: page.readingDirection == ComicReadingDirection.rtl,
            onTap: () => cb.onReadingDirectionChanged?.call(
              page.readingDirection == ComicReadingDirection.rtl
                  ? ComicReadingDirection.ltr
                  : ComicReadingDirection.rtl,
            ),
            child: Text(
              page.readingDirection == ComicReadingDirection.rtl ? 'RTL' : 'LTR',
              style: UiText.mono(
                11.5,
                weight: FontWeight.w600,
                color: page.readingDirection == ComicReadingDirection.rtl
                    ? c.accent
                    : c.ink,
                height: 1.0,
              ),
            ),
          ),

          // 画布像素尺寸
          GenFloatButton(
            width: null,
            padding: const EdgeInsets.symmetric(horizontal: 7),
            tooltip: '点击自定义画布像素尺寸',
            onTap: _openPageSizeDialog,
            child: Text(
              '${page.width}×${page.height}',
              style: UiText.mono(11.5, color: c.muted, height: 1.0),
            ),
          ),

          // 当前缩放百分比（点击自适应居中）
          GenFloatButton(
            width: null,
            padding: const EdgeInsets.symmetric(horizontal: 7),
            tooltip: '点击自适应居中 (Ctrl+0)',
            onTap: () => _fitCurrentMode(fitAll: true),
            child: ValueListenableBuilder<int>(
              valueListenable: _cameraTick,
              builder: (_, _, _) => Text(
                '${(_scale * 100).round()}%',
                style: UiText.mono(
                  11.5,
                  weight: FontWeight.w600,
                  color: c.ink,
                  height: 1.0,
                ),
              ),
            ),
          ),

          // 动态工具选项区
          if (tool == ComicTool.cut) ...[
            const GenFloatDivider(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  Text('沟槽', style: UiText.sans(11.5, color: c.muted)),
                  SizedBox(
                    width: 78,
                    child: UiSlider(
                      compact: true,
                      value: (widget.state.gutter / 40.0).clamp(0.0, 1.0),
                      onChanged: (t) =>
                          cb.onGutterChanged?.call((t * 40.0).roundToDouble()),
                    ),
                  ),
                  Text(
                    '${widget.state.gutter.round()}px',
                    style: UiText.mono(11, color: c.ink),
                  ),
                ],
              ),
            ),
          ] else if (tool == ComicTool.brush || tool == ComicTool.eraser) ...[
            const GenFloatDivider(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  Text(
                    tool == ComicTool.eraser ? '橡皮' : '笔宽',
                    style: UiText.sans(11.5, color: c.muted),
                  ),
                  SizedBox(
                    width: 72,
                    child: UiSlider(
                      compact: true,
                      value: ((widget.state.brushWidth - 1) / 47.0).clamp(
                        0.0,
                        1.0,
                      ),
                      onChanged: (t) => cb.onBrushChanged?.call(
                        width: (1.0 + t * 47.0).roundToDouble(),
                      ),
                    ),
                  ),
                  Text(
                    '${widget.state.brushWidth.round()}px',
                    style: UiText.mono(11, color: c.ink),
                  ),
                  if (tool == ComicTool.brush)
                    ComicColorSwatchRow(
                      title: '画笔颜色',
                      selectedColorValue: widget.state.brushColorValue,
                      presets: const [
                        0xFF111111,
                        0xFFFFFFFF,
                        0xFFE5484D,
                        0xFF005DFF,
                      ],
                      recentColors: widget.state.recentColors,
                      onColorCommitted: (col) =>
                          cb.onColorCommitted?.call(col.toARGB32()),
                      onPickFromCanvas: () => _startCanvasEyedropper(
                        (col) => cb.onBrushChanged?.call(
                          colorValue: col.toARGB32(),
                        ),
                      ),
                      onSelected: (hex) =>
                          cb.onBrushChanged?.call(colorValue: hex),
                    ),
                ],
              ),
            ),
          ] else if (tool == ComicTool.bubble || tool == ComicTool.text) ...[
            const GenFloatDivider(),
            GenFloatButton(
              width: null,
              padding: const EdgeInsets.symmetric(horizontal: 7),
              tooltip: '切换新建文字方向（日漫竖排 / 横排）',
              selected:
                  widget.state.activeWritingMode == ComicWritingMode.verticalRl,
              onTap: () => cb.onWritingModeChanged?.call(
                widget.state.activeWritingMode == ComicWritingMode.verticalRl
                    ? ComicWritingMode.horizontalTb
                    : ComicWritingMode.verticalRl,
              ),
              child: Text(
                widget.state.activeWritingMode == ComicWritingMode.verticalRl
                    ? '竖排'
                    : '横排',
                style: UiText.sans(11.5, color: c.ink),
              ),
            ),
            if (tool == ComicTool.bubble)
              PopupMenuButton<ComicSpeechBubblePreset>(
                tooltip: '选择默认气泡样式（21 种）',
                onSelected: (p) => cb.onBubblePresetChanged?.call(p),
                itemBuilder: (_) => [
                  for (final preset in ComicSpeechBubblePreset.values)
                    PopupMenuItem(value: preset, child: Text(preset.nameZh)),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 4,
                    children: [
                      Text(
                        widget.state.activeBubblePreset.nameZh,
                        style: UiText.sans(11.5, color: c.ink),
                      ),
                      UiGlyph(UiGlyphs.chevronDown, size: 12, color: c.muted),
                    ],
                  ),
                ),
              ),
          ] else if (activePanel != null) ...[
            const GenFloatDivider(),
            GenFloatButton(
              width: null,
              padding: const EdgeInsets.symmetric(horizontal: 7),
              tooltip: '切换普通分镜格 / 叠格画中画',
              selected: activePanel.type == ComicPanelType.overlay,
              onTap: () => cb.onPanelUpdated?.call(
                activePanel.copyWith(
                  type: activePanel.type == ComicPanelType.overlay
                      ? ComicPanelType.normal
                      : ComicPanelType.overlay,
                  section: activePanel.type == ComicPanelType.overlay
                      ? widget.state.activeSection
                      : -1,
                ),
                commit: true,
              ),
              child: Text(
                activePanel.type == ComicPanelType.overlay ? '叠格' : '普通框',
                style: UiText.sans(
                  11.5,
                  color: activePanel.type == ComicPanelType.overlay
                      ? c.amber
                      : c.ink,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 5,
                children: [
                  Text('边宽', style: UiText.sans(11.5, color: c.muted)),
                  SizedBox(
                    width: 60,
                    child: UiSlider(
                      compact: true,
                      value: (activePanel.borderWidth / 10.0).clamp(0.0, 1.0),
                      onChanged: (t) => cb.onPanelUpdated?.call(
                        activePanel.copyWith(
                          borderWidth: (t * 10.0).roundToDouble(),
                        ),
                        commit: true,
                      ),
                    ),
                  ),
                  Text(
                    '${activePanel.borderWidth.round()}',
                    style: UiText.mono(11, color: c.ink),
                  ),
                  ComicColorSwatchRow(
                    title: '分镜边框颜色',
                    selectedColorValue: activePanel.borderColorValue,
                    presets: const [0xFF111111, 0xFFFFFFFF],
                    allowAlpha: false,
                    recentColors: widget.state.recentColors,
                    onColorCommitted: (col) =>
                        cb.onColorCommitted?.call(col.toARGB32()),
                    onPickFromCanvas: () => _startCanvasEyedropper(
                      (col) => cb.onPanelUpdated?.call(
                        activePanel.copyWith(borderColorValue: col.toARGB32()),
                        commit: true,
                      ),
                    ),
                    onSelected: (hex) => cb.onPanelUpdated?.call(
                      activePanel.copyWith(borderColorValue: hex),
                      commit: true,
                    ),
                  ),
                ],
              ),
            ),
          ],

          const GenFloatDivider(),
          _buildExportPopupButton(context),
        ],
      ),
    );
  }

  Widget _buildLeftToolRail(BuildContext context) {
    final c = context.ui;
    final cb = widget.callbacks;
    final active = widget.state.activeTool;

    Widget toolBtn({
      required String glyph,
      required String label,
      List<String> keys = const [],
      bool selected = false,
      bool dim = false,
      VoidCallback? onTap,
    }) {
      return GenHoverTip(
        width: 152,
        gap: 8,
        tip: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          spacing: 8,
          children: [
            Text(label, style: UiTipStyle.strong(context)),
            if (keys.isNotEmpty) UiKeycaps(keys, style: UiKeycapStyle.tip),
          ],
        ),
        child: GenIb(
          glyph: glyph,
          size: 28,
          glyphSize: 15,
          active: selected,
          dim: dim,
          color: selected ? c.accent : null,
          onTap: onTap,
        ),
      );
    }

    Widget hDiv() => Container(
      width: 20,
      height: 1,
      margin: const EdgeInsets.symmetric(vertical: 3),
      color: c.line,
    );

    const radius = BorderRadius.all(Radius.circular(11));
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: GenFormat.shadow(c),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: StudioGlassSurface(
        borderRadius: radius,
        backdropBlur: true,
        useGradient: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 2,
            children: [
              toolBtn(
                glyph: ComicGlyphs.pointer,
                label: '选择与调整',
                keys: const ['V'],
                selected: active == ComicTool.select,
                onTap: () => cb.onToolChanged?.call(ComicTool.select),
              ),
              toolBtn(
                glyph: UiGlyphs.scissors,
                label: '自由切割画框',
                keys: const ['C'],
                selected: active == ComicTool.cut,
                onTap: () => cb.onToolChanged?.call(ComicTool.cut),
              ),
              toolBtn(
                glyph: ComicGlyphs.frame,
                label: '拉新普通画框',
                keys: const ['U'],
                selected: active == ComicTool.rectangle,
                onTap: () => cb.onToolChanged?.call(ComicTool.rectangle),
              ),
              toolBtn(
                glyph: ComicGlyphs.overlayFrame,
                label: '拉新叠加画框',
                keys: const ['Shift', 'U'],
                selected: active == ComicTool.overlay,
                onTap: () => cb.onToolChanged?.call(ComicTool.overlay),
              ),
              hDiv(),
              toolBtn(
                glyph: UiGlyphs.chat,
                label: '放置对话框气泡',
                selected: active == ComicTool.bubble,
                onTap: () => cb.onToolChanged?.call(ComicTool.bubble),
              ),
              toolBtn(
                glyph: ComicGlyphs.textT,
                label: '放置漫画文字',
                keys: const ['T'],
                selected: active == ComicTool.text,
                onTap: () => cb.onToolChanged?.call(ComicTool.text),
              ),
              toolBtn(
                glyph: ComicGlyphs.sticker,
                label: '贴纸印章',
                selected: active == ComicTool.sticker,
                onTap: () {
                  cb.onToolChanged?.call(ComicTool.sticker);
                  if (widget.state.activeSticker == null) {
                    cb.onOpenStickersTab?.call();
                  }
                },
              ),
              hDiv(),
              toolBtn(
                glyph: GenGlyphs.brush,
                label: '手绘画笔',
                keys: const ['B'],
                selected: active == ComicTool.brush,
                onTap: () => cb.onToolChanged?.call(ComicTool.brush),
              ),
              toolBtn(
                glyph: ComicGlyphs.eraser,
                label: '白色涂抹橡皮',
                keys: const ['E'],
                selected: active == ComicTool.eraser,
                onTap: () => cb.onToolChanged?.call(ComicTool.eraser),
              ),
              hDiv(),
              toolBtn(
                glyph: ComicGlyphs.hand,
                label: '抓手平移画布',
                keys: const ['H'],
                selected: active == ComicTool.hand,
                onTap: () => cb.onToolChanged?.call(ComicTool.hand),
              ),
              toolBtn(
                glyph: UiGlyphs.search,
                label: '缩放视口',
                keys: const ['Z'],
                selected: active == ComicTool.zoom,
                onTap: () => cb.onToolChanged?.call(ComicTool.zoom),
              ),
              toolBtn(
                glyph: UiGlyphs.undo,
                label: '撤销',
                keys: const ['Ctrl', 'Z'],
                dim: !widget.state.canUndo,
                onTap: widget.state.canUndo ? cb.onUndo : null,
              ),
              toolBtn(
                glyph: ComicGlyphs.redo,
                label: '重做',
                keys: const ['Ctrl', 'Y'],
                dim: !widget.state.canRedo,
                onTap: widget.state.canRedo ? cb.onRedo : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomNavBar(BuildContext context) {
    final c = context.ui;
    final cb = widget.callbacks;
    final idx = widget.state.pageIndex;
    final count = math.max(1, widget.state.pageCount);
    final pLabel =
        'P${(idx + 1).toString().padLeft(2, '0')} · ${count.toString().padLeft(2, '0')}';

    final saveWidget = switch (widget.state.saveStatus) {
      ComicSaveStatus.saved => Tooltip(
        message: '工程已保存',
        child: Container(
          width: 7,
          height: 7,
          margin: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(color: c.ok, shape: BoxShape.circle),
        ),
      ),
      ComicSaveStatus.dirty => Tooltip(
        message: '有未保存更改',
        child: Container(
          width: 7,
          height: 7,
          margin: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(color: c.amber, shape: BoxShape.circle),
        ),
      ),
      ComicSaveStatus.saving => const Padding(
        padding: EdgeInsets.symmetric(horizontal: 4),
        child: UiSpinner(size: 12),
      ),
      ComicSaveStatus.error => Tooltip(
        message: '保存失败',
        child: Container(
          width: 7,
          height: 7,
          margin: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(color: c.error, shape: BoxShape.circle),
        ),
      ),
    };

    return GenFloat(
      children: [
        GenFloatButton(
          tooltip: '上一页',
          onTap: idx > 0 ? cb.onPrevPage : null,
          child: UiGlyph(UiGlyphs.chevronLeft, size: 15, color: c.ink),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            pLabel,
            style: UiText.mono(
              12,
              weight: FontWeight.w600,
              color: c.ink,
              height: 1.0,
            ),
          ),
        ),
        GenFloatButton(
          tooltip: '下一页',
          onTap: idx + 1 < count ? cb.onNextPage : null,
          child: UiGlyph(UiGlyphs.chevronRight, size: 15, color: c.ink),
        ),
        const GenFloatDivider(),
        saveWidget,
        GenFloatButton(
          width: null,
          padding: const EdgeInsets.symmetric(horizontal: 7),
          tooltip: '打开 96 套分镜模板库',
          onTap: cb.onOpenTemplatesTab,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              UiGlyph(ComicGlyphs.templateGrid, size: 14, color: c.ink),
              Text('模板库', style: UiText.sans(12, color: c.ink)),
            ],
          ),
        ),
        const GenFloatDivider(),
        GenFloatButton(
          tooltip: widget.state.snapEnabled ? '对齐吸附：开启' : '对齐吸附：关闭',
          selected: widget.state.snapEnabled,
          onTap: () => cb.onToggleSnap?.call(!widget.state.snapEnabled),
          child: UiGlyph(
            ComicGlyphs.magnet,
            size: 14,
            color: widget.state.snapEnabled ? c.accent : c.muted,
          ),
        ),
        GenFloatButton(
          tooltip: widget.state.showGrid ? '隐藏辅助网格' : '显示辅助网格',
          selected: widget.state.showGrid,
          onTap: () => cb.onToggleGrid?.call(!widget.state.showGrid),
          child: UiGlyph(
            UiGlyphs.grid,
            size: 14,
            color: widget.state.showGrid ? c.accent : c.muted,
          ),
        ),
        GenFloatButton(
          tooltip: widget.state.showPanelBadges ? '隐藏分镜编号徽章' : '显示分镜编号徽章',
          selected: widget.state.showPanelBadges,
          onTap: () =>
              cb.onTogglePanelBadges?.call(!widget.state.showPanelBadges),
          child: Text(
            '#',
            style: UiText.mono(
              12.5,
              weight: FontWeight.w700,
              color: widget.state.showPanelBadges ? c.accent : c.muted,
              height: 1.0,
            ),
          ),
        ),
        if (cb.onOpenChannelSettings != null) ...[
          const GenFloatDivider(),
          _buildChannelQuickButton(context),
        ],
      ],
    );
  }

  Widget _buildPanelFloatingBar(
    BuildContext context,
    ComicPanel panel,
    Size viewport,
  ) {
    final c = context.ui;
    final cb = widget.callbacks;
    final box = panelBounds(panel.points);
    final anchorVp = _pageToViewport(Offset(box.center.dx, box.top));
    final barW = widget.state.isAdjustingImage ? 236.0 : 152.0;
    final left = (anchorVp.dx - barW / 2.0)
        .clamp(58.0, math.max(58.0, viewport.width - barW - 14.0))
        .toDouble();
    final top = (anchorVp.dy - 46.0)
        .clamp(56.0, math.max(56.0, viewport.height - 96.0))
        .toDouble();

    return Positioned(
      left: left,
      top: top,
      child: GenFloat(
        children: [
          GenFloatButton(
            tooltip: '上传本地图片到该分镜',
            onTap: () => cb.onUploadPanelImage?.call(panel.id),
            child: UiGlyph(UiGlyphs.upload, size: 14, color: c.ink),
          ),
          GenFloatButton(
            tooltip: '从 WOF 画廊选图填入',
            onTap: () => cb.onPickPanelImageFromGallery?.call(panel.id),
            child: UiGlyph(UiGlyphs.image, size: 14, color: c.ink),
          ),
          GenFloatButton(
            tooltip: widget.state.isAdjustingImage
                ? '退出构图调整 (Shift+C)'
                : '调整画框内图片构图平移/缩放 (Shift+C)',
            selected: widget.state.isAdjustingImage,
            onTap: panel.hasImage
                ? () => cb.onToggleAdjustImage?.call(
                    !widget.state.isAdjustingImage,
                  )
                : null,
            child: UiGlyph(
              ComicGlyphs.crop,
              size: 14,
              color: widget.state.isAdjustingImage ? c.accent : c.ink,
            ),
          ),
          if (widget.state.isAdjustingImage && panel.hasImage) ...[
            const GenFloatDivider(),
            GenFloatButton(
              width: null,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              tooltip: '铺满画框 (Cover)',
              onTap: () =>
                  cb.onFitPanelImage?.call(panel.id, ComicImageFit.cover),
              child: Text('铺满', style: UiText.sans(11.5, color: c.ink)),
            ),
            GenFloatButton(
              width: null,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              tooltip: '完整放入 (Contain)',
              onTap: () =>
                  cb.onFitPanelImage?.call(panel.id, ComicImageFit.contain),
              child: Text('完整', style: UiText.sans(11.5, color: c.ink)),
            ),
          ],
          GenFloatButton(
            tooltip: '清除分镜内图片',
            onTap: panel.hasImage
                ? () => cb.onClearPanelImage?.call(panel.id)
                : null,
            child: UiGlyph(UiGlyphs.trash, size: 14, color: c.error),
          ),
        ],
      ),
    );
  }
}

/// 虚线圆角框绘制器（用于总览「+ 新建一页」尾卡、拖拽幽灵原位与自由落点预览）。
class _DashedBoxPainter extends CustomPainter {
  const _DashedBoxPainter({
    required this.color,
    this.fillColor,
    this.radius = 8.0,
  });

  final Color color;
  final Color? fillColor;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    if (fillColor != null) {
      canvas.drawRRect(rrect, Paint()..color = fillColor!);
    }
    ComicPagePainter.drawDashedPath(
      canvas,
      Path()..addRRect(rrect),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
      dashLength: 7.0,
      gapLength: 5.0,
    );
  }

  @override
  bool shouldRepaint(_DashedBoxPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.fillColor != fillColor ||
      oldDelegate.radius != radius;
}

/// 选中气泡/文字/贴纸时的紧凑属性微调玻璃卡片（2.0 全量漫画排版 + 大色轮 + 吸管）。
class _ElementPropertyCard extends StatelessWidget {
  const _ElementPropertyCard({
    required this.element,
    required this.onChanged,
    required this.onDelete,
    required this.onEditText,
    this.fonts = const [],
    this.textPresets = const [],
    this.recentColors = const [],
    this.onColorCommitted,
    this.onPickFromCanvas,
    this.onImportCustomFont,
    this.onOpenCustomFontsFolder,
    this.onRefreshFonts,
    this.onDeleteCustomFont,
    this.onSaveCustomTextPreset,
    this.onDeleteCustomTextPreset,
  });

  final ComicElement element;
  final ValueChanged<ComicElement> onChanged;
  final VoidCallback onDelete;
  final VoidCallback onEditText;
  final List<ComicFontOption> fonts;
  final List<ComicTextStylePreset> textPresets;
  final List<int> recentColors;
  final ValueChanged<int>? onColorCommitted;
  final void Function(ValueChanged<Color> onPicked)? onPickFromCanvas;
  final VoidCallback? onImportCustomFont;
  final VoidCallback? onOpenCustomFontsFolder;
  final VoidCallback? onRefreshFonts;
  final ValueChanged<ComicFontOption>? onDeleteCustomFont;
  final ValueChanged<ComicTextStylePreset>? onSaveCustomTextPreset;
  final ValueChanged<String>? onDeleteCustomTextPreset;

  void _applyTextPreset(ComicTextStylePreset preset) {
    onChanged(
      element.copyWith(
        fontFamily: preset.fontFamily,
        fontSize: preset.fontSize,
        fontWeightValue: preset.fontWeightValue,
        bold: preset.bold,
        italic: preset.italic,
        slantDeg: preset.slantDeg,
        writingMode: preset.writingMode,
        letterSpacing: preset.letterSpacing,
        lineHeight: preset.lineHeight,
        scaleX: preset.scaleX,
        textColorValue: preset.textColorValue,
        textStrokeColorValue: preset.strokeColorValue,
        textStrokeWidth: preset.strokeWidth,
        glowEnabled: preset.glowEnabled,
        glowColorValue: preset.glowColorValue,
        glowBlurRadius: preset.glowBlurRadius,
        glowOffsetX: preset.glowOffsetX,
        glowOffsetY: preset.glowOffsetY,
        textBgColorValue: preset.textBgColorValue,
        clearTextBgColor: preset.textBgColorValue == null,
        jitterAmount: preset.jitterAmount,
        tateChuYoko: preset.tateChuYoko,
      ),
    );
  }

  Future<void> _promptSaveTextPreset(BuildContext context) async {
    if (onSaveCustomTextPreset == null) return;
    final ctrl = TextEditingController(text: '我的文字样式');
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final c = ctx.ui;
        return Dialog(
          backgroundColor: c.raised,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: c.line),
          ),
          child: SizedBox(
            width: 300,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  Text(
                    '保存为自定义字体模板',
                    style: UiText.sans(
                      14,
                      weight: FontWeight.w700,
                      color: c.ink,
                    ),
                  ),
                  Container(
                    height: 32,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    alignment: Alignment.centerLeft,
                    decoration: BoxDecoration(
                      color: GenFormat.promptBg(c),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: c.line),
                    ),
                    child: TextField(
                      controller: ctrl,
                      autofocus: true,
                      style: UiText.sans(13, color: c.ink),
                      decoration: uiBareDecoration(),
                      onSubmitted: (v) => Navigator.of(ctx).pop(v),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    spacing: 8,
                    children: [
                      UiBtn(
                        onTap: () => Navigator.of(ctx).pop(),
                        children: const [Text('取消')],
                      ),
                      UiBtn(
                        tone: UiBtnTone.primary,
                        onTap: () => Navigator.of(ctx).pop(ctrl.text),
                        children: const [Text('保存')],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    ctrl.dispose();
    if (name == null || name.trim().isEmpty) return;

    onSaveCustomTextPreset!(
      ComicTextStylePreset(
        id: 'custom_${_uuid.v4()}',
        name: name.trim(),
        category: 'custom',
        sampleText: element.text.trim().isNotEmpty
            ? element.text.trim().substring(
                0,
                math.min(4, element.text.trim().length),
              )
            : '示例',
        isBuiltin: false,
        fontFamily: element.fontFamily,
        fontSize: element.fontSize,
        fontWeightValue: element.fontWeightValue,
        italic: element.italic,
        slantDeg: element.slantDeg,
        writingMode: element.writingMode,
        letterSpacing: element.letterSpacing,
        lineHeight: element.lineHeight,
        scaleX: element.scaleX,
        textColorValue: element.textColorValue,
        strokeColorValue: element.textStrokeColorValue,
        strokeWidth: element.textStrokeWidth,
        glowEnabled: element.glowEnabled,
        glowColorValue: element.glowColorValue,
        glowBlurRadius: element.glowBlurRadius,
        glowOffsetX: element.glowOffsetX,
        glowOffsetY: element.glowOffsetY,
        textBgColorValue: element.textBgColorValue,
        jitterAmount: element.jitterAmount,
        tateChuYoko: element.tateChuYoko,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    const radius = BorderRadius.all(Radius.circular(10));
    final title = switch (element.kind) {
      ComicElementKind.bubble => '气泡与文字属性',
      ComicElementKind.text => '漫画文字属性',
      ComicElementKind.sticker => '贴纸属性',
    };
    final cardWidth = element.kind == ComicElementKind.sticker ? 244.0 : 272.0;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: GenFormat.shadow(c),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: StudioGlassSurface(
        borderRadius: radius,
        backdropBlur: true,
        useGradient: false,
        child: SizedBox(
          width: cardWidth,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: UiText.sans(
                          12.5,
                          weight: FontWeight.w700,
                          color: c.ink,
                        ),
                      ),
                    ),
                    GenIb(
                      glyph: ComicGlyphs.flipH,
                      size: 24,
                      glyphSize: 13,
                      active: element.flipX,
                      tooltip: '水平翻转',
                      onTap: () =>
                          onChanged(element.copyWith(flipX: !element.flipX)),
                    ),
                    GenIb(
                      glyph: ComicGlyphs.flipV,
                      size: 24,
                      glyphSize: 13,
                      active: element.flipY,
                      tooltip: '垂直翻转',
                      onTap: () =>
                          onChanged(element.copyWith(flipY: !element.flipY)),
                    ),
                    GenIb(
                      glyph: UiGlyphs.trash,
                      size: 24,
                      glyphSize: 13,
                      color: c.error,
                      tooltip: '删除元素 (Delete)',
                      onTap: onDelete,
                    ),
                  ],
                ),
                Container(height: 1, color: c.line),
                if (element.kind == ComicElementKind.bubble) ...[
                  ..._bubbleShapeControls(context),
                  Container(height: 1, color: c.line),
                  ..._typographyControls(context),
                ],
                if (element.kind == ComicElementKind.text)
                  ..._typographyControls(context),
                if (element.kind == ComicElementKind.sticker)
                  ..._stickerControls(context),
                Container(height: 1, color: c.line),
                _MiniSlider(
                  label: '透明',
                  valueText: '${(element.opacity * 100).round()}%',
                  value: element.opacity,
                  onChanged: (t) => onChanged(element.copyWith(opacity: t)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _bubbleShapeControls(BuildContext context) {
    final c = context.ui;
    final spec = element.bubble ?? const SpeechBubbleSpec();
    return [
      Row(
        spacing: 6,
        children: [
          Expanded(
            child: PopupMenuButton<ComicSpeechBubblePreset>(
              tooltip: '切换气泡预设（21 种）',
              onSelected: (p) => onChanged(
                element.copyWith(
                  bubble: spec.copyWith(
                    preset: p,
                    clearCustomContours: true,
                    clearTailTip: true,
                  ),
                ),
              ),
              itemBuilder: (_) => [
                for (final p in ComicSpeechBubblePreset.values)
                  PopupMenuItem(value: p, child: Text(p.nameZh)),
              ],
              child: Container(
                height: 26,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: c.control,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        spec.preset.nameZh,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(12, color: c.ink),
                      ),
                    ),
                    UiGlyph(UiGlyphs.chevronDown, size: 12, color: c.muted),
                  ],
                ),
              ),
            ),
          ),
          UiFilterChip(
            label: '集中线',
            selected: spec.effectiveSpeedLines,
            onTap: () => onChanged(
              element.copyWith(
                bubble: spec.copyWith(
                  showSpeedLines: !spec.effectiveSpeedLines,
                ),
              ),
            ),
          ),
        ],
      ),
      _MiniSlider(
        label: '框宽',
        valueText: spec.strokeWidth.toStringAsFixed(1),
        value: (spec.strokeWidth / 8.0).clamp(0.0, 1.0),
        onChanged: (t) => onChanged(
          element.copyWith(
            bubble: spec.copyWith(strokeWidth: (t * 8.0 * 2).round() / 2.0),
          ),
        ),
      ),
      Row(
        spacing: 6,
        children: [
          Text('底色', style: UiText.sans(11.5, color: c.muted)),
          const Spacer(),
          ComicColorSwatchRow(
            title: '气泡填充色',
            selectedColorValue: spec.hasFill ? spec.fillColorValue : null,
            presets: const [0xFFFFFFFF, 0xFF111111, 0xFFFFF0F5],
            allowClear: true,
            clearLabel: '透明',
            onClear: () => onChanged(
              element.copyWith(bubble: spec.copyWith(hasFill: false)),
            ),
            recentColors: recentColors,
            onColorCommitted: (col) => onColorCommitted?.call(col.toARGB32()),
            onPickFromCanvas: onPickFromCanvas == null
                ? null
                : () => onPickFromCanvas!(
                    (col) => onChanged(
                      element.copyWith(
                        bubble: spec.copyWith(
                          hasFill: true,
                          fillColorValue: col.toARGB32(),
                        ),
                      ),
                    ),
                  ),
            onSelected: (hex) => onChanged(
              element.copyWith(
                bubble: spec.copyWith(hasFill: true, fillColorValue: hex),
              ),
            ),
          ),
        ],
      ),
      Row(
        spacing: 6,
        children: [
          Text('边框', style: UiText.sans(11.5, color: c.muted)),
          const Spacer(),
          ComicColorSwatchRow(
            title: '气泡边框色',
            selectedColorValue: spec.strokeColorValue,
            presets: const [0xFF111111, 0xFFFFFFFF, 0xFFE5484D],
            recentColors: recentColors,
            onColorCommitted: (col) => onColorCommitted?.call(col.toARGB32()),
            onPickFromCanvas: onPickFromCanvas == null
                ? null
                : () => onPickFromCanvas!(
                    (col) => onChanged(
                      element.copyWith(
                        bubble: spec.copyWith(
                          strokeColorValue: col.toARGB32(),
                        ),
                      ),
                    ),
                  ),
            onSelected: (hex) => onChanged(
              element.copyWith(
                bubble: spec.copyWith(strokeColorValue: hex),
              ),
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> _typographyControls(BuildContext context) {
    final c = context.ui;
    final currentFontLabel = fonts
        .where((f) => f.family == element.fontFamily)
        .map((f) => f.displayNameZh)
        .firstOrNull ??
        element.fontFamily;

    return [
      // 1. 顶部 16+ 套一键「字体模板」横滚卡片栏
      if (textPresets.isNotEmpty || onSaveCustomTextPreset != null)
        ComicTextPresetStrip(
          presets: textPresets,
          onApplyPreset: _applyTextPreset,
          onSaveAsCustomPreset: onSaveCustomTextPreset == null
              ? null
              : () => _promptSaveTextPreset(context),
          onDeleteCustomPreset: onDeleteCustomTextPreset,
        ),

      // 2. 分组搜索字体选择器触发条 + 改字按钮
      Row(
        spacing: 6,
        children: [
          Expanded(
            child: UiPressable(
              onTap: () async {
                final picked = await showComicFontPickerDialog(
                  context,
                  fonts: fonts,
                  currentFamily: element.fontFamily,
                  onImportFont: onImportCustomFont,
                  onOpenCustomFontsFolder: onOpenCustomFontsFolder,
                  onRefreshFonts: onRefreshFonts,
                  onDeleteCustomFont: onDeleteCustomFont,
                );
                if (picked != null) {
                  onChanged(
                    element.copyWith(
                      fontFamily: picked.family,
                      scaleX: picked.recommendedScaleX,
                    ),
                  );
                }
              },
              builder: (_, hover) => Container(
                height: 28,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: hover ? c.hover : c.control,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: c.line),
                ),
                child: Row(
                  spacing: 5,
                  children: [
                    Expanded(
                      child: Text(
                        currentFontLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: element.fontFamily,
                          fontSize: 12,
                          color: c.ink,
                        ),
                      ),
                    ),
                    UiGlyph(UiGlyphs.chevronDown, size: 12, color: c.muted),
                  ],
                ),
              ),
            ),
          ),
          UiBtn(
            size: UiBtnSize.small,
            onTap: onEditText,
            children: const [Text('改字')],
          ),
        ],
      ),

      // 3. 横竖排 + 纵中横开关
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          UiSeg<ComicWritingMode>(
            values: ComicWritingMode.values,
            selected: element.writingMode,
            labelOf: (m) => m == ComicWritingMode.verticalRl ? '日漫竖排' : '横排',
            onChanged: (m) => onChanged(element.copyWith(writingMode: m)),
          ),
          if (element.writingMode == ComicWritingMode.verticalRl)
            UiFilterChip(
              label: '纵中横',
              selected: element.tateChuYoko,
              onTap: () => onChanged(
                element.copyWith(tateChuYoko: !element.tateChuYoko),
              ),
            ),
        ],
      ),

      // 4. 字重（300/400/500/700/900）+ 斜体
      Row(
        spacing: 4,
        children: [
          Expanded(
            child: UiSeg<int>(
              values: const [300, 400, 500, 700, 900],
              selected: const [300, 400, 500, 700, 900].contains(
                      element.fontWeightValue,
                    )
                  ? element.fontWeightValue
                  : (element.bold ? 700 : 400),
              labelOf: (w) => switch (w) {
                300 => '细',
                400 => '常',
                500 => '中',
                700 => '粗',
                _ => '黑',
              },
              onChanged: (w) => onChanged(
                element.copyWith(fontWeightValue: w, bold: w >= 700),
              ),
            ),
          ),
          UiFilterChip(
            label: '斜体',
            selected: element.italic,
            onTap: () => onChanged(element.copyWith(italic: !element.italic)),
          ),
        ],
      ),

      // 5. 核心字形滑条：字号 / 字距 / 行距 / 长体缩放 / 倾斜角
      _MiniSlider(
        label: '字号',
        valueText: '${element.fontSize.round()}',
        value: ((element.fontSize - 10) / 110.0).clamp(0.0, 1.0),
        onChanged: (t) => onChanged(
          element.copyWith(fontSize: (10 + t * 110).roundToDouble()),
        ),
      ),
      _MiniSlider(
        label: '字距',
        valueText: element.letterSpacing.toStringAsFixed(1),
        value: ((element.letterSpacing + 4) / 24.0).clamp(0.0, 1.0),
        onChanged: (t) => onChanged(
          element.copyWith(
            letterSpacing: ((-4 + t * 24) * 2).round() / 2.0,
          ),
        ),
      ),
      _MiniSlider(
        label: '行距',
        valueText: element.lineHeight.toStringAsFixed(2),
        value: ((element.lineHeight - 0.8) / 1.6).clamp(0.0, 1.0),
        onChanged: (t) => onChanged(
          element.copyWith(
            lineHeight: ((0.8 + t * 1.6) * 20).round() / 20.0,
          ),
        ),
      ),
      _MiniSlider(
        label: '长体',
        valueText: '${element.scaleX.toStringAsFixed(2)}×',
        value: ((element.scaleX - 0.5) / 1.1).clamp(0.0, 1.0),
        onChanged: (t) => onChanged(
          element.copyWith(
            scaleX: ((0.5 + t * 1.1) * 20).round() / 20.0,
          ),
        ),
      ),
      _MiniSlider(
        label: '倾斜',
        valueText: '${element.slantDeg.round()}°',
        value: ((element.slantDeg + 30) / 60.0).clamp(0.0, 1.0),
        onChanged: (t) => onChanged(
          element.copyWith(slantDeg: (-30 + t * 60).roundToDouble()),
        ),
      ),

      Container(height: 1, color: c.line.withValues(alpha: 0.6)),

      // 6. 主色 + 外描边
      Row(
        spacing: 6,
        children: [
          Text('主色', style: UiText.sans(11.5, color: c.muted)),
          const Spacer(),
          ComicColorSwatchRow(
            title: '文字主色',
            selectedColorValue: element.textColorValue,
            presets: const [0xFF111111, 0xFFFFFFFF, 0xFFE5484D, 0xFFFF6B9D],
            recentColors: recentColors,
            onColorCommitted: (col) => onColorCommitted?.call(col.toARGB32()),
            onPickFromCanvas: onPickFromCanvas == null
                ? null
                : () => onPickFromCanvas!(
                    (col) => onChanged(
                      element.copyWith(textColorValue: col.toARGB32()),
                    ),
                  ),
            onSelected: (hex) =>
                onChanged(element.copyWith(textColorValue: hex)),
          ),
        ],
      ),
      _MiniSlider(
        label: '描边',
        valueText: element.textStrokeWidth.toStringAsFixed(1),
        value: (element.textStrokeWidth / 12.0).clamp(0.0, 1.0),
        onChanged: (t) => onChanged(
          element.copyWith(textStrokeWidth: (t * 12.0 * 2).round() / 2.0),
        ),
      ),
      if (element.textStrokeWidth > 0)
        Row(
          spacing: 6,
          children: [
            Text('边色', style: UiText.sans(11.5, color: c.muted)),
            const Spacer(),
            ComicColorSwatchRow(
              title: '文字描边色',
              selectedColorValue: element.textStrokeColorValue,
              presets: const [0xFFFFFFFF, 0xFF111111, 0xFFE5484D, 0xFFFF6B9D],
              recentColors: recentColors,
              onColorCommitted: (col) => onColorCommitted?.call(col.toARGB32()),
              onPickFromCanvas: onPickFromCanvas == null
                  ? null
                  : () => onPickFromCanvas!(
                      (col) => onChanged(
                        element.copyWith(textStrokeColorValue: col.toARGB32()),
                      ),
                    ),
              onSelected: (hex) =>
                  onChanged(element.copyWith(textStrokeColorValue: hex)),
            ),
          ],
        ),

      // 7. 柔光白晕 / 阴影
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text('柔光白晕', style: UiText.sans(11.5, color: c.muted)),
          UiPressable(
            onTap: () => onChanged(
              element.copyWith(glowEnabled: !element.glowEnabled),
            ),
            builder: (_, _) => UiSwitch(value: element.glowEnabled),
          ),
        ],
      ),
      if (element.glowEnabled) ...[
        Row(
          spacing: 6,
          children: [
            Text('光色', style: UiText.sans(11.5, color: c.muted)),
            const Spacer(),
            ComicColorSwatchRow(
              title: '柔光 / 阴影颜色',
              selectedColorValue: element.glowColorValue,
              presets: const [0xFFFFFFFF, 0xFFFF6B9D, 0xFF111111, 0xFFF5B546],
              recentColors: recentColors,
              onColorCommitted: (col) => onColorCommitted?.call(col.toARGB32()),
              onPickFromCanvas: onPickFromCanvas == null
                  ? null
                  : () => onPickFromCanvas!(
                      (col) => onChanged(
                        element.copyWith(glowColorValue: col.toARGB32()),
                      ),
                    ),
              onSelected: (hex) =>
                  onChanged(element.copyWith(glowColorValue: hex)),
            ),
          ],
        ),
        _MiniSlider(
          label: '羽化',
          valueText: '${element.glowBlurRadius.round()}px',
          value: (element.glowBlurRadius / 32.0).clamp(0.0, 1.0),
          onChanged: (t) => onChanged(
            element.copyWith(glowBlurRadius: (t * 32.0).roundToDouble()),
          ),
        ),
      ],

      // 8. 独立文字底衬色
      if (element.kind == ComicElementKind.text)
        Row(
          spacing: 6,
          children: [
            Text('底衬', style: UiText.sans(11.5, color: c.muted)),
            const Spacer(),
            ComicColorSwatchRow(
              title: '文字底衬颜色',
              selectedColorValue: element.textBgColorValue,
              presets: const [0xFFFFFFFF, 0xFF111111, 0xCCFFFFFF],
              allowClear: true,
              clearLabel: '透明',
              onClear: () => onChanged(element.copyWith(clearTextBgColor: true)),
              recentColors: recentColors,
              onColorCommitted: (col) => onColorCommitted?.call(col.toARGB32()),
              onPickFromCanvas: onPickFromCanvas == null
                  ? null
                  : () => onPickFromCanvas!(
                      (col) => onChanged(
                        element.copyWith(textBgColorValue: col.toARGB32()),
                      ),
                    ),
              onSelected: (hex) =>
                  onChanged(element.copyWith(textBgColorValue: hex)),
            ),
          ],
        ),

      // 9. 颤音 / 发抖特效
      _MiniSlider(
        label: '颤抖',
        valueText: element.jitterAmount.toStringAsFixed(1),
        value: (element.jitterAmount / 12.0).clamp(0.0, 1.0),
        onChanged: (t) => onChanged(
          element.copyWith(jitterAmount: (t * 12.0 * 2).round() / 2.0),
        ),
      ),
    ];
  }

  List<Widget> _stickerControls(BuildContext context) {
    final c = context.ui;
    return [
      Row(
        children: [
          Text('混合', style: UiText.sans(11.5, color: c.muted)),
          const Spacer(),
          UiSeg<BlendMode>(
            values: const [
              BlendMode.srcOver,
              BlendMode.multiply,
              BlendMode.screen,
            ],
            selected:
                const [BlendMode.srcOver, BlendMode.multiply, BlendMode.screen]
                    .contains(element.blendMode)
                ? element.blendMode
                : BlendMode.srcOver,
            labelOf: (m) => switch (m) {
              BlendMode.multiply => '正片叠底',
              BlendMode.screen => '滤色',
              _ => '正常',
            },
            onChanged: (m) => onChanged(element.copyWith(blendMode: m)),
          ),
        ],
      ),
      Row(
        spacing: 5,
        children: [
          Text('改色', style: UiText.sans(11.5, color: c.muted)),
          const Spacer(),
          ComicColorSwatchRow(
            title: '贴纸改色',
            selectedColorValue: element.tintColorValue,
            presets: const [0xFF111111, 0xFFFFFFFF, 0xFFE5484D, 0xFFFF6B9D],
            allowClear: true,
            clearLabel: '原色',
            onClear: () => onChanged(element.copyWith(clearTintColor: true)),
            recentColors: recentColors,
            onColorCommitted: (col) => onColorCommitted?.call(col.toARGB32()),
            onPickFromCanvas: onPickFromCanvas == null
                ? null
                : () => onPickFromCanvas!(
                    (col) => onChanged(
                      element.copyWith(tintColorValue: col.toARGB32()),
                    ),
                  ),
            onSelected: (hex) =>
                onChanged(element.copyWith(tintColorValue: hex)),
          ),
        ],
      ),
      _MiniSlider(
        label: '羽化',
        valueText: '${element.featherPx.round()}px',
        value: (element.featherPx / 32.0).clamp(0.0, 1.0),
        onChanged: (t) =>
            onChanged(element.copyWith(featherPx: (t * 32.0).roundToDouble())),
      ),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text('网点平铺', style: UiText.sans(11.5, color: c.muted)),
          UiPressable(
            onTap: () =>
                onChanged(element.copyWith(tileable: !element.tileable)),
            builder: (_, _) => UiSwitch(value: element.tileable),
          ),
        ],
      ),
      if (element.tileable)
        _MiniSlider(
          label: '平铺比',
          valueText: '${element.tileScale.toStringAsFixed(1)}×',
          value: ((element.tileScale - 0.2) / 3.8).clamp(0.0, 1.0),
          onChanged: (t) => onChanged(
            element.copyWith(tileScale: 0.2 + (t * 38).round() / 10.0),
          ),
        ),
    ];
  }
}

class _MiniSlider extends StatelessWidget {
  const _MiniSlider({
    required this.label,
    required this.valueText,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final String valueText;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Row(
      spacing: 6,
      children: [
        SizedBox(
          width: 34,
          child: Text(label, style: UiText.sans(11.5, color: c.muted)),
        ),
        Expanded(
          child: UiSlider(
            compact: true,
            value: value.clamp(0.0, 1.0),
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 34,
          child: Text(
            valueText,
            textAlign: TextAlign.right,
            style: UiText.mono(11, color: c.ink),
          ),
        ),
      ],
    );
  }
}

/// 按住 `Tab` 时全屏高亮全部分镜编号（类游戏计分板 + Windows Display 识别序号）。
class ComicTabPanelOverlayPainter extends CustomPainter {
  const ComicTabPanelOverlayPainter({
    required this.page,
    required this.colors,
    required this.viewportScale,
    this.activePanelId,
  });

  final ComicPage page;
  final UiColors colors;
  final double viewportScale;
  final String? activePanelId;

  @override
  void paint(Canvas canvas, Size size) {
    final pageW = math.max(1.0, page.width.toDouble());
    final pageH = math.max(1.0, page.height.toDouble());
    final sx = size.width / pageW;
    final sy = size.height / pageH;
    final inv = 1.0 / viewportScale.clamp(0.14, 5.0);

    canvas.save();
    canvas.scale(sx, sy);

    final visibleLayers = {
      for (final l in page.ensureLayers().layers)
        if (l.visible) l.id,
    };
    final sorted = sortPanelsByReadingOrder(page.panels, page.readingDirection);

    for (var i = 0; i < sorted.length; i++) {
      final panel = sorted[i];
      if (!visibleLayers.contains(panel.layerId) || panel.points.length < 3) {
        continue;
      }
      final isSelected = panel.id == activePanelId;
      final isOverlay = panel.type == ComicPanelType.overlay;

      final poly = Path()
        ..moveTo(panel.points.first.dx, panel.points.first.dy);
      for (var k = 1; k < panel.points.length; k++) {
        poly.lineTo(panel.points[k].dx, panel.points[k].dy);
      }
      poly.close();

      final fillColor = isSelected
          ? colors.brand.withValues(alpha: 0.24)
          : (isOverlay
                ? colors.amber.withValues(alpha: 0.20)
                : (colors.dark ? Colors.white : Colors.black).withValues(
                    alpha: 0.16,
                  ));
      final strokeColor = isSelected
          ? colors.brand
          : (isOverlay ? colors.amber : colors.strong);

      canvas.drawPath(poly, Paint()..color = fillColor);
      if (isSelected) {
        canvas.drawPath(
          poly,
          Paint()
            ..color = colors.brand.withValues(alpha: 0.45)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 7.0 * inv
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, 4.0 * inv),
        );
      }
      canvas.drawPath(
        poly,
        Paint()
          ..color = strokeColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = (isSelected ? 2.8 : 1.8) * inv,
      );

      // 计算正中央视觉质心并钳位在多边形内部
      final box = panelBounds(panel.points);
      final center = clampPointToPolygon(panel.points, box.center);

      final numLabel = '#${i + 1}';
      final statusText = panel.hasImage
          ? (panel.imageNaturalWidth != null && panel.imageNaturalHeight != null
                ? '已填图 · ${panel.imageNaturalWidth}×${panel.imageNaturalHeight}'
                : '已填图')
          : (panel.genConfig.hasConfiguredTask ? '已设参 · 待生图' : '待生图');

      final maxW = math.max(40.0, box.width * 0.84);
      final maxH = math.max(32.0, box.height * 0.84);
      final baseFontSize = (36.0 * inv)
          .clamp(18.0, math.min(maxH * 0.55, 120.0))
          .toDouble();

      final numTp = TextPainter(
        text: TextSpan(
          text: numLabel,
          style: UiText.mono(
            baseFontSize,
            weight: FontWeight.w800,
            color: isSelected
                ? colors.onBrand
                : (isOverlay ? const Color(0xFF111111) : colors.ink),
            height: 1.0,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      final showSubtitle =
          (isSelected || maxH >= baseFontSize * 2.1) && maxW >= 80.0 * inv;
      TextPainter? subTp;
      if (showSubtitle) {
        subTp = TextPainter(
          text: TextSpan(
            text: statusText,
            style: UiText.sans(
              (11.0 * inv).clamp(9.0, 26.0),
              weight: FontWeight.w600,
              color: isSelected
                  ? colors.onBrand.withValues(alpha: 0.9)
                  : colors.muted,
              height: 1.1,
            ),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
          ellipsis: '…',
        )..layout(maxWidth: maxW - 18.0 * inv);
      }

      final padX = 14.0 * inv;
      final padY = 8.0 * inv;
      final cardW = math.min(
        maxW,
        math.max(numTp.width, subTp?.width ?? 0) + padX * 2,
      );
      final cardH = math.min(
        maxH,
        numTp.height + (subTp != null ? subTp.height + 4.0 * inv : 0) + padY * 2,
      );
      final cardRect = Rect.fromCenter(
        center: center,
        width: cardW,
        height: cardH,
      );
      final cardRRect = RRect.fromRectAndRadius(
        cardRect,
        Radius.circular(10.0 * inv),
      );

      final cardBg = isSelected
          ? colors.brand
          : (isOverlay
                ? colors.amber.withValues(alpha: 0.94)
                : colors.raised.withValues(alpha: 0.92));

      canvas.drawRRect(
        cardRRect.shift(Offset(0, 3.0 * inv)),
        Paint()
          ..color = Colors.black.withValues(alpha: 0.28)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 8.0 * inv),
      );
      canvas.drawRRect(cardRRect, Paint()..color = cardBg);
      canvas.drawRRect(
        cardRRect,
        Paint()
          ..color = isSelected
              ? Colors.white.withValues(alpha: 0.35)
              : strokeColor.withValues(alpha: 0.6)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4 * inv,
      );

      final contentTop =
          cardRect.center.dy -
          (numTp.height + (subTp != null ? subTp.height + 4.0 * inv : 0)) / 2.0;
      numTp.paint(
        canvas,
        Offset(cardRect.center.dx - numTp.width / 2.0, contentTop),
      );
      if (subTp != null) {
        subTp.paint(
          canvas,
          Offset(
            cardRect.center.dx - subTp.width / 2.0,
            contentTop + numTp.height + 4.0 * inv,
          ),
        );
      }
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(ComicTabPanelOverlayPainter old) =>
      old.page != page ||
      old.colors != colors ||
      old.viewportScale != viewportScale ||
      old.activePanelId != activePanelId;
}

/// 右下角极简 WOF 风格快捷键操作指南浮条（可一键折叠成角落 `?` 小圆钮）。
class _ComicShortcutGuideOverlay extends StatelessWidget {
  const _ComicShortcutGuideOverlay({
    required this.isOverview,
    required this.expanded,
    required this.onToggle,
  });

  final bool isOverview;
  final bool expanded;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    if (!expanded) {
      return Tooltip(
        message: '展开漫画工作台快捷键指南',
        child: GenFloat(
          children: [
            GenIb(
              key: const Key('comic-guide-expand-btn'),
              glyph: UiGlyphs.help,
              size: 26,
              glyphSize: 14,
              onTap: () => onToggle(true),
            ),
          ],
        ),
      );
    }

    final items = isOverview
        ? const [
            (['单击页卡'], '平滑放大进入分页'),
            (['长按页卡'], '拖拽排序 / 自由摆放'),
            (['滚轮'], '平移画布 (Shift 横移)'),
            (['Ctrl', '滚轮'], '缩放画布视角'),
            (['W', 'A', 'S', 'D'], '键盘漫游视角'),
          ]
        : const [
            (['按住 Tab'], '高亮全部分镜编号'),
            (['Ctrl', '滚轮'], '缩放 (≤35%退回总览)'),
            (['滚轮'], '平移画布 (空格拖动)'),
            (['V', 'C', 'U', 'T'], '选 / 切 / 框 / 字'),
            (['Esc', 'G'], '平滑返回多页总览'),
          ];

    const radius = BorderRadius.all(Radius.circular(10));
    return Stack(
      key: const Key('comic-shortcut-guide-card'),
      children: [
        // 卡片本体仅作只读提示，不阻挡用户从右下角拖动画布平移
        IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              boxShadow: [
                BoxShadow(
                  color: GenFormat.shadow(c),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: StudioGlassSurface(
              borderRadius: radius,
              backdropBlur: true,
              useGradient: false,
              child: SizedBox(
                width: 214,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 7, 6, 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 5,
                    children: [
                      Row(
                        children: [
                          UiGlyph(
                            UiGlyphs.keyboard,
                            size: 12.5,
                            color: c.accent,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              isOverview ? '总览操作指南' : '分页操作指南',
                              style: UiText.sans(
                                11.5,
                                weight: FontWeight.w700,
                                color: c.ink,
                                height: 1.1,
                              ),
                            ),
                          ),
                          const SizedBox(width: 22, height: 20),
                        ],
                      ),
                      Container(
                        height: 1,
                        color: c.line.withValues(alpha: 0.7),
                      ),
                      for (final row in items)
                        Row(
                          spacing: 6,
                          children: [
                            UiKeycaps(
                              row.$1,
                              style: UiKeycapStyle.compact,
                              gap: 2,
                            ),
                            Expanded(
                              child: Text(
                                row.$2,
                                textAlign: TextAlign.right,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: UiText.sans(
                                  10.5,
                                  color: c.muted,
                                  height: 1.1,
                                ),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          right: 6,
          top: 7,
          child: GenIb(
            key: const Key('comic-guide-collapse-btn'),
            glyph: UiGlyphs.close,
            size: 20,
            glyphSize: 11,
            tooltip: '折叠为角落 ? 按钮',
            onTap: () => onToggle(false),
          ),
        ),
      ],
    );
  }
}

class _LabeledMonoInput extends StatelessWidget {
  const _LabeledMonoInput({required this.label, required this.controller});
  final String label;
  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Text(label, style: UiText.sans(11.5, color: c.muted)),
        Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(
            color: c.control,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: c.line),
          ),
          child: TextField(
            controller: controller,
            style: UiText.mono(12.5, color: c.ink),
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: uiBareDecoration(),
          ),
        ),
      ],
    );
  }
}
