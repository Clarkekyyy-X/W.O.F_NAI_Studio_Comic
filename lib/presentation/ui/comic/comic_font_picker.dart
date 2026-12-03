import 'package:flutter/material.dart';

import '../../../data/services/comic/comic_font_repository.dart';
import '../../widgets/common/studio_glass_surface.dart';
import '../gen/gen_format.dart';
import '../gen/gen_parts.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_text.dart';
import 'comic_horizontal_scroller.dart';

/// 打开 WOF 磨砂玻璃分组搜索字体选择弹窗（覆盖 WOF 原生 / 仿 Claude / 日漫对白 /
/// R18 本子拟声 / 中韩现代 / 系统字体 / 自定义导入 `.ttf/.otf`）。
Future<ComicFontOption?> showComicFontPickerDialog(
  BuildContext context, {
  required List<ComicFontOption> fonts,
  required String currentFamily,
  VoidCallback? onImportFont,
  VoidCallback? onOpenCustomFontsFolder,
  VoidCallback? onRefreshFonts,
  ValueChanged<ComicFontOption>? onDeleteCustomFont,
}) {
  return showDialog<ComicFontOption>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.28),
    builder: (ctx) => Center(
      child: Material(
        type: MaterialType.transparency,
        child: _ComicFontPickerDialog(
          fonts: fonts,
          currentFamily: currentFamily,
          onImportFont: onImportFont,
          onOpenCustomFontsFolder: onOpenCustomFontsFolder,
          onRefreshFonts: onRefreshFonts,
          onDeleteCustomFont: onDeleteCustomFont,
        ),
      ),
    ),
  );
}

class _ComicFontPickerDialog extends StatefulWidget {
  const _ComicFontPickerDialog({
    required this.fonts,
    required this.currentFamily,
    this.onImportFont,
    this.onOpenCustomFontsFolder,
    this.onRefreshFonts,
    this.onDeleteCustomFont,
  });

  final List<ComicFontOption> fonts;
  final String currentFamily;
  final VoidCallback? onImportFont;
  final VoidCallback? onOpenCustomFontsFolder;
  final VoidCallback? onRefreshFonts;
  final ValueChanged<ComicFontOption>? onDeleteCustomFont;

  @override
  State<_ComicFontPickerDialog> createState() => _ComicFontPickerDialogState();
}

class _ComicFontPickerDialogState extends State<_ComicFontPickerDialog> {
  ComicFontGroup? _selectedGroup;
  final _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    const radius = BorderRadius.all(Radius.circular(12));

