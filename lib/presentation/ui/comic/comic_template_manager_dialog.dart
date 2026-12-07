import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/comic/comic_templates.dart';
import '../../../data/models/comic/comic_models.dart';
import '../../widgets/common/studio_glass_surface.dart';
import '../gen/gen_format.dart';
import '../gen/gen_parts.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_text.dart';
import 'comic_page_painter.dart';
import 'comic_ui_contract.dart';

/// 通用「选择目标漫画页」弹窗（用于模板右键“替换已有某一页分镜”与“作为某一页叠层”）。
///
/// 当 [isReplaceWithOverflowWarning] 为 true 时，会醒目提示：
/// 按阅读顺序保留原有分镜图与完整生图参数，超出新模板格数的分镜自动转为当前页叠格，绝不丢图。
Future<String?> showComicTemplateTargetPageDialog(
  BuildContext context, {
  required List<ComicPage> pages,
  required String activePageId,
  required ComicTemplate template,
  required bool isReplaceWithOverflowWarning,
}) {
  if (pages.isEmpty) return Future.value(null);
  var selectedId = activePageId;
  if (!pages.any((p) => p.id == selectedId)) {
    selectedId = pages.first.id;
  }

  return showDialog<String>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.30),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final c = ctx.ui;
        final targetPage =
            pages.where((p) => p.id == selectedId).firstOrNull ?? pages.first;
        final overflowCount = math.max(
          0,
          targetPage.panels.length - template.panels.length,
        );
        const radius = BorderRadius.all(Radius.circular(12));

        return Center(
          child: Material(
            type: MaterialType.transparency,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: radius,
                boxShadow: [
                  BoxShadow(
                    color: GenFormat.shadow(c),
                    blurRadius: 26,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: StudioGlassSurface(
                borderRadius: radius,
                backdropBlur: true,
                useGradient: false,
                child: SizedBox(
                  width: 390,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 12,
                      children: [
                        Row(
                          spacing: 8,
                          children: [
                            Expanded(
                              child: Text(
                                isReplaceWithOverflowWarning
                                    ? '替换已有页面的分镜布局'
                                    : '将模板作为叠层叠加到指定页',
                                style: UiText.sans(
                                  14,
                                  weight: FontWeight.w700,
                                  color: c.ink,
                                ),
                              ),
                            ),
                            GenIb(
                              glyph: UiGlyphs.close,
                              size: 24,
                              onTap: () => Navigator.of(ctx).pop(),
                            ),
                          ],
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: isReplaceWithOverflowWarning
                                ? c.warnBg
                                : GenFormat.softBg(c),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: isReplaceWithOverflowWarning
                                  ? c.amber.withValues(alpha: 0.45)
                                  : c.line,
                            ),
                          ),
                          child: Text(
                            isReplaceWithOverflowWarning
                                ? '套用「${template.nameZh}（${template.panels.length} 格）」将按分镜阅读顺序自动保留原页已生成图片与生图参数。'
                                      '${overflowCount > 0 ? "\n该页当前有 ${targetPage.panels.length} 格，多出的 $overflowCount 格将自动转为该页叠格，绝不丢失任何图片和提示词。" : ""}'
                                : '不改动目标页原有分镜与图层，新建独立叠层「叠层 · ${template.nameZh}」并将模板全部 ${template.panels.length} 格以叠格形式叠加在上层。',
                            style: UiText.sans(
                              12,
                              color: isReplaceWithOverflowWarning
                                  ? c.warn
                                  : c.muted,
                              height: 1.45,
                            ),
                          ),
                        ),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 240),
                          child: ListView.separated(
                            shrinkWrap: true,
                            itemCount: pages.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 5),
                            itemBuilder: (_, idx) {
                              final p = pages[idx];
                              final selected = p.id == selectedId;
                              final pageNo = (idx + 1).toString().padLeft(
                                3,
                                '0',
                              );
                              return UiPressable(
                                onTap: () => setState(() => selectedId = p.id),
                                builder: (_, hover) => Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? GenFormat.selected(c)
                                        : (hover
                                              ? c.hover
                                              : GenFormat.softBg(c)),
                                    borderRadius: BorderRadius.circular(7),
                                    border: Border.all(
                                      color: selected ? c.accent : c.line,
                                    ),
                                  ),
                                  child: Row(
                                    spacing: 8,
                                    children: [
                                      UiRadio(value: selected),
                                      Text(
                                        pageNo,
                                        style: UiText.mono(
                                          11.5,
                                          weight: FontWeight.w700,
                                          color: selected ? c.accent : c.muted,
                                        ),
                                      ),
                                      Expanded(
                                        child: Text(
                                          p.title.trim().isNotEmpty
                                              ? p.title.trim()
                                              : '第 ${idx + 1} 页',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: UiText.sans(
                                            12.5,
                                            weight: selected
                                                ? FontWeight.w600
                                                : FontWeight.w400,
                                            color: c.ink,
                                          ),
                                        ),
                                      ),
                                      GenCount('${p.panels.length} 格'),
                                    ],
                                  ),
                                ),
                              );
                            },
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
                              onTap: () => Navigator.of(ctx).pop(selectedId),
                              children: [
                                Text(
                                  isReplaceWithOverflowWarning
                                      ? '确认替换分镜'
                                      : '确认叠加为叠层',
                                ),
                              ],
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
        );
      },
    ),
  );
}

