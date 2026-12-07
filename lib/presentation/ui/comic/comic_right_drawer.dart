import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../core/comic/comic_templates.dart';
import '../../../data/models/comic/comic_models.dart';
import '../../widgets/navigation/window_chrome_layout.dart';
import '../channel/channel_layer.dart';
import '../gen/gen_format.dart';
import '../gen/gen_parts.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_slider.dart';
import '../kit/ui_text.dart';
import 'comic_canvas_view.dart';
import 'comic_color_picker.dart';
import 'comic_horizontal_scroller.dart';
import 'comic_page_painter.dart';
import 'comic_template_manager_dialog.dart';
import 'comic_ui_contract.dart';

/// 漫画工作台右侧紧凑四标签抽屉（复刻 WOF `GenHistoryPanel` 架构与视觉密度）。
///
/// 自动避让 `WindowChromeScope.heightOf(context)` 无边框窗口控制三键。
class ComicRightDrawer extends StatefulWidget {
  const ComicRightDrawer({
    super.key,
    required this.width,
    required this.state,
    required this.callbacks,
  });

  final double width;
  final ComicRightDrawerState state;
  final ComicRightDrawerCallbacks callbacks;

  @override
  State<ComicRightDrawer> createState() => _ComicRightDrawerState();
}

class _ComicRightDrawerState extends State<ComicRightDrawer> {
  // Tab 2 模板库过滤态：'all' | 'favorites' | 'custom' | 内置/自定义分类 ID
  String _selectedTemplateCatId = 'all';

  // Tab 3 贴纸库过滤态
  String _stickerSectionFilter = 'all'; // 'all' | section.id | 'favorites'
  String? _stickerCategoryFilter;
  final _stickerSearchCtrl = TextEditingController();
  String _stickerQuery = '';