    final filtered = widget.fonts.where((f) {
      if (_selectedGroup != null && f.group != _selectedGroup) return false;
      return f.matchesQuery(_query);
    }).toList();

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: GenFormat.shadow(c),
            blurRadius: 28,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: StudioGlassSurface(
        borderRadius: radius,
        backdropBlur: true,
        useGradient: false,
        child: SizedBox(
          width: 488,
          height: 520,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 顶部标题栏
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 10, 10),
                child: Row(
                  spacing: 6,
                  children: [
                    Text(
                      '漫画字体库',
                      style: UiText.sans(
                        14,
                        weight: FontWeight.w700,
                        color: c.ink,
                      ),
                    ),
                    GenCount('${widget.fonts.length}'),
                    const Spacer(),
                    if (widget.onRefreshFonts != null)
                      GenIb(
                        glyph: UiGlyphs.refresh,
                        size: 26,
                        glyphSize: 13.5,
                        tooltip: '刷新自定义字体目录',
                        onTap: widget.onRefreshFonts,
                      ),
                    if (widget.onImportFont != null)
                      UiBtn(
                        size: UiBtnSize.small,
                        onTap: widget.onImportFont,
                        children: const [
                          UiGlyph(UiGlyphs.plus, size: 12),
                          Text('导入字体'),
                        ],
                      ),
                    if (widget.onOpenCustomFontsFolder != null)
                      GenIb(
                        glyph: UiGlyphs.folder,
                        size: 26,
                        glyphSize: 13.5,
                        bordered: true,
                        tooltip: '打开自定义字体文件夹 (user-data/comic_fonts)',
                        onTap: widget.onOpenCustomFontsFolder,
                      ),
                    GenIb(
                      glyph: UiGlyphs.close,
                      size: 26,
                      glyphSize: 13.5,
                      onTap: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),

              // 搜索框
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                child: Container(
                  height: 30,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: GenFormat.promptBg(c),
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: c.line),
                  ),
                  child: Row(
                    spacing: 7,
                    children: [
                      UiGlyph(UiGlyphs.search, size: 13.5, color: c.faint),
                      Expanded(
                        child: TextField(
                          controller: _searchCtrl,
                          autofocus: true,
                          style: UiText.sans(12.5, color: c.ink),
                          decoration: uiBareDecoration(
                            hintText: '搜索字体名 / 日漫 / 拟声词 / Claude / 系统字体…',
                            hintStyle: UiText.sans(12, color: c.faint),
                          ),
                          onChanged: (v) => setState(() => _query = v),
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

              // 分组胶囊横滚条
              SizedBox(
                height: 32,
                child: ComicHorizontalScroller.list(
                  key: const Key('comic-font-group-scroller'),
                  fadeColor: c.raised,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  children: [
                    _GroupPill(
                      label: '全部',
                      selected: _selectedGroup == null,
                      onTap: () => setState(() => _selectedGroup = null),
                    ),
                    for (final g in ComicFontGroup.values) ...[
                      const SizedBox(width: 5),
                      _GroupPill(
                        label: g.labelZh,
                        selected: _selectedGroup == g,
                        onTap: () => setState(() => _selectedGroup = g),
                      ),
                    ],
                  ],
                ),
              ),

              const SizedBox(height: 6),
              Container(height: 1, color: c.line),

              // 实时字形预览列表
              Expanded(
                child: filtered.isEmpty
                    ? Center(
                        child: Text(
                          '没有找到匹配的字体',
                          style: UiText.sans(12.5, color: c.faint),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(10),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 5),
                        itemBuilder: (ctx, idx) {
                          final font = filtered[idx];
                          final isSelected = font.family == widget.currentFamily;
                          return UiPressable(
                            onTap: () => Navigator.of(ctx).pop(font),
                            builder: (_, hover) => Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? GenFormat.selected(c)
                                    : (hover ? c.hover : GenFormat.softBg(c)),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: isSelected ? c.accent : c.line,
                                ),
                              ),
                              child: Row(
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
                                                font.displayNameZh,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: UiText.sans(
                                                  12.5,
                                                  weight: FontWeight.w600,
                                                  color: c.ink,
                                                ),
                                              ),
                                            ),
                                            UiMini(
                                              font.group.labelZh,
                                              tone: isSelected
                                                  ? UiMiniTone.accent
                                                  : UiMiniTone.plain,
                                            ),
                                            if ((font.recommendedScaleX - 1.0)
                                                    .abs() >
                                                0.05)
                                              UiMini(
                                                '长体 ${font.recommendedScaleX.toStringAsFixed(2)}×',
                                                tone: UiMiniTone.ok,
                                              ),
                                          ],
                                        ),
                                        Text(
                                          font.sampleText,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: font.family,
                                            fontSize: 16,
                                            color: c.ink,
                                            height: 1.25,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (font.isCustom &&
                                      widget.onDeleteCustomFont != null)
                                    GenIb(
                                      glyph: UiGlyphs.trash,
                                      size: 24,
                                      glyphSize: 12,
                                      color: c.error,
                                      tooltip: '删除自定义字体',
                                      onTap: () =>
                                          widget.onDeleteCustomFont!(font),
                                    ),
                                  if (isSelected)
                                    UiGlyph(
                                      UiGlyphs.check,
                                      size: 14,
                                      strokeWidth: 2.4,
                                      color: c.accent,
                                    ),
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
  }
}

/// 16+ 套一键漫画「字体模板」横滚卡片栏（支持一键应用与存为自定义模板）。
class ComicTextPresetStrip extends StatelessWidget {
  const ComicTextPresetStrip({
    super.key,
    required this.presets,
    required this.onApplyPreset,
    this.onSaveAsCustomPreset,
    this.onDeleteCustomPreset,
  });

  final List<ComicTextStylePreset> presets;
  final ValueChanged<ComicTextStylePreset> onApplyPreset;
  final VoidCallback? onSaveAsCustomPreset;
  final ValueChanged<String>? onDeleteCustomPreset;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return SizedBox(
      height: 54,
      child: ComicHorizontalScroller(
        key: const Key('comic-text-preset-scroller'),
        fadeColor: c.raised,
        builder: (ctx, ctrl) => ListView.separated(
          controller: ctrl,
          primary: false,
          scrollDirection: Axis.horizontal,
          itemCount: presets.length + (onSaveAsCustomPreset != null ? 1 : 0),
          separatorBuilder: (_, _) => const SizedBox(width: 5),
          itemBuilder: (ctx, idx) {
          if (idx == presets.length) {
            return Tooltip(
              message: '将当前文字排版参数存为自定义样式模板',
              child: UiPressable(
                onTap: onSaveAsCustomPreset,
                builder: (_, hover) => Container(
                  width: 66,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: hover ? c.hover : c.control,
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: c.line),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: 3,
                    children: [
                      UiGlyph(UiGlyphs.plus, size: 13, color: c.accent),
                      Text(
                        '存为模板',
                        style: UiText.sans(10, color: c.muted, height: 1.0),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }

          final preset = presets[idx];
          return Tooltip(
            message: preset.descriptionZh.isNotEmpty
                ? '${preset.name}\n${preset.descriptionZh}'
                : preset.name,
            waitDuration: const Duration(milliseconds: 350),
            child: UiPressable(
              onTap: () => onApplyPreset(preset),
              builder: (_, hover) => Container(
                width: 78,
                padding: const EdgeInsets.fromLTRB(5, 4, 5, 4),
                decoration: BoxDecoration(
                  color: hover ? c.hover : GenFormat.softBg(c),
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: hover ? c.accent : c.line),
                ),
                child: Stack(
                  children: [
                    Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: Center(
                            child: Text(
                              preset.sampleText.isNotEmpty
                                  ? preset.sampleText
                                  : 'Aa',
                              maxLines: 1,
                              overflow: TextOverflow.clip,
                              style: TextStyle(
                                fontFamily: preset.fontFamily,
                                fontSize: 13,
                                fontWeight: preset.fontWeight,
                                fontStyle: preset.italic
                                    ? FontStyle.italic
                                    : FontStyle.normal,
                                color: Color(preset.textColorValue),
                                shadows: preset.glowEnabled ||
                                        preset.strokeWidth > 0
                                    ? [
                                        Shadow(
                                          color: Color(
                                            preset.glowEnabled
                                                ? preset.glowColorValue
                                                : preset.strokeColorValue,
                                          ),
                                          blurRadius: preset.glowEnabled
                                              ? 4
                                              : 2,
                                        ),
                                      ]
                                    : null,
                              ),
                            ),
                          ),
                        ),
                        Text(
                          preset.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: UiText.sans(9.5, color: c.muted, height: 1.1),
                        ),
                      ],
                    ),
                    if (!preset.isBuiltin &&
                        hover &&
                        onDeleteCustomPreset != null)
                      Positioned(
                        right: -2,
                        top: -2,
                        child: GenIb(
                          glyph: UiGlyphs.close,
                          size: 16,
                          glyphSize: 9,
                          color: c.error,
                          onTap: () => onDeleteCustomPreset!(preset.id),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
          },
        ),
      ),
    );
  }
}

class _GroupPill extends StatelessWidget {
  const _GroupPill({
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
      builder: (_, hover) => Container(
        height: 26,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected
              ? c.accent.withValues(alpha: 0.14)
              : (hover ? c.hover : c.control),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: selected
                ? c.accent.withValues(alpha: 0.5)
                : Colors.transparent,
          ),
        ),
        child: Text(
          label,
          style: UiText.sans(
            11.5,
            weight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? c.accent : (hover ? c.ink : c.muted),
            height: 1.0,
          ),
        ),
      ),
    );
  }
}