/// 打开「分镜模板管理中心」大弹窗（100% 复刻 WOF 深浅色磨砂玻璃弹窗规范）。
Future<void> showComicTemplateManagerDialog(
  BuildContext context, {
  required ComicRightDrawerState state,
  required ComicRightDrawerCallbacks callbacks,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.36),
    builder: (ctx) => Center(
      child: Material(
        type: MaterialType.transparency,
        child: ComicTemplateManagerDialog(
          state: state,
          callbacks: callbacks,
          onClose: () => Navigator.of(ctx).pop(),
        ),
      ),
    ),
  );
}

/// 100% WOF 原生风「分镜模板管理中心」大弹窗：
/// - 统一管理全部 168+ 内置模板与用户自定义模板；
/// - 左侧 10 内置分类 + 自定义分类组 CRUD + 恢复默认分类；
/// - 顶部搜索 / 格数筛选 / 含叠层筛选 / RTL 镜像 & 格号 ①②③ 实时预览 / 导入导出 JSON；
/// - 支持 `Ctrl/Shift` 多选批量归类、同分类拖拽换位、右键任意模板（含默认模板）移分类/重命名/收藏/隐藏/覆写/删除。
class ComicTemplateManagerDialog extends StatefulWidget {
  const ComicTemplateManagerDialog({
    super.key,
    required this.state,
    required this.callbacks,
    this.onClose,
  });

  final ComicRightDrawerState state;
  final ComicRightDrawerCallbacks callbacks;
  final VoidCallback? onClose;

  @override
  State<ComicTemplateManagerDialog> createState() =>
      _ComicTemplateManagerDialogState();
}