  @override
  void dispose() {
    _stickerSearchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final glassActive =
        widget.state.panelBackdrop ||
        ChannelHostBackdropScope.activeOf(context);
    return GenPanelSurface(
      key: const Key('comic-right-drawer'),
      width: widget.width,
      enabled: glassActive,
      border: Border(left: BorderSide(color: c.line)),
      child: WindowPaneInset(
        key: const Key('comic-right-window-inset'),
        enabled: widget.state.captionInset,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeader(context),
            Expanded(
              child: switch (widget.state.activeTab) {
                ComicRightDrawerTab.layers => _buildLayersTab(context),
                ComicRightDrawerTab.templates => _buildTemplatesTab(context),
                ComicRightDrawerTab.stickers => _buildStickersTab(context),
                ComicRightDrawerTab.pages => _buildPagesTab(context),
              },
            ),
          ],
        ),
      ),
    );
  }

  // ───────────────────────── 顶部 40px 分段切换栏 ─────────────────────────

  Widget _buildHeader(BuildContext context) {
    final c = context.ui;
    return Container(
      height: 40,
      padding: const EdgeInsets.only(left: 6, right: 6),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: WindowHeaderDragSurface(
        enabled: !widget.state.captionInset,
        child: Row(
          spacing: 6,
          children: [
            Tooltip(
              message: '收起右侧抽屉',
              child: UiPressable(
                onTap: widget.callbacks.onCollapse,
                builder: (context, hover) => Container(
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: hover ? c.hover : c.control,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: UiGlyph(
                    UiGlyphs.chevronRight,
                    size: 13,
                    color: hover ? c.ink : c.muted,
                  ),
                ),
              ),
            ),
            Expanded(
              child: Container(
                height: 28,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: c.control,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  spacing: 2,
                  children: [
                    for (final tab in ComicRightDrawerTab.values)
                      Expanded(
                        child: _DrawerTabPill(
                          label: tab.labelZh,
                          selected: widget.state.activeTab == tab,
                          onTap: () => widget.callbacks.onTabChanged?.call(tab),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ───────────────────────── Tab 1: 分镜 & 图层 ─────────────────────────

  Widget _buildLayersTab(BuildContext context) {
    final c = context.ui;
    final page = widget.state.activePage.ensureLayers();
    final sortedPanels = sortPanelsByReadingOrder(
      page.panels,
      page.readingDirection,
    );
    // 图层栈视觉上按顶层在前（与 CSP / PS 一致）
    final layersTopDown = page.layers.reversed.toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 上半区：分镜格列表
        GenModuleHeader(
          children: [
            const Text('分镜格'),
            GenCount('${sortedPanels.length}'),
            const Spacer(),
            GenIb(
              glyph: ComicGlyphs.frame,
              size: 24,
              glyphSize: 14,
              tooltip: '新增普通分镜格',
              onTap: () =>
                  widget.callbacks.onAddPanel?.call(ComicPanelType.normal),
            ),
            GenIb(
              glyph: ComicGlyphs.overlayFrame,
              size: 24,
              glyphSize: 14,
              color: c.amber,
              tooltip: '新增叠加画中画格',
              onTap: () =>
                  widget.callbacks.onAddPanel?.call(ComicPanelType.overlay),
            ),
          ],
        ),
        Expanded(
          flex: 5,
          child: sortedPanels.isEmpty
              ? Center(
                  child: Text(
                    '暂无分镜格，点右上角或套用模板',
                    style: UiText.sans(12, color: c.faint),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
                  itemCount: sortedPanels.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 4),
                  itemBuilder: (context, index) {
                    final panel = sortedPanels[index];
                    final selected = panel.id == widget.state.activePanelId;
                    final generating =
                        panel.id == widget.state.generatingPanelId;
                    final isOverlay = panel.type == ComicPanelType.overlay;

                    return UiPressable(
                      onTap: () => widget.callbacks.onSelectPanel?.call(panel.id),
                      builder: (context, hover) => Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: selected
                              ? GenFormat.selected(c)
                              : (hover ? c.hover : GenFormat.softBg(c)),
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(
                            color: selected
                                ? (isOverlay ? c.amber : c.accent)
                                : c.line,
                          ),
                        ),
                        child: Row(
                          spacing: 7,
                          children: [
                            // 迷你多边形轮廓预览
                            Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color: c.card,
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(color: c.line),
                              ),
                              child: CustomPaint(
                                painter: _SinglePanelMiniPainter(
                                  panel: panel,
                                  pageSize: page.size,
                                  colors: c,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(
                                    spacing: 5,
                                    children: [
                                      Text(
                                        '#${index + 1}',
                                        style: UiText.mono(
                                          12,
                                          weight: FontWeight.w700,
                                          color: isOverlay ? c.amber : c.ink,
                                          height: 1.1,
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 4,
                                          vertical: 1,
                                        ),
                                        decoration: BoxDecoration(
                                          color: (isOverlay
                                                  ? c.amber
                                                  : c.accent)
                                              .withValues(alpha: 0.14),
                                          borderRadius: BorderRadius.circular(3),
                                        ),
                                        child: Text(
                                          isOverlay ? '叠格' : '分镜',
                                          style: UiText.sans(
                                            10,
                                            weight: FontWeight.w600,
                                            color: isOverlay
                                                ? c.amber
                                                : c.accent,
                                            height: 1.1,
                                          ),
                                        ),
                                      ),
                                      const Spacer(),
                                      if (generating)
                                        const UiSpinner(size: 11)
                                      else ...[
                                        if (panel.hasImage)
                                          Tooltip(
                                            message: '已填入图片',
                                            child: Container(
                                              width: 6,
                                              height: 6,
                                              decoration: BoxDecoration(
                                                color: c.ok,
                                                shape: BoxShape.circle,
                                              ),
                                            ),
                                          ),
                                        if (panel.genConfig.hasConfiguredTask)
                                          Tooltip(
                                            message: '已配置提示词/参数',
                                            child: Container(
                                              width: 6,
                                              height: 6,
                                              decoration: BoxDecoration(
                                                color: c.accent,
                                                shape: BoxShape.circle,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    panel.genConfig.imageParams.prompt
                                            .trim()
                                            .isNotEmpty
                                        ? panel.genConfig.imageParams.prompt
                                              .trim()
                                        : (panel.hasImage ? '已填图' : '未设提示词'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: UiText.sans(
                                      11,
                                      color: c.muted,
                                      height: 1.1,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (hover || selected) ...[
                              GenIb(
                                glyph: UiGlyphs.arrowUp,
                                size: 20,
                                glyphSize: 12,
                                dim: index == 0,
                                tooltip: '上移顺序',
                                onTap: index > 0
                                    ? () => widget.callbacks.onReorderPanel
                                          ?.call(panel.id, -1)
                                    : null,
                              ),
                              GenIb(
                                glyph: UiGlyphs.arrowDown,
                                size: 20,
                                glyphSize: 12,
                                dim: index == sortedPanels.length - 1,
                                tooltip: '下移顺序',
                                onTap: index < sortedPanels.length - 1
                                    ? () => widget.callbacks.onReorderPanel
                                          ?.call(panel.id, 1)
                                    : null,
                              ),
                              GenIb(
                                glyph: UiGlyphs.trash,
                                size: 20,
                                glyphSize: 12,
                                color: c.error,
                                tooltip: '删除分镜格',
                                onTap: () => widget.callbacks.onDeletePanel
                                    ?.call(panel.id),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),

        Container(height: 1, color: c.line),

        // 下半区：图层管理
        GenModuleHeader(
          children: [
            const Text('图层'),
            GenCount('${layersTopDown.length}'),
            const Spacer(),
            PopupMenuButton<ComicLayerKind>(
              tooltip: '新建图层',
              onSelected: (k) => widget.callbacks.onAddLayer?.call(k),
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: ComicLayerKind.drawing,
                  child: Text('新建手绘/通用层'),
                ),
                PopupMenuItem(
                  value: ComicLayerKind.bubble,
                  child: Text('新建气泡/文字层'),
                ),
                PopupMenuItem(
                  value: ComicLayerKind.sticker,
                  child: Text('新建贴纸/特效层'),
                ),
                PopupMenuItem(
                  value: ComicLayerKind.overlay,
                  child: Text('新建叠加画框层'),
                ),
              ],
              child: Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.control,
                  borderRadius: BorderRadius.circular(5),
                ),
                child: UiGlyph(UiGlyphs.plus, size: 13, color: c.ink),
              ),
            ),
          ],
        ),
        Expanded(
          flex: 4,
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
            itemCount: layersTopDown.length,
            separatorBuilder: (_, _) => const SizedBox(height: 4),
            itemBuilder: (context, idx) {
              final layer = layersTopDown[idx];
              final isSelected = layer.id == widget.state.activeLayerId;
              final canDelete =
                  layersTopDown.length > 1 &&
                  layer.id != 'panels' &&
                  layer.id != 'overlays' &&
                  layer.id != 'dialogue';

              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                decoration: BoxDecoration(
                  color: isSelected
                      ? GenFormat.selected(c)
                      : GenFormat.softBg(c),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: isSelected ? c.accent : c.line,
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      spacing: 4,
                      children: [
                        GenIb(
                          glyph: layer.visible ? UiGlyphs.eye : UiGlyphs.eyeOff,
                          size: 22,
                          glyphSize: 13,
                          color: layer.visible ? c.ink : c.faint,
                          tooltip: layer.visible ? '隐藏图层' : '显示图层',
                          onTap: () => widget.callbacks.onToggleLayerVisible
                              ?.call(layer.id),
                        ),
                        GenIb(
                          glyph: layer.locked ? UiGlyphs.lock : UiGlyphs.unlock,
                          size: 22,
                          glyphSize: 12,
                          color: layer.locked ? c.amber : c.faint,
                          tooltip: layer.locked ? '解锁图层' : '锁定图层',
                          onTap: () => widget.callbacks.onToggleLayerLocked
                              ?.call(layer.id),
                        ),
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () =>
                                widget.callbacks.onSelectLayer?.call(layer.id),
                            onDoubleTap: () => _promptRename(
                              title: '重命名图层',
                              initial: layer.name,
                              onSubmit: (name) => widget.callbacks.onRenameLayer
                                  ?.call(layer.id, name),
                            ),
                            child: Text(
                              layer.name.isNotEmpty ? layer.name : layer.kind.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: UiText.sans(
                                12,
                                weight: isSelected
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                                color: layer.visible ? c.ink : c.faint,
                              ),
                            ),
                          ),
                        ),
                        GenIb(
                          glyph: UiGlyphs.arrowUp,
                          size: 20,
                          glyphSize: 11,
                          dim: idx == 0,
                          tooltip: '上移图层',
                          onTap: idx > 0
                              ? () => widget.callbacks.onReorderLayer?.call(
                                  layer.id,
                                  1,
                                )
                              : null,
                        ),
                        GenIb(
                          glyph: UiGlyphs.arrowDown,
                          size: 20,
                          glyphSize: 11,
                          dim: idx == layersTopDown.length - 1,
                          tooltip: '下移图层',
                          onTap: idx < layersTopDown.length - 1
                              ? () => widget.callbacks.onReorderLayer?.call(
                                  layer.id,
                                  -1,
                                )
                              : null,
                        ),
                        if (canDelete)
                          GenIb(
                            glyph: UiGlyphs.trash,
                            size: 20,
                            glyphSize: 11,
                            color: c.error,
                            tooltip: '删除图层',
                            onTap: () =>
                                widget.callbacks.onDeleteLayer?.call(layer.id),
                          ),
                      ],
                    ),
                    if (isSelected) ...[
                      const SizedBox(height: 4),
                      Row(
                        spacing: 6,
                        children: [
                          Text(
                            '透明度',
                            style: UiText.sans(11, color: c.muted),
                          ),
                          Expanded(
                            child: UiSlider(
                              compact: true,
                              value: layer.opacity.clamp(0.0, 1.0),
                              onChanged: (v) => widget
                                  .callbacks
                                  .onLayerOpacityChanged
                                  ?.call(layer.id, v),
                            ),
                          ),
                          SizedBox(
                            width: 34,
                            child: Text(
                              '${(layer.opacity * 100).round()}%',
                              textAlign: TextAlign.right,
                              style: UiText.mono(11, color: c.ink),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  // ───────────────────────── Tab 2: 模板库 (168+ 套 + 自定义 + 分类管理) ─────────────────────────

  List<ComicResolvedTemplateCategory> _effectiveTemplateCategories(
    ComicTemplateOverrides overrides,
  ) {
    if (widget.state.resolvedCategories.isNotEmpty) {
      return widget.state.resolvedCategories;
    }
    final list = <ComicResolvedTemplateCategory>[];
    var order = 0;
    for (final cat in ComicTemplateCategory.values) {
      if (cat == ComicTemplateCategory.custom) continue;
      list.add(
        ComicResolvedTemplateCategory(
          id: cat.name,
          labelZh: cat.labelZh,
          labelEn: cat.name,
          isCustomCategory: false,
          builtinCategory: cat,
          order: order++,
        ),
      );
    }
    final customCats = List<ComicCustomCategory>.from(overrides.customCategories)
      ..sort((a, b) => a.order.compareTo(b.order));
    for (final cc in customCats) {
      list.add(
        ComicResolvedTemplateCategory(
          id: cc.id,
          labelZh: cc.name,
          labelEn: cc.name,
          isCustomCategory: true,
          order: order++,
        ),
      );
    }
    list.add(
      ComicResolvedTemplateCategory(
        id: ComicTemplateCategory.custom.name,
        labelZh: ComicTemplateCategory.custom.labelZh,
        labelEn: ComicTemplateCategory.custom.name,
        isCustomCategory: false,
        builtinCategory: ComicTemplateCategory.custom,
        order: order,
      ),
    );
    return list;
  }

  String _effectiveCategoryIdOf(
    ComicTemplate tpl,
    ComicTemplateOverrides overrides,
    Set<String> validCatIds,
  ) {
    final over = overrides.categoryOverrides[tpl.id];
    if (over != null && validCatIds.contains(over)) {
      return over;
    }
    return tpl.custom ? ComicTemplateCategory.custom.name : tpl.category.name;
  }

  String _effectiveTemplateTitle(
    ComicTemplate tpl,
    ComicTemplateOverrides overrides,
  ) {
    final customName = overrides.nameOverrides[tpl.id]?.trim();
    if (customName != null && customName.isNotEmpty) return customName;
    return tpl.nameZh;
  }

  Future<void> _showTemplateContextMenu(
    BuildContext context,
    Offset globalPos,
    ComicTemplate tpl,
    bool isFavorite,
  ) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final pos = RelativeRect.fromRect(
      Rect.fromLTWH(globalPos.dx, globalPos.dy, 1, 1),
      Offset.zero & overlay.size,
    );

    final action = await showMenu<String>(
      context: context,
      position: pos,
      items: [
        const PopupMenuItem<String>(
          value: 'new_page',
          child: Text('新增空白页作为新页'),
        ),
        const PopupMenuItem<String>(
          value: 'replace_page',
          child: Text('替换已有某一页的分镜…'),
        ),
        const PopupMenuItem<String>(
          value: 'overlay_layer',
          child: Text('作为某一页分镜的叠层…'),
        ),
        const PopupMenuDivider(),
        PopupMenuItem<String>(
          value: 'favorite',
          child: Text(isFavorite ? '取消收藏模板' : '收藏此模板'),
        ),
        const PopupMenuItem<String>(
          value: 'open_manager',
          child: Text('在模板管理中心中管理…'),
        ),
      ],
    );
    if (!context.mounted || action == null) return;

    switch (action) {
      case 'new_page':
        if (widget.callbacks.onAddPageFromTemplate != null) {
          widget.callbacks.onAddPageFromTemplate!.call(tpl);
        } else {
          widget.callbacks.onApplyTemplate?.call(tpl);
        }
      case 'replace_page':
        final pages = widget.state.project.pages;
        if (pages.isEmpty) return;
        final targetId = await showComicTemplateTargetPageDialog(
          context,
          pages: pages,
          activePageId: widget.state.activePage.id,
          template: tpl,
          isReplaceWithOverflowWarning: true,
        );
        if (targetId != null) {
          if (widget.callbacks.onReplacePageWithTemplate != null) {
            widget.callbacks.onReplacePageWithTemplate!.call(targetId, tpl);
          } else {
            widget.callbacks.onApplyTemplate?.call(tpl);
          }
        }
      case 'overlay_layer':
        final pages = widget.state.project.pages;
        if (pages.isEmpty) return;
        final targetId = await showComicTemplateTargetPageDialog(
          context,
          pages: pages,
          activePageId: widget.state.activePage.id,
          template: tpl,
          isReplaceWithOverflowWarning: false,
        );
        if (targetId != null) {
          widget.callbacks.onAddTemplateAsOverlayLayer?.call(targetId, tpl);
        }
      case 'favorite':
        widget.callbacks.onToggleTemplateFavorite?.call(tpl.id);
      case 'open_manager':
        _openTemplateManager(context);
    }
  }

  void _openTemplateManager(BuildContext context) {
    if (widget.callbacks.onOpenTemplateManager != null) {
      widget.callbacks.onOpenTemplateManager!.call();
      return;
    }
    showComicTemplateManagerDialog(
      context,
      state: widget.state,
      callbacks: widget.callbacks,
    );
  }

  Widget _buildTemplatesTab(BuildContext context) {
    final c = context.ui;
    final overrides = widget.state.templateOverrides;
    final categories = _effectiveTemplateCategories(overrides);
    final validCatIds = categories.map((e) => e.id).toSet();

    final builtins = widget.state.templates.isNotEmpty
        ? widget.state.templates
        : builtinComicTemplates;
    final customs = widget.state.customTemplates;
    final visibleAll = [
      ...customs,
      ...builtins,
    ].where((t) => !overrides.hiddenIds.contains(t.id)).toList();

    final favCount = visibleAll
        .where((t) => overrides.favoriteIds.contains(t.id))
        .length;

    // 校验当前选中分类是否仍有效（若自定义分类刚被删则回退到 all）
    final activeCat =
        (_selectedTemplateCatId == 'all' ||
            _selectedTemplateCatId == 'favorites' ||
            validCatIds.contains(_selectedTemplateCatId))
        ? _selectedTemplateCatId
        : 'all';

    List<ComicTemplate> filtered;
    if (activeCat == 'all') {
      filtered = visibleAll;
    } else if (activeCat == 'favorites') {
      filtered = visibleAll
          .where((t) => overrides.favoriteIds.contains(t.id))
          .toList();
    } else {
      filtered = visibleAll
          .where(
            (t) =>
                _effectiveCategoryIdOf(t, overrides, validCatIds) == activeCat,
          )
          .toList();
      final orderList = overrides.orderByCategory[activeCat];
      if (orderList != null && orderList.isNotEmpty) {
        final rank = <String, int>{
          for (var i = 0; i < orderList.length; i++) orderList[i]: i,
        };
        filtered.sort((a, b) {
          final ra = rank[a.id];
          final rb = rank[b.id];
          if (ra != null && rb != null) return ra.compareTo(rb);
          if (ra != null) return -1;
          if (rb != null) return 1;
          return 0;
        });
      }
    }

    final cols = widget.width >= 310 ? 3 : 2;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 横滚全部分类胶囊（全部 / 收藏 / 10 大内置 + 自定义分类组 + 自定义模板）
        SizedBox(
          height: 36,
          child: ComicHorizontalScroller.list(
            key: const Key('comic-template-cat-scroller'),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            children: [
              _MiniCategoryChip(
                label: '全部 ${visibleAll.length}',
                selected: activeCat == 'all',
                onTap: () => setState(() => _selectedTemplateCatId = 'all'),
              ),
              const SizedBox(width: 4),
              _MiniCategoryChip(
                label: favCount > 0 ? '★ 收藏 $favCount' : '★ 收藏',
                selected: activeCat == 'favorites',
                onTap: () =>
                    setState(() => _selectedTemplateCatId = 'favorites'),
              ),
              for (final cat in categories) ...[
                const SizedBox(width: 4),
                _MiniCategoryChip(
                  label: cat.id == ComicTemplateCategory.custom.name
                      ? '${cat.labelZh} ${customs.length}'
                      : cat.labelZh,
                  selected: activeCat == cat.id,
                  onTap: () => setState(() => _selectedTemplateCatId = cat.id),
                ),
              ],
            ],
          ),
        ),

        // RTL 镜像开关 + 计数 + 管理模板中心入口
        Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: c.line)),
          ),
          child: Row(
            spacing: 6,
            children: [
              UiPressable(
                onTap: () => widget.callbacks.onToggleMirrorRtl?.call(
                  !widget.state.mirrorTemplateForRtl,
                ),
                builder: (_, _) => Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 5,
                  children: [
                    UiSwitch(value: widget.state.mirrorTemplateForRtl),
                    Text('RTL', style: UiText.sans(11, color: c.ink)),
                  ],
                ),
              ),
              GenCount('${filtered.length}'),
              const Spacer(),
              UiPressable(
                key: const Key('comic-open-template-manager'),
                onTap: () => _openTemplateManager(context),
                builder: (context, hover) => Container(
                  height: 22,
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: hover ? c.hover : c.control,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: hover ? c.accent : c.line),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 4,
                    children: [
                      UiGlyph(
                        UiGlyphs.grid,
                        size: 11,
                        color: hover ? c.accent : c.ink,
                      ),
                      Text(
                        '管理模板',
                        style: UiText.sans(
                          11,
                          weight: FontWeight.w500,
                          color: hover ? c.accent : c.ink,
                          height: 1.0,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),

        // 2~3 列矢量缩略图卡片网格（支持左键拖拽到总览画布新增页 + 右键 3 项精准套用菜单）
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Text(
                    activeCat == ComicTemplateCategory.custom.name
                        ? '还没有保存自定义模板'
                        : (activeCat == 'favorites'
                              ? '还没有收藏模板（悬停点星或右键收藏）'
                              : '暂无匹配模板'),
                    textAlign: TextAlign.center,
                    style: UiText.sans(12, color: c.faint),
                  ),
                )
              : GridView.builder(
                  padding: const EdgeInsets.all(8),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    crossAxisSpacing: 6,
                    mainAxisSpacing: 6,
                    childAspectRatio: 0.72,
                  ),
                  itemCount: filtered.length,
                  itemBuilder: (context, idx) {
                    final tpl = filtered[idx];
                    final isFav = overrides.favoriteIds.contains(tpl.id);
                    final title = _effectiveTemplateTitle(tpl, overrides);

                    final card = Tooltip(
                      message:
                          '$title（${tpl.panels.length} 格）\n'
                          '单击套用当前页 · 左键拖到总览画布新建页 · 右键选择套用方式',
                      waitDuration: const Duration(milliseconds: 500),
                      child: GestureDetector(
                        onSecondaryTapDown: (d) => _showTemplateContextMenu(
                          context,
                          d.globalPosition,
                          tpl,
                          isFav,
                        ),
                        child: UiPressable(
                          onTap: () =>
                              widget.callbacks.onApplyTemplate?.call(tpl),
                          builder: (context, hover) => Container(
                            decoration: BoxDecoration(
                              color: hover ? c.hover : GenFormat.softBg(c),
                              borderRadius: BorderRadius.circular(7),
                              border: Border.all(
                                color: hover ? c.accent : c.line,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  child: Stack(
                                    children: [
                                      Positioned.fill(
                                        child: RepaintBoundary(
                                          child: CustomPaint(
                                            painter: ComicTemplateThumbPainter(
                                              template: tpl,
                                              colors: c,
                                              mirrorRtl: widget
                                                  .state
                                                  .mirrorTemplateForRtl,
                                            ),
                                          ),
                                        ),
                                      ),
                                      // 右上格数角标
                                      Positioned(
                                        right: 4,
                                        top: 4,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 4,
                                            vertical: 1,
                                          ),
                                          decoration: BoxDecoration(
                                            color: c.bg.withValues(alpha: 0.85),
                                            borderRadius: BorderRadius.circular(
                                              3,
                                            ),
                                          ),
                                          child: Text(
                                            '${tpl.panels.length}格',
                                            style: UiText.mono(
                                              9.5,
                                              color: c.muted,
                                              height: 1.1,
                                            ),
                                          ),
                                        ),
                                      ),
                                      // 左下多图层叠层徽章
                                      if (tpl.hasOverlayLayer)
                                        Positioned(
                                          left: 4,
                                          bottom: 4,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 4,
                                              vertical: 1,
                                            ),
                                            decoration: BoxDecoration(
                                              color: c.amber.withValues(
                                                alpha: 0.88,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(3),
                                            ),
                                            child: Text(
                                              '叠层',
                                              style: UiText.sans(
                                                8.5,
                                                weight: FontWeight.w700,
                                                color: Colors.white,
                                                height: 1.1,
                                              ),
                                            ),
                                          ),
                                        ),
                                      // 左上收藏钮（或自定义删除）
                                      if (isFav || hover)
                                        Positioned(
                                          left: 3,
                                          top: 3,
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            spacing: 2,
                                            children: [
                                              GenIb(
                                                glyph: UiGlyphs.heart,
                                                size: 18,
                                                glyphSize: 10,
                                                filled: isFav,
                                                color: isFav
                                                    ? c.fav
                                                    : c.muted,
                                                tooltip: isFav
                                                    ? '取消收藏'
                                                    : '收藏模板',
                                                onTap: () => widget
                                                    .callbacks
                                                    .onToggleTemplateFavorite
                                                    ?.call(tpl.id),
                                              ),
                                              if (tpl.custom && hover)
                                                GenIb(
                                                  glyph: UiGlyphs.trash,
                                                  size: 18,
                                                  glyphSize: 10,
                                                  color: c.error,
                                                  tooltip: '删除自定义模板',
                                                  onTap: () => widget
                                                      .callbacks
                                                      .onDeleteCustomTemplate
                                                      ?.call(tpl.id),
                                                ),
                                            ],
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    5,
                                    0,
                                    5,
                                    5,
                                  ),
                                  child: Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: UiText.sans(
                                      11,
                                      color: hover ? c.ink : c.muted,
                                      height: 1.2,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );

                    return Draggable<ComicTemplate>(
                      data: tpl,
                      dragAnchorStrategy: pointerDragAnchorStrategy,
                      feedback: Material(
                        color: Colors.transparent,
                        child: Container(
                          width: 84,
                          height: 112,
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: c.raised.withValues(alpha: 0.94),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: c.accent, width: 1.5),
                            boxShadow: [
                              BoxShadow(
                                color: GenFormat.shadow(c),
                                blurRadius: 16,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 4,
                            children: [
                              Expanded(
                                child: CustomPaint(
                                  painter: ComicTemplateThumbPainter(
                                    template: tpl,
                                    colors: c,
                                    mirrorRtl:
                                        widget.state.mirrorTemplateForRtl,
                                    showPanelNumbers: true,
                                  ),
                                ),
                              ),
                              Text(
                                '+ $title',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: UiText.sans(
                                  10,
                                  weight: FontWeight.w600,
                                  color: c.accent,
                                  height: 1.1,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      child: card,
                    );
                  },
                ),
        ),

        // 底部固定：保存当前页为自定义模板
        Container(
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: c.line)),
          ),
          child: UiBtn(
            expand: true,
            size: UiBtnSize.small,
            onTap: () => _promptRename(
              title: '保存当前页为自定义模板',
              initial: '我的分镜模板',
              onSubmit: (name) =>
                  widget.callbacks.onSaveCurrentPageAsTemplate?.call(name),
            ),
            children: const [
              UiGlyph(UiGlyphs.saveAs, size: 13),
              Text('保存当前页为自定义模板'),
            ],
          ),
        ),
      ],
    );
  }

  // ───────────────────────── Tab 3: 贴纸库 (150+ 枚 + 自定义 + 外站) ─────────────────────────

  Widget _buildStickersTab(BuildContext context) {
    final c = context.ui;
    final allStickers = widget.state.stickers;

    // 1. 分区过滤
    final sectionFiltered = allStickers.where((s) {
      if (_stickerSectionFilter == 'all') return true;
      if (_stickerSectionFilter == 'favorites') return s.isFavorite;
      return s.section.id == _stickerSectionFilter;
    }).toList();

    // 2. 子分类集合
    final categories = <String, String>{};
    for (final s in sectionFiltered) {
      categories.putIfAbsent(s.category, () => s.effectiveCategoryLabel);
    }

    // 3. 子分类 + 搜索关键词过滤
    final q = _stickerQuery.trim().toLowerCase();
    final filtered = sectionFiltered.where((s) {
      if (_stickerCategoryFilter != null &&
          s.category != _stickerCategoryFilter) {
        return false;
      }
      if (q.isEmpty) return true;
      return s.nameZh.toLowerCase().contains(q) ||
          s.nameEn.toLowerCase().contains(q) ||
          s.effectiveCategoryLabel.toLowerCase().contains(q) ||
          s.tags.any((t) => t.toLowerCase().contains(q));
    }).toList();

    final selectedStickerElement = widget.state.activeElementId == null
        ? null
        : widget.state.activePage.elements
              .where(
                (e) =>
                    e.id == widget.state.activeElementId &&
                    e.kind == ComicElementKind.sticker,
              )
              .firstOrNull;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 分区横滚胶囊
        SizedBox(
          height: 36,
          child: ComicHorizontalScroller.list(
            key: const Key('comic-sticker-section-scroller'),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            children: [
              _MiniCategoryChip(
                label: '全部 ${allStickers.length}',
                selected: _stickerSectionFilter == 'all',
                onTap: () => setState(() {
                  _stickerSectionFilter = 'all';
                  _stickerCategoryFilter = null;
                }),
              ),
              for (final sec in ComicStickerSection.values) ...[
                const SizedBox(width: 4),
                _MiniCategoryChip(
                  label: sec.labelZh,
                  selected: _stickerSectionFilter == sec.id,
                  onTap: () => setState(() {
                    _stickerSectionFilter = sec.id;
                    _stickerCategoryFilter = null;
                  }),
                ),
              ],
              const SizedBox(width: 4),
              _MiniCategoryChip(
                label: '收藏',
                selected: _stickerSectionFilter == 'favorites',
                onTap: () => setState(() {
                  _stickerSectionFilter = 'favorites';
                  _stickerCategoryFilter = null;
                }),
              ),
            ],
          ),
        ),

        // 搜索框 + 刷新按钮
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
          child: Row(
            spacing: 5,
            children: [
              Expanded(
                child: Container(
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: c.control,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    spacing: 6,
                    children: [
                      UiGlyph(UiGlyphs.search, size: 13, color: c.faint),
                      Expanded(
                        child: TextField(
                          controller: _stickerSearchCtrl,
                          style: UiText.sans(12, color: c.ink),
                          decoration: uiBareDecoration(
                            hintText: '搜索贴纸 / 拟声词 / 网点…',
                            hintStyle: UiText.sans(11.5, color: c.faint),
                          ),
                          onChanged: (v) => setState(() => _stickerQuery = v),
                        ),
                      ),
                      if (_stickerQuery.isNotEmpty)
                        GenIb(
                          glyph: UiGlyphs.close,
                          size: 18,
                          glyphSize: 11,
                          onTap: () {
                            _stickerSearchCtrl.clear();
                            setState(() => _stickerQuery = '');
                          },
                        ),
                    ],
                  ),
                ),
              ),
              GenIb(
                glyph: UiGlyphs.refresh,
                size: 28,
                glyphSize: 14,
                tooltip: '重新扫描自定义贴纸目录',
                onTap: widget.callbacks.onRefreshStickers,
              ),
            ],
          ),
        ),

        // 子分类过滤胶囊
        if (categories.length > 1)
          SizedBox(
            height: 28,
            child: ComicHorizontalScroller.list(
              key: const Key('comic-sticker-cat-scroller'),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              children: [
                _MiniCategoryChip(
                  label: '全部分类',
                  selected: _stickerCategoryFilter == null,
                  onTap: () => setState(() => _stickerCategoryFilter = null),
                ),
                for (final entry in categories.entries) ...[
                  const SizedBox(width: 4),
                  _MiniCategoryChip(
                    label: entry.value,
                    selected: _stickerCategoryFilter == entry.key,
                    onTap: () =>
                        setState(() => _stickerCategoryFilter = entry.key),
                  ),
                ],
              ],
            ),
          ),

        // 单色一键改色 / 混合模式快捷预设条（选中贴纸时激活，接入全色谱大色轮）
        if (selectedStickerElement != null)
          Container(
            margin: const EdgeInsets.fromLTRB(8, 6, 8, 2),
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
            decoration: BoxDecoration(
              color: GenFormat.softBg(c),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: c.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 5,
              children: [
                Row(
                  spacing: 5,
                  children: [
                    Text('改色:', style: UiText.sans(11, color: c.muted)),
                    Expanded(
                      child: ComicColorSwatchRow(
                        title: '贴纸自定义改色',
                        selectedColorValue:
                            selectedStickerElement.tintColorValue,
                        presets: const [
                          0xFF111111,
                          0xFFFFFFFF,
                          0xFFE5484D,
                          0xFFFF69B4,
                        ],
                        allowClear: true,
                        clearLabel: '原色',
                        recentColors: widget.state.recentColors,
                        onClear: () => widget
                            .callbacks
                            .onApplyStickerStyleToSelected
                            ?.call(clearTint: true),
                        onSelected: (v) => widget
                            .callbacks
                            .onApplyStickerStyleToSelected
                            ?.call(tintColorValue: v, clearTint: false),
                        onColorCommitted: (col) => widget
                            .callbacks
                            .onColorCommitted
                            ?.call(col.toARGB32()),
                      ),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 5,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('混合:', style: UiText.sans(11, color: c.muted)),
                    _TinyActionChip(
                      label: '正常',
                      selected:
                          selectedStickerElement.blendMode == BlendMode.srcOver,
                      onTap: () => widget
                          .callbacks
                          .onApplyStickerStyleToSelected
                          ?.call(blendMode: BlendMode.srcOver, clearTint: false),
                    ),
                    _TinyActionChip(
                      label: '正片叠底',
                      selected:
                          selectedStickerElement.blendMode ==
                          BlendMode.multiply,
                      onTap: () => widget
                          .callbacks
                          .onApplyStickerStyleToSelected
                          ?.call(
                            blendMode:
                                selectedStickerElement.blendMode ==
                                    BlendMode.multiply
                                ? BlendMode.srcOver
                                : BlendMode.multiply,
                            clearTint: false,
                          ),
                    ),
                    _TinyActionChip(
                      label: '滤色',
                      selected:
                          selectedStickerElement.blendMode == BlendMode.screen,
                      onTap: () => widget
                          .callbacks
                          .onApplyStickerStyleToSelected
                          ?.call(
                            blendMode:
                                selectedStickerElement.blendMode ==
                                    BlendMode.screen
                                ? BlendMode.srcOver
                                : BlendMode.screen,
                            clearTint: false,
                          ),
                    ),
                  ],
                ),
              ],
            ),
          ),

        // 3 列透明棋盘格贴纸网格（支持点击插入 & 直接拖拽落点）
        Expanded(
          child: widget.state.stickersLoading
              ? const Center(child: UiSpinner(size: 18))
              : filtered.isEmpty
              ? Center(
                  child: Text(
                    _stickerSectionFilter == ComicStickerSection.custom.id
                        ? '将 PNG/WebP/SVG 拖进自定义目录后点刷新'
                        : '没有找到匹配的贴纸',
                    textAlign: TextAlign.center,
                    style: UiText.sans(12, color: c.faint),
                  ),
                )
              : GridView.builder(
                  padding: const EdgeInsets.all(8),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 6,
                    mainAxisSpacing: 6,
                    childAspectRatio: 0.86,
                  ),
                  itemCount: filtered.length,
                  itemBuilder: (context, idx) {
                    final item = filtered[idx];
                    return _StickerGridTile(
                      item: item,
                      decodedImage:
                          widget.state.decodedImages[item.assetPath] ??
                          widget.state.decodedImages[item.id],
                      onTap: () =>
                          widget.callbacks.onInsertSticker?.call(item),
                      onToggleFavorite: () =>
                          widget.callbacks.onToggleStickerFavorite?.call(
                            item.id,
                          ),
                    );
                  },
                ),
        ),

        // 底部固定：打开自定义贴纸目录 + 外部免费素材站弹窗
        Container(
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: c.line)),
          ),
          child: Row(
            spacing: 6,
            children: [
              Expanded(
                child: UiBtn(
                  expand: true,
                  size: UiBtnSize.small,
                  tooltip: widget.state.customStickersDirectory ?? '打开自定义贴纸文件夹',
                  onTap: widget.callbacks.onOpenCustomStickersDir,
                  children: const [
                    UiGlyph(UiGlyphs.folder, size: 13),
                    Flexible(
                      child: Text('自定义目录', overflow: TextOverflow.ellipsis),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: UiBtn(
                  expand: true,
                  size: UiBtnSize.small,
                  onTap: () => _openExternalSourcesDialog(context),
                  children: const [
                    UiGlyph(UiGlyphs.globe, size: 13),
                    Flexible(
                      child: Text('免费素材站', overflow: TextOverflow.ellipsis),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _openExternalSourcesDialog(BuildContext context) async {
    final sources = widget.state.externalStickerSources;
    await showDialog<void>(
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
            width: 440,
            height: 420,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 10, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '外部免费漫画贴纸与网点素材站',
                          style: UiText.sans(
                            14,
                            weight: FontWeight.w700,
                            color: c.ink,
                          ),
                        ),
                      ),
                      GenIb(
                        glyph: UiGlyphs.close,
                        size: 26,
                        onTap: () => Navigator.of(ctx).pop(),
                      ),
                    ],
                  ),
                ),
                Container(height: 1, color: c.line),
                Expanded(
                  child: sources.isEmpty
                      ? Center(
                          child: Text(
                            '下载后的透明 PNG / SVG 直接放进自定义贴纸目录即可热加载使用。',
                            style: UiText.sans(12.5, color: c.muted),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.all(12),
                          itemCount: sources.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (_, idx) {
                            final s = sources[idx];
                            return Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: GenFormat.softBg(c),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: c.line),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 10,
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      spacing: 3,
                                      children: [
                                        Row(
                                          spacing: 6,
                                          children: [
                                            Flexible(
                                              child: Text(
                                                s.name,
                                                style: UiText.sans(
                                                  13,
                                                  weight: FontWeight.w600,
                                                  color: c.ink,
                                                ),
                                              ),
                                            ),
                                            UiMini(
                                              s.license,
                                              tone: UiMiniTone.ok,
                                            ),
                                          ],
                                        ),
                                        Text(
                                          s.descriptionZh,
                                          style: UiText.sans(
                                            11.5,
                                            color: c.muted,
                                            height: 1.35,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  UiBtn(
                                    size: UiBtnSize.small,
                                    onTap: () => widget
                                        .callbacks
                                        .onOpenExternalSourceUrl
                                        ?.call(s.url),
                                    children: const [
                                      UiGlyph(UiGlyphs.external, size: 12),
                                      Text('访问'),
                                    ],
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: c.panel,
                    border: Border(top: BorderSide(color: c.line)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '下载透明图后放入自定义贴纸目录，点刷新即可使用',
                          style: UiText.sans(11.5, color: c.muted),
                        ),
                      ),
                      UiBtn(
                        size: UiBtnSize.small,
                        onTap: () {
                          Navigator.of(ctx).pop();
                          widget.callbacks.onOpenCustomStickersDir?.call();
                        },
                        children: const [Text('打开目录')],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ───────────────────────── Tab 4: 页面与工程 ─────────────────────────

  Widget _buildPagesTab(BuildContext context) {
    final c = context.ui;
    final project = widget.state.project;
    final pages = project.pages;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 顶部工程切换 / 新建栏
        Container(
          padding: const EdgeInsets.fromLTRB(8, 7, 8, 7),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: c.line)),
          ),
          child: Row(
            spacing: 5,
            children: [
              Expanded(
                child: PopupMenuButton<String>(
                  tooltip: '切换漫画工程',
                  onSelected: (id) =>
                      widget.callbacks.onSelectProject?.call(id),
                  itemBuilder: (_) => [
                    for (final sum in widget.state.projectSummaries)
                      PopupMenuItem(
                        value: sum.id,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                sum.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${sum.pageCount}页',
                              style: UiText.mono(11, color: c.muted),
                            ),
                          ],
                        ),
                      ),
                  ],
                  child: Container(
                    height: 28,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      color: c.control,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      spacing: 5,
                      children: [
                        UiGlyph(UiGlyphs.book, size: 13, color: c.muted),
                        Expanded(
                          child: Text(
                            project.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: UiText.sans(
                              12,
                              weight: FontWeight.w600,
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
              GenIb(
                glyph: UiGlyphs.pencil,
                size: 26,
                glyphSize: 13,
                tooltip: '重命名当前工程',
                onTap: () => _promptRename(
                  title: '重命名漫画工程',
                  initial: project.title,
                  onSubmit: (name) =>
                      widget.callbacks.onRenameProject?.call(name),
                ),
              ),
              GenIb(
                glyph: UiGlyphs.plus,
                size: 26,
                glyphSize: 13,
                tooltip: '新建漫画工程',
                onTap: () => _promptRename(
                  title: '新建漫画工程',
                  initial: '新漫画作品',
                  onSubmit: (name) =>
                      widget.callbacks.onCreateProject?.call(name),
                ),
              ),
            ],
          ),
        ),

        // 多页矢量微缩预览列表（复刻 GenHistoryPanel 密度）
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.all(8),
            itemCount: pages.length,
            separatorBuilder: (_, _) => const SizedBox(height: 6),
            itemBuilder: (context, idx) {
              final page = pages[idx];
              final isActive = page.id == widget.state.activePage.id;
              final pageNo = (idx + 1).toString().padLeft(3, '0');
              final layoutTag = switch (page.layout) {
                ComicLayoutType.portrait => '竖版',
                ComicLayoutType.landscape => '横版',
                ComicLayoutType.spreadPortrait => '双列跨页',
                ComicLayoutType.spreadLandscape => '双行跨页',
              };
              final aspect = (page.width / math.max(1, page.height)).clamp(
                0.55,
                2.2,
              );

              return UiPressable(
                onTap: () => widget.callbacks.onSelectPage?.call(page.id),
                builder: (context, hover) => Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: isActive
                        ? GenFormat.selected(c)
                        : (hover ? c.hover : GenFormat.softBg(c)),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: isActive ? c.accent : c.line,
                    ),
                  ),
                  child: Row(
                    spacing: 8,
                    children: [
                      // 矢量微缩预览
                      Container(
                        width: 44,
                        height: 54,
                        alignment: Alignment.center,
                        child: AspectRatio(
                          aspectRatio: aspect,
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(3),
                              border: Border.all(color: c.strong, width: 0.8),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: RepaintBoundary(
                              child: CustomPaint(
                                painter: ComicPageMiniPainter(
                                  page: page,
                                  colors: c,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 3,
                          children: [
                            Row(
                              spacing: 5,
                              children: [
                                Text(
                                  pageNo,
                                  style: UiText.mono(
                                    11.5,
                                    weight: FontWeight.w700,
                                    color: isActive ? c.accent : c.muted,
                                    height: 1.1,
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    page.title.isNotEmpty
                                        ? page.title
                                        : '第 ${idx + 1} 页',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: UiText.sans(
                                      12.5,
                                      weight: isActive
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                      color: c.ink,
                                      height: 1.1,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            Text(
                              '$layoutTag · ${page.panels.length} 格 · ${page.width}×${page.height}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: UiText.mono(
                                10.5,
                                color: c.muted,
                                height: 1.1,
                              ),
                            ),
                            Row(
                              spacing: 2,
                              children: [
                                GenIb(
                                  glyph: UiGlyphs.copy,
                                  size: 20,
                                  glyphSize: 11,
                                  tooltip: '复制此页',
                                  onTap: () => widget.callbacks.onDuplicatePage
                                      ?.call(page.id),
                                ),
                                GenIb(
                                  glyph: UiGlyphs.pencil,
                                  size: 20,
                                  glyphSize: 11,
                                  tooltip: '重命名',
                                  onTap: () => _promptRename(
                                    title: '重命名页面',
                                    initial: page.title.isNotEmpty
                                        ? page.title
                                        : '第 ${idx + 1} 页',
                                    onSubmit: (name) => widget
                                        .callbacks
                                        .onRenamePage
                                        ?.call(page.id, name),
                                  ),
                                ),
                                GenIb(
                                  glyph: UiGlyphs.arrowUp,
                                  size: 20,
                                  glyphSize: 11,
                                  dim: idx == 0,
                                  tooltip: '上移',
                                  onTap: idx > 0
                                      ? () => widget.callbacks.onReorderPage
                                            ?.call(page.id, -1)
                                      : null,
                                ),
                                GenIb(
                                  glyph: UiGlyphs.arrowDown,
                                  size: 20,
                                  glyphSize: 11,
                                  dim: idx == pages.length - 1,
                                  tooltip: '下移',
                                  onTap: idx < pages.length - 1
                                      ? () => widget.callbacks.onReorderPage
                                            ?.call(page.id, 1)
                                      : null,
                                ),
                                const Spacer(),
                                if (pages.length > 1)
                                  GenIb(
                                    glyph: UiGlyphs.trash,
                                    size: 20,
                                    glyphSize: 11,
                                    color: c.error,
                                    tooltip: '删除此页',
                                    onTap: () => widget.callbacks.onDeletePage
                                        ?.call(page.id),
                                  ),
                              ],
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
        ),

        // 底部固定：新建一页 + 导出菜单
        Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: c.line)),
          ),
          child: Row(
            spacing: 6,
            children: [
              Expanded(
                child: UiBtn(
                  expand: true,
                  size: UiBtnSize.small,
                  tone: UiBtnTone.primary,
                  onTap: () => widget.callbacks.onAddPage?.call(
                    widget.state.activePage.layout,
                  ),
                  children: const [
                    UiGlyph(UiGlyphs.plus, size: 13),
                    Text('新建一页'),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                tooltip: '导出与导入工程包',
                onSelected: (v) {
                  switch (v) {
                    case 'png':
                      widget.callbacks.onExport?.call(
                        ComicExportFormat.singlePagePng,
                      );
                    case 'zip':
                      widget.callbacks.onExport?.call(
                        ComicExportFormat.allPagesZip,
                      );
                    case 'pkg':
                      widget.callbacks.onExport?.call(
                        ComicExportFormat.projectPackage,
                      );
                    case 'import':
                      widget.callbacks.onImportProjectPackage?.call();
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'png', child: Text('导出当前页 PNG')),
                  PopupMenuItem(value: 'zip', child: Text('导出整本 ZIP')),
                  PopupMenuDivider(),
                  PopupMenuItem(value: 'pkg', child: Text('导出工程包 (.zip)')),
                  PopupMenuItem(value: 'import', child: Text('导入工程包 (.zip)')),
                ],
                child: Container(
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: c.raised,
                    border: Border.all(color: c.line),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 4,
                    children: [
                      UiGlyph(ComicGlyphs.exportIcon, size: 13, color: c.ink),
                      Text('导出', style: UiText.sans(12, color: c.ink)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _promptRename({
    required String title,
    required String initial,
    required ValueChanged<String> onSubmit,
  }) async {
    final ctrl = TextEditingController(text: initial);
    final res = await showDialog<String>(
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
                    title,
                    style: UiText.sans(14, weight: FontWeight.w700, color: c.ink),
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
    ctrl.dispose();
    if (res != null && res.trim().isNotEmpty) {
      onSubmit(res.trim());
    }
  }
}

class _DrawerTabPill extends StatelessWidget {
  const _DrawerTabPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return UiPressable(
      onTap: selected ? null : onTap,
      builder: (context, hover) => Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? c.selectedSegment : null,
          borderRadius: BorderRadius.circular(4),
          boxShadow: selected && !c.dark
              ? const [
                  BoxShadow(
                    color: Color(0x18000000),
                    blurRadius: 2,
                    offset: Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: UiText.sans(
            11.5,
            weight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected || hover ? c.ink : c.muted,
            height: 1.0,
          ),
        ),
      ),
    );
  }
}

class _MiniCategoryChip extends StatelessWidget {
  const _MiniCategoryChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return UiPressable(
      onTap: onTap,
      builder: (context, hover) => Container(
        height: 24,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected
              ? c.accent.withValues(alpha: 0.14)
              : (hover ? c.hover : c.control),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: selected ? c.accent.withValues(alpha: 0.5) : Colors.transparent,
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          style: UiText.sans(
            11,
            weight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? c.accent : (hover ? c.ink : c.muted),
            height: 1.0,
          ),
        ),
      ),
    );
  }
}

class _TinyActionChip extends StatelessWidget {
  const _TinyActionChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return UiPressable(
      onTap: onTap,
      builder: (_, _) => Container(
        height: 20,
        padding: const EdgeInsets.symmetric(horizontal: 5),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? c.accent.withValues(alpha: 0.16) : c.control,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: selected ? c.accent : Colors.transparent,
          ),
        ),
        child: Text(
          label,
          style: UiText.sans(
            10.5,
            color: selected ? c.accent : c.ink,
            height: 1.0,
          ),
        ),
      ),
    );
  }
}

/// 单个贴纸透明棋盘格缩略图（支持点击插入 & 直接拖拽到画布落点）。
class _StickerGridTile extends StatelessWidget {
  const _StickerGridTile({
    required this.item,
    required this.decodedImage,
    required this.onTap,
    required this.onToggleFavorite,
  });

  final ComicStickerViewItem item;
  final ui.Image? decodedImage;
  final VoidCallback onTap;
  final VoidCallback onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final thumbCachePx = (96 * dpr).round().clamp(64, 256);
    final preview = _buildPreviewWidget(c, thumbCachePx);

    final tile = RepaintBoundary(
      child: Tooltip(
        message: '${item.nameZh}\n点击插入或拖到画布指定位置',
        waitDuration: const Duration(milliseconds: 350),
        child: UiPressable(
          onTap: onTap,
          builder: (context, hover) => Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: hover ? c.accent : c.line),
              color: c.card,
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CustomPaint(painter: _CheckerboardPainter(c)),
                      Padding(padding: const EdgeInsets.all(4), child: preview),
                      if (hover || item.isFavorite)
                        Positioned(
                          right: 2,
                          top: 2,
                          child: GenIb(
                            glyph: UiGlyphs.heart,
                            size: 18,
                            glyphSize: 10,
                            filled: item.isFavorite,
                            color: item.isFavorite ? c.fav : c.muted,
                            onTap: onToggleFavorite,
                          ),
                        ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 3,
                  ),
                  color: GenFormat.softBg(c),
                  child: Text(
                    item.nameZh,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: UiText.sans(10, color: c.muted, height: 1.1),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return Draggable<ComicStickerViewItem>(
      data: item,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: Material(
        color: Colors.transparent,
        child: Container(
          width: 72,
          height: 72,
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: c.raised.withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: c.evo, width: 1.5),
          ),
          child: preview,
        ),
      ),
      child: tile,
    );
  }

  Widget _buildPreviewWidget(UiColors c, int cacheWidthPx) {
    if (decodedImage != null) {
      return RawImage(
        image: decodedImage,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.low,
      );
    }
    if (item.isBuiltin) {
      if (item.isSvg) {
        return SvgPicture.asset(
          item.assetPath,
          fit: BoxFit.contain,
          placeholderBuilder: (_) => const SizedBox.shrink(),
        );
      }
      return Image.asset(
        item.assetPath,
        fit: BoxFit.contain,
        cacheWidth: cacheWidthPx,
        filterQuality: FilterQuality.low,
        errorBuilder: (_, _, _) => Center(
          child: UiGlyph(ComicGlyphs.sticker, size: 18, color: c.faint),
        ),
      );
    }
    final file = File(item.assetPath);
    if (item.isSvg) {
      return SvgPicture.file(
        file,
        fit: BoxFit.contain,
        placeholderBuilder: (_) => const SizedBox.shrink(),
      );
    }
    return Image.file(
      file,
      fit: BoxFit.contain,
      cacheWidth: cacheWidthPx,
      filterQuality: FilterQuality.low,
      errorBuilder: (_, _, _) => Center(
        child: UiGlyph(ComicGlyphs.sticker, size: 18, color: c.faint),
      ),
    );
  }
}

class _CheckerboardPainter extends CustomPainter {
  const _CheckerboardPainter(this.c);
  final UiColors c;

  @override
  void paint(Canvas canvas, Size size) {
    final light = c.dark ? const Color(0xFF232323) : const Color(0xFFF3F3F3);
    final dark = c.dark ? const Color(0xFF1A1A1A) : const Color(0xFFE3E3E3);
    canvas.drawRect(Offset.zero & size, Paint()..color = light);
    final p = Paint()..color = dark;
    const cell = 7.0;
    for (var y = 0.0, row = 0; y < size.height; y += cell, row++) {
      for (var x = 0.0, col = 0; x < size.width; x += cell, col++) {
        if ((row + col).isOdd) {
          canvas.drawRect(Rect.fromLTWH(x, y, cell, cell), p);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_CheckerboardPainter oldDelegate) => oldDelegate.c != c;
}

class _SinglePanelMiniPainter extends CustomPainter {
  const _SinglePanelMiniPainter({
    required this.panel,
    required this.pageSize,
    required this.colors,
  });

  final ComicPanel panel;
  final Size pageSize;
  final UiColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    if (panel.points.length < 3) return;
    final sx = (size.width - 4) / math.max(1.0, pageSize.width);
    final sy = (size.height - 4) / math.max(1.0, pageSize.height);
    final s = math.min(sx, sy);
    final ox = (size.width - pageSize.width * s) / 2.0;
    final oy = (size.height - pageSize.height * s) / 2.0;

    final path = Path()
      ..moveTo(ox + panel.points.first.dx * s, oy + panel.points.first.dy * s);
    for (var i = 1; i < panel.points.length; i++) {
      path.lineTo(ox + panel.points[i].dx * s, oy + panel.points[i].dy * s);
    }
    path.close();

    final accent = panel.type == ComicPanelType.overlay
        ? colors.amber
        : colors.accent;
    canvas.drawPath(path, Paint()..color = accent.withValues(alpha: 0.22));
    canvas.drawPath(
      path,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }

  @override
  bool shouldRepaint(_SinglePanelMiniPainter oldDelegate) =>
      oldDelegate.panel != panel ||
      oldDelegate.pageSize != pageSize ||
      oldDelegate.colors != colors;
}
