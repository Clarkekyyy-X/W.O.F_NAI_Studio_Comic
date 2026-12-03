import 'package:flutter/material.dart';

import '../../../core/comic/comic_resolution.dart';
import '../../../core/services/anlas_calculator.dart';
import '../../../data/models/comic/comic_models.dart';
import '../gen/gen_format.dart';
import '../gen/gen_parts.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_text.dart';
import '../kit/ui_tip.dart';
import 'comic_ui_contract.dart';

/// 嵌入 WOF 左侧 `GenEditorColumn` 顶栏与模块滚动区之间的 `34px` 分镜上下文条。
///
/// 提供：
/// 1. 分镜切换胶囊 `分镜 #N ▾`（带普通蓝点 / 叠格琥珀点与一键新增分镜入口）；
/// 2. 一键「匹配画框推荐分辨率」胶囊（带 `UiTip` 浮层显示推荐 `W×H`、画框比例与 Opus 免费/Anlas 状态）；
/// 3. 快速前后切格按钮。
class ComicPanelContextBar extends StatelessWidget {
  const ComicPanelContextBar({
    super.key,
    required this.data,
    this.onSelectPanel,
    this.onApplyRecommendedResolution,
    this.onAddPanel,
  });

  final ComicPanelContextBarData data;
  final ValueChanged<String>? onSelectPanel;
  final void Function(int width, int height)? onApplyRecommendedResolution;
  final VoidCallback? onAddPanel;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final active = data.activePanel;
    final hasPanels = data.panels.isNotEmpty;
    final isOverlay = active?.type == ComicPanelType.overlay;
    final dotColor = active == null
        ? c.faint
        : (isOverlay ? c.amber : c.brand);

    final activeIdx = active == null
        ? -1
        : data.panels.indexWhere((p) => p.id == active.id);