class _ComicTemplateManagerDialogState
    extends State<ComicTemplateManagerDialog> {
  String _activeCategoryId = 'all'; // 'all' | 'favorites' | 'hidden' | catId
  final _searchCtrl = TextEditingController();
  String _query = '';
  int _panelCountFilter = 0; // 0: all, 1: 1-3, 2: 4-5, 3: 6+
  bool _onlyWithOverlay = false;
  late bool _mirrorRtl;
  bool _showNumbers = true;

  // 本地乐观状态镜像（保证弹窗内每次点击重命名/移动/收藏/隐藏立即刷新 UI，即便外部未重构弹窗！）
  late ComicTemplateOverrides _overrides;
  late List<ComicTemplate> _customTemplates;
  final Set<String> _selectedIds = {};
  String? _lastClickedId;

  @override
  void initState() {
    super.initState();
    _mirrorRtl = widget.state.mirrorTemplateForRtl;
    _overrides = widget.state.templateOverrides;
    _customTemplates = List<ComicTemplate>.from(widget.state.customTemplates);
  }

  @override
  void didUpdateWidget(ComicTemplateManagerDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state.templateOverrides != widget.state.templateOverrides) {
      _overrides = widget.state.templateOverrides;
    }
    if (oldWidget.state.customTemplates != widget.state.customTemplates) {
      _customTemplates = List<ComicTemplate>.from(widget.state.customTemplates);
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<ComicTemplate> get _allTemplates {
    final builtins = widget.state.templates.isNotEmpty
        ? widget.state.templates
        : builtinComicTemplates;
    return [..._customTemplates, ...builtins];
  }

  List<ComicResolvedTemplateCategory> get _categories {
    if (widget.state.resolvedCategories.isNotEmpty &&
        _overrides.customCategories.length ==
            widget.state.templateOverrides.customCategories.length) {
      return widget.state.resolvedCategories;
    }
    final list = <ComicResolvedTemplateCategory>[
      for (var i = 0; i < ComicTemplateCategory.values.length; i++)
        ComicResolvedTemplateCategory(
          id: ComicTemplateCategory.values[i].id,
          labelZh: ComicTemplateCategory.values[i].labelZh,
          labelEn: ComicTemplateCategory.values[i].labelEn,
          isCustomCategory: false,
          builtinCategory: ComicTemplateCategory.values[i],
          order: i,
        ),
      for (final c in _overrides.customCategories)
        ComicResolvedTemplateCategory(
          id: c.id,
          labelZh: c.name,
          labelEn: c.name,
          isCustomCategory: true,
          order: 100 + c.order,
        ),
    ];
    return list;
  }

  String _effectiveCategoryId(ComicTemplate tpl) {
    final over = _overrides.categoryOverrides[tpl.id];
    if (over != null && over.isNotEmpty) return over;
    return tpl.category.id;
  }

  String _effectiveName(ComicTemplate tpl) {
    final over = _overrides.nameOverrides[tpl.id];
    if (over != null && over.trim().isNotEmpty) return over.trim();
    return tpl.nameZh;
  }

  bool _isFavorite(String id) => _overrides.favoriteIds.contains(id);
  bool _isHidden(String id) => _overrides.hiddenIds.contains(id);

  List<ComicTemplate> _templatesForCurrentCategory() {
    final all = _allTemplates;
    final List<ComicTemplate> base;
    if (_activeCategoryId == 'hidden') {
      base = all.where((t) => _isHidden(t.id)).toList();
    } else if (_activeCategoryId == 'favorites') {
      base = all
          .where((t) => !_isHidden(t.id) && _isFavorite(t.id))
          .toList();
    } else if (_activeCategoryId == 'all') {
      base = all.where((t) => !_isHidden(t.id)).toList();
    } else {
      base = all
          .where(
            (t) =>
                !_isHidden(t.id) && _effectiveCategoryId(t) == _activeCategoryId,
          )
          .toList();
    }

    // 应用分类内自定义顺序
    final customOrder = _overrides.orderByCategory[_activeCategoryId];
    if (customOrder != null && customOrder.isNotEmpty) {
      final pos = {for (var i = 0; i < customOrder.length; i++) customOrder[i]: i};
      base.sort((a, b) {
        final pa = pos[a.id];
        final pb = pos[b.id];
        if (pa != null && pb != null) return pa.compareTo(pb);
        if (pa != null) return -1;
        if (pb != null) return 1;
        return 0;
      });
    }

    // 搜索 + 格数 + 含叠层过滤
    final q = _query.trim().toLowerCase();
    return base.where((t) {
      if (_onlyWithOverlay && !t.hasOverlayLayer) return false;
      final n = t.panels.length;
      if (_panelCountFilter == 1 && (n < 1 || n > 3)) return false;
      if (_panelCountFilter == 2 && (n < 4 || n > 5)) return false;
      if (_panelCountFilter == 3 && n < 6) return false;
      if (q.isEmpty) return true;
      final name = _effectiveName(t).toLowerCase();
      return name.contains(q) ||
          t.nameEn.toLowerCase().contains(q) ||
          t.descriptionZh.toLowerCase().contains(q) ||
          t.tags.any((tag) => tag.toLowerCase().contains(q));
    }).toList();
  }

  int _countForCategory(String catId) {
    final all = _allTemplates;
    if (catId == 'all') return all.where((t) => !_isHidden(t.id)).length;
    if (catId == 'favorites') {
      return all.where((t) => !_isHidden(t.id) && _isFavorite(t.id)).length;
    }
    if (catId == 'hidden') return all.where((t) => _isHidden(t.id)).length;
    return all
        .where((t) => !_isHidden(t.id) && _effectiveCategoryId(t) == catId)
        .length;
  }

  void _handleCardTap(ComicTemplate tpl, List<ComicTemplate> currentList) {
    final keys = HardwareKeyboard.instance;
    final isCtrl = keys.isControlPressed || keys.isMetaPressed;
    final isShift = keys.isShiftPressed;

    if (isShift && _lastClickedId != null) {
      final a = currentList.indexWhere((t) => t.id == _lastClickedId);
      final b = currentList.indexWhere((t) => t.id == tpl.id);
      if (a >= 0 && b >= 0) {
        final start = math.min(a, b);
        final end = math.max(a, b);
        setState(() {
          for (var i = start; i <= end; i++) {
            _selectedIds.add(currentList[i].id);
          }
        });
        return;
      }
    }

    if (isCtrl || _selectedIds.isNotEmpty) {
      setState(() {
        if (_selectedIds.contains(tpl.id)) {
          _selectedIds.remove(tpl.id);
        } else {
          _selectedIds.add(tpl.id);
        }
        _lastClickedId = tpl.id;
      });
      return;
    }

    // 普通单击：记住焦点（方便 Shift 范围选）
    setState(() {
      _selectedIds
        ..clear()
        ..add(tpl.id);
      _lastClickedId = tpl.id;
    });
  }

  void _moveTemplates(List<String> ids, String targetCatId) {
    if (ids.isEmpty) return;
    widget.callbacks.onMoveTemplatesToCategory?.call(ids, targetCatId);
    final nextMap = Map<String, String>.from(_overrides.categoryOverrides);
    for (final id in ids) {
      nextMap[id] = targetCatId;
    }
    setState(() {
      _overrides = _overrides.copyWith(categoryOverrides: nextMap);
      _selectedIds.clear();
    });
  }

  void _toggleFavorite(String id) {
    widget.callbacks.onToggleTemplateFavorite?.call(id);
    final next = Set<String>.from(_overrides.favoriteIds);
    if (!next.add(id)) next.remove(id);
    setState(() => _overrides = _overrides.copyWith(favoriteIds: next));
  }

  void _toggleHidden(String id) {
    widget.callbacks.onToggleTemplateHidden?.call(id);
    final next = Set<String>.from(_overrides.hiddenIds);
    if (!next.add(id)) next.remove(id);
    setState(() => _overrides = _overrides.copyWith(hiddenIds: next));
  }

  void _renameTemplate(ComicTemplate tpl, String newName) {
    widget.callbacks.onRenameTemplate?.call(tpl.id, newName);
    final nextMap = Map<String, String>.from(_overrides.nameOverrides);
    nextMap[tpl.id] = newName;
    setState(() => _overrides = _overrides.copyWith(nameOverrides: nextMap));
  }

  void _reorderInCategory(List<ComicTemplate> visible, int oldIdx, int newIdx) {
    if (oldIdx == newIdx ||
        oldIdx < 0 ||
        newIdx < 0 ||
        oldIdx >= visible.length ||
        newIdx >= visible.length) {
      return;
    }
    widget.callbacks.onReorderTemplatesInCategory?.call(
      _activeCategoryId,
      oldIdx,
      newIdx,
    );
    final ids = [for (final t in visible) t.id];
    final moved = ids.removeAt(oldIdx);
    ids.insert(newIdx, moved);
    final nextOrders = Map<String, List<String>>.from(
      _overrides.orderByCategory,
    );
    nextOrders[_activeCategoryId] = ids;
    setState(() => _overrides = _overrides.copyWith(orderByCategory: nextOrders));
  }

  Future<void> _showCardContextMenu(
    BuildContext context,
    ComicTemplate tpl,
    Offset globalPos,
  ) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final chosen = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        globalPos & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        const PopupMenuItem(value: 'new_page', child: Text('新增空白页作为新页')),
        const PopupMenuItem(
          value: 'replace_page',
          child: Text('替换已有某一页的分镜…'),
        ),
        const PopupMenuItem(
          value: 'overlay_layer',
          child: Text('作为某一页分镜的叠层…'),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem(value: 'move_cat', child: Text('移动到其他分类…')),
        const PopupMenuItem(value: 'rename', child: Text('重命名模板…')),
        PopupMenuItem(
          value: 'favorite',
          child: Text(_isFavorite(tpl.id) ? '取消收藏' : '加入收藏'),
        ),
        PopupMenuItem(
          value: 'hide',
          child: Text(_isHidden(tpl.id) ? '取消隐藏' : '隐藏此模板'),
        ),
        const PopupMenuDivider(),
        if (tpl.custom) ...[
          const PopupMenuItem(
            value: 'overwrite',
            child: Text('用当前画布布局覆写更新'),
          ),
          const PopupMenuItem(value: 'delete', child: Text('删除自定义模板')),
        ],
        const PopupMenuItem(value: 'export', child: Text('导出此模板 JSON')),
      ],
    );
    if (!context.mounted || chosen == null) return;

    switch (chosen) {
      case 'new_page':
        widget.callbacks.onAddPageFromTemplate?.call(tpl);
      case 'replace_page':
        final pageId = await showComicTemplateTargetPageDialog(
          context,
          pages: widget.state.project.pages,
          activePageId: widget.state.activePage.id,
          template: tpl,
          isReplaceWithOverflowWarning: true,
        );
        if (pageId != null) {
          widget.callbacks.onReplacePageWithTemplate?.call(pageId, tpl);
        }
      case 'overlay_layer':
        final pageId = await showComicTemplateTargetPageDialog(
          context,
          pages: widget.state.project.pages,
          activePageId: widget.state.activePage.id,
          template: tpl,
          isReplaceWithOverflowWarning: false,
        );
        if (pageId != null) {
          widget.callbacks.onAddTemplateAsOverlayLayer?.call(pageId, tpl);
        }
      case 'move_cat':
        final catId = await _pickCategoryDialog(context);
        if (catId != null) _moveTemplates([tpl.id], catId);
      case 'rename':
        final next = await _promptInputDialog(
          context,
          title: '重命名分镜模板',
          initial: _effectiveName(tpl),
        );
        if (next != null) _renameTemplate(tpl, next);
      case 'favorite':
        _toggleFavorite(tpl.id);
      case 'hide':
        _toggleHidden(tpl.id);
      case 'overwrite':
        widget.callbacks.onOverwriteCustomTemplateFromActivePage?.call(tpl.id);
      case 'delete':
        widget.callbacks.onDeleteCustomTemplate?.call(tpl.id);
        setState(() {
          _customTemplates.removeWhere((t) => t.id == tpl.id);
          _selectedIds.remove(tpl.id);
        });
      case 'export':
        widget.callbacks.onExportTemplatesBundle?.call([tpl.id]);
    }
  }

  Future<String?> _pickCategoryDialog(BuildContext context) async {
    final cats = _categories;
    return showDialog<String>(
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
              padding: const EdgeInsets.all(14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  Text(
                    '选择目标分类',
                    style: UiText.sans(
                      13.5,
                      weight: FontWeight.w700,
                      color: c.ink,
                    ),
                  ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 320),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: cats.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 4),
                      itemBuilder: (_, idx) {
                        final cat = cats[idx];
                        return UiPressable(
                          onTap: () => Navigator.of(ctx).pop(cat.id),
                          builder: (_, hover) => Container(
                            height: 32,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            alignment: Alignment.centerLeft,
                            decoration: BoxDecoration(
                              color: hover ? c.hover : GenFormat.softBg(c),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: c.line),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    cat.labelZh,
                                    style: UiText.sans(12.5, color: c.ink),
                                  ),
                                ),
                                if (cat.isCustomCategory)
                                  const UiMini('自定义', tone: UiMiniTone.accent),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<String?> _promptInputDialog(
    BuildContext context, {
    required String title,
    required String initial,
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
    if (res == null || res.trim().isEmpty) return null;
    return res.trim();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final media = MediaQuery.sizeOf(context);
    final modalW = math.min(980.0, media.width - 48.0).clamp(640.0, 980.0);
    final modalH = math.min(680.0, media.height - 48.0).clamp(480.0, 680.0);
    final visible = _templatesForCurrentCategory();
    final cats = _categories;
    final cols = modalW >= 880 ? 4 : 3;
    const radius = BorderRadius.all(Radius.circular(14));

    return DecoratedBox(
      key: const Key('comic-template-manager-dialog'),
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: GenFormat.shadow(c),
            blurRadius: 34,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: StudioGlassSurface(
        borderRadius: radius,
        backdropBlur: true,
        useGradient: false,
        child: SizedBox(
          width: modalW,
          height: modalH,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 顶部标题与操作栏
              Container(
                height: 48,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: c.line)),
                ),
                child: Row(
                  spacing: 8,
                  children: [
                    Text(
                      '分镜模板管理中心',
                      style: UiText.sans(
                        15,
                        weight: FontWeight.w700,
                        color: c.ink,
                      ),
                    ),
                    GenCount('${_allTemplates.length} 套'),
                    const Spacer(),
                    UiPressable(
                      onTap: () {
                        setState(() => _mirrorRtl = !_mirrorRtl);
                        widget.callbacks.onToggleMirrorRtl?.call(_mirrorRtl);
                      },
                      builder: (_, _) => Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 5,
                        children: [
                          UiSwitch(value: _mirrorRtl),
                          Text('RTL 镜像', style: UiText.sans(12, color: c.ink)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    UiPressable(
                      onTap: () => setState(() => _showNumbers = !_showNumbers),
                      builder: (_, _) => Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 5,
                        children: [
                          UiSwitch(value: _showNumbers),
                          Text('格号 ①②③', style: UiText.sans(12, color: c.ink)),
                        ],
                      ),
                    ),
                    const UiVSep(),
                    if (widget.callbacks.onImportTemplatesBundle != null)
                      UiBtn(
                        size: UiBtnSize.small,
                        onTap: widget.callbacks.onImportTemplatesBundle,
                        children: const [
                          UiGlyph(UiGlyphs.upload, size: 12),
                          Text('导入 JSON'),
                        ],
                      ),
                    if (widget.callbacks.onExportTemplatesBundle != null)
                      UiBtn(
                        size: UiBtnSize.small,
                        onTap: () => widget.callbacks.onExportTemplatesBundle!(
                          _selectedIds.isNotEmpty
                              ? _selectedIds.toList()
                              : visible.map((t) => t.id).toList(),
                        ),
                        children: const [
                          UiGlyph(UiGlyphs.download, size: 12),
                          Text('导出 JSON'),
                        ],
                      ),
                    GenIb(
                      glyph: UiGlyphs.close,
                      size: 28,
                      onTap: widget.onClose,
                    ),
                  ],
                ),
              ),

              // 主体：左分类树 + 右侧筛选与网格
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 左侧分类边栏
                    Container(
                      width: 204,
                      decoration: BoxDecoration(
                        border: Border(right: BorderSide(color: c.line)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: ListView(
                              padding: const EdgeInsets.all(8),
                              children: [
                                _SidebarCatItem(
                                  label: '全部模板',
                                  count: _countForCategory('all'),
                                  selected: _activeCategoryId == 'all',
                                  onTap: () => setState(() {
                                    _activeCategoryId = 'all';
                                    _selectedIds.clear();
                                  }),
                                ),
                                _SidebarCatItem(
                                  label: '我的收藏',
                                  count: _countForCategory('favorites'),
                                  selected: _activeCategoryId == 'favorites',
                                  onTap: () => setState(() {
                                    _activeCategoryId = 'favorites';
                                    _selectedIds.clear();
                                  }),
                                ),
                                _SidebarCatItem(
                                  label: '已隐藏',
                                  count: _countForCategory('hidden'),
                                  selected: _activeCategoryId == 'hidden',
                                  onTap: () => setState(() {
                                    _activeCategoryId = 'hidden';
                                    _selectedIds.clear();
                                  }),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                  ),
                                  child: Container(height: 1, color: c.line),
                                ),
                                for (final cat in cats)
                                  _SidebarCatItem(
                                    label: cat.labelZh,
                                    count: _countForCategory(cat.id),
                                    selected: _activeCategoryId == cat.id,
                                    isCustom: cat.isCustomCategory,
                                    onTap: () => setState(() {
                                      _activeCategoryId = cat.id;
                                      _selectedIds.clear();
                                    }),
                                    onRename: cat.isCustomCategory
                                        ? () async {
                                            final next =
                                                await _promptInputDialog(
                                                  context,
                                                  title: '重命名自定义分类',
                                                  initial: cat.labelZh,
                                                );
                                            if (next == null) return;
                                            widget
                                                .callbacks
                                                .onRenameCustomTemplateCategory
                                                ?.call(cat.id, next);
                                            setState(() {
                                              _overrides = _overrides.copyWith(
                                                customCategories: [
                                                  for (final item
                                                      in _overrides
                                                          .customCategories)
                                                    item.id == cat.id
                                                        ? item.copyWith(
                                                            name: next,
                                                          )
                                                        : item,
                                                ],
                                              );
                                            });
                                          }
                                        : null,
                                    onDelete: cat.isCustomCategory
                                        ? () {
                                            widget
                                                .callbacks
                                                .onDeleteCustomTemplateCategory
                                                ?.call(cat.id);
                                            setState(() {
                                              _overrides = _overrides.copyWith(
                                                customCategories: _overrides
                                                    .customCategories
                                                    .where(
                                                      (x) => x.id != cat.id,
                                                    )
                                                    .toList(),
                                              );
                                              if (_activeCategoryId == cat.id) {
                                                _activeCategoryId = 'all';
                                              }
                                            });
                                          }
                                        : null,
                                  ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              border: Border(top: BorderSide(color: c.line)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: 6,
                              children: [
                                UiBtn(
                                  expand: true,
                                  size: UiBtnSize.small,
                                  onTap: () async {
                                    final name = await _promptInputDialog(
                                      context,
                                      title: '新建模板分类组',
                                      initial: '我的精选分镜',
                                    );
                                    if (name == null) return;
                                    widget
                                        .callbacks
                                        .onCreateCustomTemplateCategory
                                        ?.call(name);
                                    final newId =
                                        'cat_${DateTime.now().millisecondsSinceEpoch}';
                                    setState(() {
                                      _overrides = _overrides.copyWith(
                                        customCategories: [
                                          ..._overrides.customCategories,
                                          ComicCustomCategory(
                                            id: newId,
                                            name: name,
                                            order: _overrides
                                                .customCategories
                                                .length,
                                          ),
                                        ],
                                      );
                                    });
                                  },
                                  children: const [
                                    UiGlyph(UiGlyphs.plus, size: 12),
                                    Text('新建分类'),
                                  ],
                                ),
                                UiBtn(
                                  expand: true,
                                  size: UiBtnSize.small,
                                  tone: UiBtnTone.ghost,
                                  onTap: () {
                                    widget
                                        .callbacks
                                        .onResetTemplateCatalogOverrides
                                        ?.call();
                                    setState(() {
                                      _overrides = ComicTemplateOverrides.empty;
                                      _activeCategoryId = 'all';
                                    });
                                  },
                                  children: const [
                                    UiGlyph(UiGlyphs.refresh, size: 12),
                                    Text('恢复默认分类'),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    // 右侧过滤条 + 模板网格 + 底部批量操作条
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // 过滤工具行
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                            child: Row(
                              spacing: 8,
                              children: [
                                Expanded(
                                  child: Container(
                                    height: 30,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: GenFormat.promptBg(c),
                                      borderRadius: BorderRadius.circular(7),
                                      border: Border.all(color: c.line),
                                    ),
                                    child: Row(
                                      spacing: 6,
                                      children: [
                                        UiGlyph(
                                          UiGlyphs.search,
                                          size: 13.5,
                                          color: c.faint,
                                        ),
                                        Expanded(
                                          child: TextField(
                                            controller: _searchCtrl,
                                            style: UiText.sans(
                                              12.5,
                                              color: c.ink,
                                            ),
                                            decoration: uiBareDecoration(
                                              hintText:
                                                  '搜索模板名 / 场景 / 本子 / 条漫 / 叠层…',
                                              hintStyle: UiText.sans(
                                                12,
                                                color: c.faint,
                                              ),
                                            ),
                                            onChanged: (v) =>
                                                setState(() => _query = v),
                                          ),
                                        ),
                                        if (_query.isNotEmpty)
                                          GenIb(
                                            glyph: UiGlyphs.close,
                                            size: 18,
                                            glyphSize: 11,
                                            onTap: () {
                                              _searchCtrl.clear();
                                              setState(() => _query = '');
                                            },
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                                UiSeg<int>(
                                  values: const [0, 1, 2, 3],
                                  selected: _panelCountFilter,
                                  labelOf: (v) => switch (v) {
                                    1 => '1-3格',
                                    2 => '4-5格',
                                    3 => '6+格',
                                    _ => '全部格数',
                                  },
                                  onChanged: (v) =>
                                      setState(() => _panelCountFilter = v),
                                ),
                                UiFilterChip(
                                  label: '含叠层',
                                  selected: _onlyWithOverlay,
                                  onTap: () => setState(
                                    () => _onlyWithOverlay = !_onlyWithOverlay,
                                  ),
                                ),
                              ],
                            ),
                          ),

                          // 模板网格（支持 Ctrl/Shift 多选 + 拖拽换位 + 右键全功能菜单）
                          Expanded(
                            child: visible.isEmpty
                                ? Center(
                                    child: Text(
                                      '当前筛选条件下没有模板',
                                      style: UiText.sans(13, color: c.faint),
                                    ),
                                  )
                                : GridView.builder(
                                    padding: const EdgeInsets.fromLTRB(
                                      12,
                                      2,
                                      12,
                                      12,
                                    ),
                                    gridDelegate:
                                        SliverGridDelegateWithFixedCrossAxisCount(
                                          crossAxisCount: cols,
                                          crossAxisSpacing: 10,
                                          mainAxisSpacing: 10,
                                          childAspectRatio: 0.74,
                                        ),
                                    itemCount: visible.length,
                                    itemBuilder: (ctx, idx) {
                                      final tpl = visible[idx];
                                      final selected = _selectedIds.contains(
                                        tpl.id,
                                      );
                                      final fav = _isFavorite(tpl.id);
                                      final hidden = _isHidden(tpl.id);
                                      final displayName = _effectiveName(tpl);

                                      final card = GestureDetector(
                                        onSecondaryTapDown: (d) =>
                                            _showCardContextMenu(
                                              context,
                                              tpl,
                                              d.globalPosition,
                                            ),
                                        onDoubleTap: () {
                                          widget.callbacks.onApplyTemplate
                                              ?.call(tpl);
                                          widget.onClose?.call();
                                        },
                                        child: UiPressable(
                                          onTap: () =>
                                              _handleCardTap(tpl, visible),
                                          builder: (_, hover) => Container(
                                            decoration: BoxDecoration(
                                              color: selected
                                                  ? GenFormat.selected(c)
                                                  : (hover
                                                        ? c.hover
                                                        : GenFormat.softBg(c)),
                                              borderRadius:
                                                  BorderRadius.circular(9),
                                              border: Border.all(
                                                color: selected
                                                    ? c.brand
                                                    : (hover
                                                          ? c.accent
                                                          : c.line),
                                                width: selected ? 1.8 : 1.0,
                                              ),
                                            ),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                Expanded(
                                                  child: Stack(
                                                    children: [
                                                      Positioned.fill(
                                                        child: Padding(
                                                          padding:
                                                              const EdgeInsets.all(
                                                                4,
                                                              ),
                                                          child: RepaintBoundary(
                                                            child: CustomPaint(
                                                              painter:
                                                                  ComicTemplateThumbPainter(
                                                                    template:
                                                                        tpl,
                                                                    colors: c,
                                                                    mirrorRtl:
                                                                        _mirrorRtl,
                                                                    showPanelNumbers:
                                                                        _showNumbers,
                                                                  ),
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                      Positioned(
                                                        left: 5,
                                                        top: 5,
                                                        child: Row(
                                                          spacing: 3,
                                                          children: [
                                                            if (tpl
                                                                .hasOverlayLayer)
                                                              const UiMini(
                                                                '叠层',
                                                                tone: UiMiniTone
                                                                    .warn,
                                                              ),
                                                            if (tpl.custom)
                                                              const UiMini(
                                                                '自定义',
                                                                tone: UiMiniTone
                                                                    .accent,
                                                              ),
                                                            if (hidden)
                                                              const UiMini(
                                                                '已隐藏',
                                                                tone: UiMiniTone
                                                                    .error,
                                                              ),
                                                          ],
                                                        ),
                                                      ),
                                                      Positioned(
                                                        right: 4,
                                                        top: 4,
                                                        child: GenIb(
                                                          glyph: UiGlyphs.star,
                                                          size: 20,
                                                          glyphSize: 11,
                                                          filled: fav,
                                                          color: fav
                                                              ? c.star
                                                              : c.faint,
                                                          tooltip: fav
                                                              ? '取消收藏'
                                                              : '收藏模板',
                                                          onTap: () =>
                                                              _toggleFavorite(
                                                                tpl.id,
                                                              ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                Container(
                                                  padding:
                                                      const EdgeInsets.fromLTRB(
                                                        7,
                                                        4,
                                                        7,
                                                        6,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    border: Border(
                                                      top: BorderSide(
                                                        color: c.line
                                                            .withValues(
                                                              alpha: 0.6,
                                                            ),
                                                      ),
                                                    ),
                                                  ),
                                                  child: Row(
                                                    spacing: 4,
                                                    children: [
                                                      Expanded(
                                                        child: Text(
                                                          displayName,
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: UiText.sans(
                                                            11.5,
                                                            weight: selected
                                                                ? FontWeight
                                                                      .w600
                                                                : FontWeight
                                                                      .w500,
                                                            color: c.ink,
                                                            height: 1.15,
                                                          ),
                                                        ),
                                                      ),
                                                      Text(
                                                        '${tpl.panels.length}格',
                                                        style: UiText.mono(
                                                          10,
                                                          color: c.muted,
                                                          height: 1.1,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      );

                                      // 支持同分类内长按拖拽换位
                                      return DragTarget<int>(
                                        onWillAcceptWithDetails: (d) =>
                                            d.data != idx,
                                        onAcceptWithDetails: (d) =>
                                            _reorderInCategory(
                                              visible,
                                              d.data,
                                              idx,
                                            ),
                                        builder: (_, cand, _) => DecoratedBox(
                                          decoration: cand.isNotEmpty
                                              ? BoxDecoration(
                                                  border: Border.all(
                                                    color: c.brand,
                                                    width: 2,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(10),
                                                )
                                              : const BoxDecoration(),
                                          child: LongPressDraggable<int>(
                                            data: idx,
                                            delay: const Duration(
                                              milliseconds: 200,
                                            ),
                                            feedback: Material(
                                              color: Colors.transparent,
                                              child: Opacity(
                                                opacity: 0.85,
                                                child: SizedBox(
                                                  width: 140,
                                                  height: 185,
                                                  child: card,
                                                ),
                                              ),
                                            ),
                                            child: card,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                          ),

                          // 底部批量操作 / 使用提示条
                          Container(
                            height: 44,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              color: c.panel.withValues(alpha: 0.6),
                              border: Border(top: BorderSide(color: c.line)),
                            ),
                            child: _selectedIds.isEmpty
                                ? Row(
                                    children: [
                                      Text(
                                        '提示：右键任意模板（含默认模板）可移动分类/重命名/替换页/作叠层；长按拖拽换位；Ctrl/Shift 多选批量归类',
                                        style: UiText.sans(11.5, color: c.muted),
                                      ),
                                    ],
                                  )
                                : Row(
                                    spacing: 8,
                                    children: [
                                      Text(
                                        '已选 ${_selectedIds.length} 套模板',
                                        style: UiText.sans(
                                          12.5,
                                          weight: FontWeight.w600,
                                          color: c.accent,
                                        ),
                                      ),
                                      UiBtn(
                                        size: UiBtnSize.small,
                                        tone: UiBtnTone.primary,
                                        onTap: () async {
                                          final catId =
                                              await _pickCategoryDialog(
                                                context,
                                              );
                                          if (catId != null) {
                                            _moveTemplates(
                                              _selectedIds.toList(),
                                              catId,
                                            );
                                          }
                                        },
                                        children: const [Text('批量移动到分类…')],
                                      ),
                                      if (widget
                                              .callbacks
                                              .onExportTemplatesBundle !=
                                          null)
                                        UiBtn(
                                          size: UiBtnSize.small,
                                          onTap: () => widget
                                              .callbacks
                                              .onExportTemplatesBundle!(
                                            _selectedIds.toList(),
                                          ),
                                          children: const [Text('导出选中 JSON')],
                                        ),
                                      const Spacer(),
                                      UiBtn(
                                        size: UiBtnSize.small,
                                        tone: UiBtnTone.ghost,
                                        onTap: () =>
                                            setState(_selectedIds.clear),
                                        children: const [Text('取消选择')],
                                      ),
                                    ],
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SidebarCatItem extends StatelessWidget {
  const _SidebarCatItem({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
    this.isCustom = false,
    this.onRename,
    this.onDelete,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;
  final bool isCustom;
  final VoidCallback? onRename;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: UiPressable(
        onTap: onTap,
        builder: (_, hover) => Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: selected
                ? GenFormat.selected(c)
                : (hover ? c.hover : Colors.transparent),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            spacing: 5,
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(
                    12,
                    weight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected ? c.ink : c.muted,
                  ),
                ),
              ),
              if (isCustom && hover && onRename != null)
                GenIb(
                  glyph: UiGlyphs.pencil,
                  size: 18,
                  glyphSize: 10,
                  onTap: onRename,
                ),
              if (isCustom && hover && onDelete != null)
                GenIb(
                  glyph: UiGlyphs.trash,
                  size: 18,
                  glyphSize: 10,
                  color: c.error,
                  onTap: onDelete,
                ),
              Text(
                '$count',
                style: UiText.mono(
                  10.5,
                  color: selected ? c.accent : c.faint,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
