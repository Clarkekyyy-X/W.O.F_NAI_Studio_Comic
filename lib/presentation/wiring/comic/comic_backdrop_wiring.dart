import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/canvas_channel_provider.dart';
import '../../providers/canvas_settings_provider.dart';
import '../../ui/channel/channel_contract.dart';
import '../../ui/channel/channel_layer.dart';
import '../../ui/channel/channel_settings.dart';
import '../../ui/kit/ui_colors.dart';
import '../../ui/kit/ui_popover.dart';

/// 贯通整个漫画工作台窗口的统一动态视觉通道底景（100% 复刻 `GenerationPanelBackdropWiring`）。
///
/// - 全窗口只绘制一份连续实时动态场景（14 景 GPU 世界 + 5 景 ASCII 字符艺术）；
/// - 通过 [ValueListenableBuilder] 订阅画布相机 [cameraListenable]，平移缩放零整页重建；
/// - 左右侧栏区域按用户可调的 `sideTransparency` 叠加本底柔化膜，搭配 `GenPanelSurface` 呈现原生磨砂通透感；
/// - 高对比度模式下自动退化为仅裁切中央画布区域，侧栏保持实底。
class ComicPanelBackdropWiring extends ConsumerStatefulWidget {
  const ComicPanelBackdropWiring({
    super.key,
    required this.canvasViewport,
    required this.cameraListenable,
    this.emptyCanvas = false,
    this.generating = false,
  });

  final Rect canvasViewport;
  final ValueListenable<ChannelCamera> cameraListenable;
  final bool emptyCanvas;
  final bool generating;

  @override
  ConsumerState<ComicPanelBackdropWiring> createState() =>
      _ComicPanelBackdropWiringState();
}

class _ComicPanelBackdropWiringState
    extends ConsumerState<ComicPanelBackdropWiring> {
  bool _rememberedLaunch = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _rememberedLaunch) return;
      _rememberedLaunch = true;
      ref
          .read(canvasChannelNotifierProvider.notifier)
          .rememberActiveRandomTheme();
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(canvasChannelNotifierProvider);
    if (settings.mode == ChannelMode.off) return const SizedBox.expand();

    final reducedMotion = ref.watch(canvasReducedMotionNotifierProvider);
    final highContrast = MediaQuery.highContrastOf(context);
    final effectiveSettings = reducedMotion
        ? settings.copyWith(motion: false, ruler: false)
        : settings.copyWith(ruler: false);
    final uiColors = context.ui;

    return LayoutBuilder(
      builder: (context, constraints) {
        final bounds = Offset.zero & constraints.biggest;
        if (bounds.isEmpty) return const SizedBox.expand();
        final center = widget.canvasViewport.intersect(bounds);

        // 正常宽窗下将视觉主舞台对齐中央画布中心；极窄窗下平滑过渡至全窗中心
        final tCenter = ((center.width - 120.0) / 160.0).clamp(0.0, 1.0);
        final stageCenterX = center.isEmpty
            ? bounds.center.dx
            : ui.lerpDouble(bounds.center.dx, center.center.dx, tCenter)!;

        final stage = ValueListenableBuilder<ChannelCamera>(
          valueListenable: widget.cameraListenable,
          builder: (context, cam, _) {
            final camera = widget.emptyCanvas
                ? ChannelCamera.welcome(widget.canvasViewport.size)
                : cam;
            final offset = camera.offset + widget.canvasViewport.topLeft;
            return ChannelBackdrop(
              key: const ValueKey('comic-panel-backdrop-stage'),
              pass: ChannelPaintPass.scene,
              data: ChannelViewData(
                settings: effectiveSettings,
                camera: ChannelCamera(offset: offset, scale: camera.scale),
                welcome: widget.emptyCanvas,
                mouseParallax: widget.emptyCanvas,
                batches: const [],
                now: DateTime.now(),
                generating: widget.generating,
                stageCenterX: stageCenterX,
                interactiveRect: center.isEmpty ? null : center,
              ),
            );
          },
        );

        if (highContrast) {
          if (center.isEmpty) return const SizedBox.expand();
          return Stack(
            key: const Key('comic-panel-backdrop'),
            children: [
              Positioned.fill(
                child: ClipRect(
                  clipper: _ComicRectClipper(center),
                  child: stage,
                ),
              ),
            ],
          );
        }

        final veilAlpha = (1.0 - settings.sideTransparency).clamp(0.0, 1.0);
        final veilColor = uiColors.bg.withValues(alpha: veilAlpha);

        return Stack(
          key: const Key('comic-panel-backdrop'),
          children: [
            Positioned.fill(child: stage),
            if (center.left > 0)
              Positioned(
                key: const ValueKey('comic-panel-veil-left'),
                left: 0,
                top: 0,
                width: center.left,
                height: bounds.height,
                child: ColoredBox(color: veilColor),
              ),
            if (center.right < bounds.right)
              Positioned(
                key: const ValueKey('comic-panel-veil-right'),
                left: center.right,
                top: 0,
                width: bounds.right - center.right,
                height: bounds.height,
                child: ColoredBox(color: veilColor),
              ),
          ],
        );
      },
    );
  }
}

/// 漫画工作台原地视觉通道快捷设置浮层内容（与生图页 `gen_canvas.dart` 共享同一个 `canvasChannelNotifierProvider`）。
class ComicChannelSettingsPopover extends ConsumerWidget {
  const ComicChannelSettingsPopover({super.key, this.generating = false});

  final bool generating;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(canvasChannelNotifierProvider);
    final maxHeight = math.max(
      240.0,
      MediaQuery.sizeOf(context).height * 0.72,
    );
    return UiPopoverSurface(
      key: const Key('comic-channel-settings-popover'),
      width: 316,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: ChannelSettingsSection(
            settings: settings,
            generating: generating,
            onChanged: (next) =>
                ref.read(canvasChannelNotifierProvider.notifier).set(next),
          ),
        ),
      ),
    );
  }
}

class _ComicRectClipper extends CustomClipper<Rect> {
  const _ComicRectClipper(this.rect);
  final Rect rect;

  @override
  Rect getClip(Size size) => rect;

  @override
  bool shouldReclip(_ComicRectClipper oldClipper) => oldClipper.rect != rect;
}