    return Container(
      key: const Key('comic-panel-context-bar'),
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: GenPanelSurface.activeOf(context)
            ? Colors.transparent
            : c.bg.withValues(alpha: 0.65),
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Row(
        spacing: 6,
        children: [
          // 1. 分镜切换胶囊
          PopupMenuButton<String>(
            tooltip: '切换当前编辑的分镜格',
            onSelected: (value) {
              if (value == '__add__') {
                onAddPanel?.call();
              } else {
                onSelectPanel?.call(value);
              }
            },
            itemBuilder: (_) => [
              for (var i = 0; i < data.panels.length; i++)
                () {
                  final p = data.panels[i];
                  final ov = p.type == ComicPanelType.overlay;
                  final selected = p.id == data.activePanelId;
                  return PopupMenuItem<String>(
                    value: p.id,
                    child: Row(
                      spacing: 8,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: ov ? c.amber : c.brand,
                            shape: BoxShape.circle,
                          ),
                        ),
                        Text(
                          '分镜 #${i + 1}${ov ? ' (叠格)' : ''}',
                          style: UiText.sans(
                            12.5,
                            weight: selected
                                ? FontWeight.w700
                                : FontWeight.w400,
                            color: c.ink,
                          ),
                        ),
                        const Spacer(),
                        if (p.hasImage)
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: c.ok,
                              shape: BoxShape.circle,
                            ),
                          ),
                        if (p.genConfig.hasConfiguredTask)
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: c.accent,
                              shape: BoxShape.circle,
                            ),
                          ),
                      ],
                    ),
                  );
                }(),
              if (onAddPanel != null) ...[
                if (data.panels.isNotEmpty) const PopupMenuDivider(),
                const PopupMenuItem<String>(
                  value: '__add__',
                  child: Text('+ 新增分镜格'),
                ),
              ],
            ],
            child: Container(
              height: 24,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: c.control,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: GenFormat.capsuleBorder(c)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 5,
                children: [
                  if (data.generatingPanelId != null &&
                      data.generatingPanelId == data.activePanelId)
                    const UiSpinner(size: 10)
                  else
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: dotColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                  Text(
                    active != null && data.activePanelNumber > 0
                        ? '分镜 #${data.activePanelNumber}'
                        : (hasPanels ? '选择分镜' : '无分镜'),
                    style: UiText.sans(
                      11.5,
                      weight: FontWeight.w600,
                      color: c.ink,
                      height: 1.0,
                    ),
                  ),
                  UiGlyph(UiGlyphs.chevronDown, size: 11, color: c.muted),
                ],
              ),
            ),
          ),

          // 前后快速切格
          if (data.panels.length > 1 && activeIdx >= 0) ...[
            GenIb(
              glyph: UiGlyphs.chevronLeft,
              size: 22,
              glyphSize: 12,
              dim: activeIdx <= 0,
              tooltip: '上一分镜格',
              onTap: activeIdx > 0
                  ? () => onSelectPanel?.call(data.panels[activeIdx - 1].id)
                  : null,
            ),
            GenIb(
              glyph: UiGlyphs.chevronRight,
              size: 22,
              glyphSize: 12,
              dim: activeIdx >= data.panels.length - 1,
              tooltip: '下一分镜格',
              onTap: activeIdx < data.panels.length - 1
                  ? () => onSelectPanel?.call(data.panels[activeIdx + 1].id)
                  : null,
            ),
          ],

          const Spacer(),

          // 2. 一键「匹配画框推荐分辨率」胶囊（带 UiTip 详情浮层）
          if (data.recommendation case final rec?)
            _ResolutionMatchPill(
              recommendation: rec,
              matched: data.isResolutionMatched,
              isOpus: data.isOpus,
              onApply: onApplyRecommendedResolution == null
                  ? null
                  : () => onApplyRecommendedResolution!(
                      rec.primary.width,
                      rec.primary.height,
                    ),
            )
          else if (onAddPanel != null && !hasPanels)
            UiPressable(
              onTap: onAddPanel,
              builder: (context, hover) => Container(
                height: 24,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: hover ? c.hover : c.control,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '+ 添加分镜格',
                  style: UiText.sans(11.5, color: c.accent, height: 1.0),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ResolutionMatchPill extends StatelessWidget {
  const _ResolutionMatchPill({
    required this.recommendation,
    required this.matched,
    required this.isOpus,
    required this.onApply,
  });

  final ComicResolutionRecommendation recommendation;
  final bool matched;
  final bool isOpus;
  final VoidCallback? onApply;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final primary = recommendation.primary;
    final ratioText = recommendation.panelAspectRatio.toStringAsFixed(2);
    final isFree =
        isOpus && primary.isOpusFreeEligible && primary.estimatedAnlas == 0;

    return GenHoverTip(
      width: 248,
      gap: 10,
      tip: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [
          Row(
            spacing: 6,
            children: [
              Expanded(
                child: Text(
                  '画框推荐分辨率',
                  style: UiTipStyle.strong(context),
                ),
              ),
              Text(
                primary.label,
                style: UiTipStyle.number(context),
              ),
            ],
          ),
          Text(
            '画框宽高比 $ratioText:1 · ${isFree ? "Opus 免费额度内" : "预计 ${primary.estimatedAnlas} Anlas"}',
            style: UiTipStyle.secondary(context),
          ),
          if (recommendation.options.length > 1)
            Text(
              '可选档位：${recommendation.options.map((o) => o.label).join(" / ")}',
              style: UiTipStyle.secondary(context),
            ),
        ],
      ),
      child: UiPressable(
        onTap: onApply,
        builder: (context, hover) => Container(
          height: 24,
          padding: const EdgeInsets.symmetric(horizontal: 7),
          decoration: BoxDecoration(
            color: matched
                ? c.ok.withValues(alpha: 0.12)
                : (hover ? c.hover : c.control),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: matched
                  ? c.ok.withValues(alpha: 0.45)
                  : (hover ? c.accent.withValues(alpha: 0.5) : c.line),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              UiGlyph(
                matched ? UiGlyphs.check : UiGlyphs.sizes,
                size: 11.5,
                strokeWidth: matched ? 2.4 : 1.8,
                color: matched ? c.ok : c.accent,
              ),
              Text(
                matched ? '已匹配' : '匹配',
                style: UiText.sans(
                  11,
                  weight: FontWeight.w600,
                  color: matched ? c.ok : c.ink,
                  height: 1.0,
                ),
              ),
              Text(
                '${primary.width}×${primary.height}',
                style: UiText.mono(
                  10.5,
                  color: matched ? c.ok : c.muted,
                  height: 1.0,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 传入 `GenEditorColumn(bottom: ...)` 的原生风漫画生成底栏。
///
/// 左侧 40px 品牌蓝主按钮复刻 `GenGenerateButton`（「生成分镜 #N」+ 右侧 Anlas 角标），
/// 右侧紧贴 `40×40` 边框按钮「依次生成全页」（批量运行中自动切为进度条 + 停止后续按钮）。
class ComicGenerateBottomBar extends StatelessWidget {
  const ComicGenerateBottomBar({
    super.key,
    required this.data,
    this.onGeneratePanel,
    this.onStopPanel,
    this.onGenerateAllPage,
    this.onStopAllPage,
  });

  final ComicGenerateBottomBarData data;
  final VoidCallback? onGeneratePanel;
  final VoidCallback? onStopPanel;
  final VoidCallback? onGenerateAllPage;
  final VoidCallback? onStopAllPage;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final runningSingle = data.isSingleRunning;
    final runningBatch = data.isBatchRunning;
    final running = runningSingle || runningBatch;
    final ready = data.state == ComicGenerateRunState.ready;
    final blocked = data.state == ComicGenerateRunState.blocked;
    final cooldown = data.state == ComicGenerateRunState.cooldown;

    final mainTap = switch (data.state) {
      ComicGenerateRunState.ready => onGeneratePanel,
      ComicGenerateRunState.generatingPanel => onStopPanel,
      ComicGenerateRunState.generatingPage => onStopAllPage,
      _ => null,
    };

    final progress = runningBatch
        ? data.pageProgress?.fraction
        : (runningSingle ? data.singleProgress : null);

    final mainLabel = switch (data.state) {
      ComicGenerateRunState.generatingPanel =>
        '停止生成分镜 #${data.activePanelNumber}',
      ComicGenerateRunState.generatingPage => '停止后续分镜',
      ComicGenerateRunState.cooldown => '冷却中 ${data.cooldownSeconds}s',
      ComicGenerateRunState.blocked => data.blockedReason ?? '无法生成',
      ComicGenerateRunState.ready =>
        data.activePanelNumber > 0
            ? '生成分镜 #${data.activePanelNumber}'
            : '请先选择分镜',
    };

    final mainButton = UiPressable(
      key: const Key('comic-generate-panel-btn'),
      onTap: mainTap,
      builder: (context, hover) {
        final bg = ready
            ? (hover ? Color.lerp(c.brand, Colors.black, .08)! : c.brand)
            : (running && hover ? c.hover : c.control);
        final fg = ready ? c.onBrand : (running ? c.ink : c.faint);
        return Container(
          height: 40,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (running && progress != null)
                Positioned.fill(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: AnimatedFractionallySizedBox(
                      duration: reduce
                          ? Duration.zero
                          : const Duration(milliseconds: 280),
                      widthFactor: progress.clamp(0.0, 1.0),
                      heightFactor: 1,
                      child: ColoredBox(
                        key: const Key('comic-generate-progress'),
                        color: c.accent.withValues(alpha: .16),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(left: 14, right: 9),
                child: Row(
                  spacing: 8,
                  children: [
                    if (running)
                      UiGlyph(UiGlyphs.stop, size: 13, filled: true, color: fg)
                    else if (cooldown)
                      UiGlyph(UiGlyphs.clock, size: 15, color: fg),
                    Expanded(
                      child: Text(
                        mainLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(
                          14,
                          weight: FontWeight.w500,
                          color: fg,
                        ),
                      ),
                    ),
                    if (runningBatch && data.pageProgress != null)
                      Text(
                        '${data.pageProgress!.currentIndex + 1} / ${data.pageProgress!.totalPanels}',
                        style: UiText.mono(
                          12.5,
                          weight: FontWeight.w500,
                          color: c.muted,
                        ),
                      )
                    else if (runningSingle && data.singleProgress != null)
                      Text(
                        '${(data.singleProgress! * 100).round()}%',
                        style: UiText.mono(
                          12.5,
                          weight: FontWeight.w500,
                          color: c.muted,
                        ),
                      ),
                    if (ready || blocked)
                      _ComicCostBadge(
                        cost: data.singlePanelCost,
                        insufficient: data.singlePanelInsufficient,
                        dim: !ready,
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );

    final batchCanRun =
        ready && data.pageQueueCount > 0 && onGenerateAllPage != null;
    final batchButton = GenHoverTip(
      width: 244,
      gap: 10,
      tip: GenBarTipContent(
        title: runningBatch ? '停止整页顺序生成' : '依次生成全页',
        body: runningBatch
            ? '等待当前分镜完成后立即中止后续队列'
            : (data.pageQueueCount > 0
                  ? '按阅读顺序依次生成本页 ${data.pageQueueCount} 个已设参分镜并自动填入画框'
                  : '请先为本页至少一个分镜配置提示词'),
        price: !runningBatch && data.pageEstimatedTotalCost != null
            ? (data.pageEstimatedTotalCost == 0
                  ? Text(
                      '免费',
                      style: UiTipStyle.strong(context).copyWith(color: c.ok),
                    )
                  : GenAnlas(
                      '${data.pageEstimatedTotalCost}',
                      color: c.tipInk,
                    ))
            : null,
      ),
      child: UiPressable(
        key: const Key('comic-generate-page-btn'),
        onTap: runningBatch
            ? onStopAllPage
            : (batchCanRun ? onGenerateAllPage : null),
        builder: (context, hover) {
          final enabled = runningBatch || batchCanRun;
          return Opacity(
            opacity: enabled ? 1.0 : 0.42,
            child: Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: runningBatch
                    ? c.error.withValues(alpha: hover ? 0.18 : 0.12)
                    : (hover ? c.hover : c.raised),
                border: Border.all(
                  color: runningBatch
                      ? c.error.withValues(alpha: 0.55)
                      : c.line,
                ),
                borderRadius: BorderRadius.circular(6),
              ),
              child: UiGlyph(
                runningBatch ? UiGlyphs.stop : UiGlyphs.layers,
                size: runningBatch ? 13 : 16,
                filled: runningBatch,
                color: runningBatch ? c.error : (hover ? c.ink : c.muted),
              ),
            ),
          );
        },
      ),
    );

    return Container(
      key: const Key('comic-generate-bar'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: GenPanelSurface.activeOf(context)
            ? Colors.transparent
            : c.bg.withValues(alpha: .5),
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Row(
        spacing: 6,
        children: [
          Expanded(
            child: blocked && data.blockedReason != null
                ? Tooltip(message: data.blockedReason!, child: mainButton)
                : mainButton,
          ),
          batchButton,
        ],
      ),
    );
  }
}

/// 复刻 `GenGenerateButton._Cost` 的 Anlas 价格角标。
class _ComicCostBadge extends StatelessWidget {
  const _ComicCostBadge({
    required this.cost,
    required this.insufficient,
    this.dim = false,
  });

  final int? cost;
  final bool insufficient;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final ink = insufficient ? Colors.white : const Color(0xFF111111);
    return Opacity(
      opacity: dim ? .6 : 1,
      child: Container(
        height: 22,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: insufficient ? c.error : Colors.white,
          borderRadius: BorderRadius.circular(5),
        ),
        child: cost == null
            ? const SizedBox(
                width: 22,
                child: Center(child: UiSpinner(size: 12)),
              )
            : GenAnlas(
                cost == AnlasCalculator.invalidCost ? '—' : '$cost',
                color: ink,
              ),
      ),
    );
  }
}
