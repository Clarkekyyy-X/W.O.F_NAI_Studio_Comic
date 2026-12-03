import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../widgets/common/studio_glass_surface.dart';
import '../gen/gen_format.dart';
import '../gen/gen_parts.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_text.dart';

/// 漫画调色盘默认常用色板。
abstract final class ComicColorPresets {
  static const List<({int value, String name})> mangaPalette = [
    (value: 0xFF111111, name: '纯黑'),
    (value: 0xFF4A4A52, name: '墨灰'),
    (value: 0xFFFFFFFF, name: '纯白'),
    (value: 0xFFFF6B9D, name: '腮红粉'),
    (value: 0xFFE5484D, name: '热血红'),
    (value: 0xFFF5B546, name: '闪电黄'),
    (value: 0xFF005DFF, name: '天空蓝'),
    (value: 0xFF8B5CF6, name: '梦幻紫'),
  ];

  static const String eyedropperGlyph =
      'M19.5 4.5a2.1 2.1 0 00-3 0l-3.4 3.4-1.6-1.6-1.4 1.4 1.2 1.2-6.8 6.8L3 21l5.3-1.5 6.8-6.8 1.2 1.2 1.4-1.4-1.6-1.6 3.4-3.4a2.1 2.1 0 000-3z';

  static String toHex(Color color, {bool includeAlpha = true}) {
    final a = (color.a * 255).round().clamp(0, 255);
    final r = (color.r * 255).round().clamp(0, 255);
    final g = (color.g * 255).round().clamp(0, 255);
    final b = (color.b * 255).round().clamp(0, 255);
    String h(int v) => v.toRadixString(16).padLeft(2, '0').toUpperCase();
    return includeAlpha
        ? '#${h(r)}${h(g)}${h(b)}${h(a)}'
        : '#${h(r)}${h(g)}${h(b)}';
  }

  static Color? tryParseHex(String raw) {
    var s = raw.trim().toUpperCase();
    if (s.startsWith('#')) s = s.substring(1);
    if (s.length == 6) {
      final rgb = int.tryParse(s, radix: 16);
      if (rgb == null) return null;
      return Color(0xFF000000 | rgb);
    }
    if (s.length == 8) {
      // #RRGGBBAA
      final r = int.tryParse(s.substring(0, 2), radix: 16);
      final g = int.tryParse(s.substring(2, 4), radix: 16);
      final b = int.tryParse(s.substring(4, 6), radix: 16);
      final a = int.tryParse(s.substring(6, 8), radix: 16);
      if (r == null || g == null || b == null || a == null) return null;
      return Color.fromARGB(a, r, g, b);
    }
    return null;
  }
}

/// 打开 WOF 磨砂玻璃大色轮弹窗（全漫画调色入口共用）。
Future<void> showComicColorWheelPopover(
  BuildContext context, {
  required Color initialColor,
  required ValueChanged<Color> onChanged,
  String title = '自定义颜色',
  bool allowAlpha = true,
  bool allowClear = false,
  String clearLabel = '原色 / 透明',
  VoidCallback? onClear,
  VoidCallback? onPickFromCanvas,
  List<int> recentColors = const [],
  ValueChanged<Color>? onColorCommitted,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.18),
    builder: (ctx) => Center(
      child: Material(
        type: MaterialType.transparency,
        child: ComicColorWheelPopover(
          title: title,
          initialColor: initialColor,
          allowAlpha: allowAlpha,
          allowClear: allowClear,
          clearLabel: clearLabel,
          recentColors: recentColors,
          onChanged: onChanged,
          onClear: onClear == null
              ? null
              : () {
                  onClear();
                  Navigator.of(ctx).pop();
                },
          onPickFromCanvas: onPickFromCanvas == null
              ? null
              : () {
                  Navigator.of(ctx).pop();
                  onPickFromCanvas();
                },
          onColorCommitted: (color) {
            onColorCommitted?.call(color);
          },
          onClose: () => Navigator.of(ctx).pop(),
        ),
      ),
    ),
  );
}

/// 紧凑行内调色条：快捷预设小圆点 + 彩虹环自定义大色轮入口钮（中心实时显示当前颜色）。
class ComicColorSwatchRow extends StatelessWidget {
  const ComicColorSwatchRow({
    super.key,
    required this.selectedColorValue,
    required this.onSelected,
    this.title = '选择颜色',
    this.presets = const [
      0xFF111111,
      0xFFFFFFFF,
      0xFFE5484D,
      0xFFFF6B9D,
      0xFF005DFF,
    ],
    this.allowClear = false,
    this.clearLabel = '原色',
    this.onClear,
    this.allowAlpha = true,
    this.onPickFromCanvas,
    this.recentColors = const [],
    this.onColorCommitted,
    this.dotSize = 16.0,
  });

  /// 当前选中的 ARGB 色值；为 `null` 表示“原色 / 透明 / 未设置”。
  final int? selectedColorValue;
  final ValueChanged<int> onSelected;
  final String title;
  final List<int> presets;
  final bool allowClear;
  final String clearLabel;
  final VoidCallback? onClear;
  final bool allowAlpha;
  final VoidCallback? onPickFromCanvas;
  final List<int> recentColors;
  final ValueChanged<Color>? onColorCommitted;
  final double dotSize;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final currentColor = selectedColorValue != null
        ? Color(selectedColorValue!)
        : const Color(0xFF111111);
    final isCustom =
        selectedColorValue != null && !presets.contains(selectedColorValue);

    return Wrap(
      spacing: 5,
      runSpacing: 5,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (allowClear)
          UiPressable(
            onTap: onClear,
            builder: (_, hover) => Container(
              height: dotSize + 4,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selectedColorValue == null
                    ? c.selectedSegment
                    : (hover ? c.hover : c.control),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: selectedColorValue == null
                      ? c.accent
                      : Colors.transparent,
                ),
              ),
              child: Text(
                clearLabel,
                style: UiText.sans(
                  10.5,
                  weight: selectedColorValue == null
                      ? FontWeight.w600
                      : FontWeight.w400,
                  color: selectedColorValue == null ? c.ink : c.muted,
                  height: 1.0,
                ),
              ),
            ),
          ),
        for (final hex in presets)
          _SwatchDot(
            color: Color(hex),
            size: dotSize,
            selected: selectedColorValue == hex,
            onTap: () {
              onSelected(hex);
              onColorCommitted?.call(Color(hex));
            },
          ),
        // 彩虹环自定义大色轮迷你按钮（中心圆点实时显示当前选中色）
        Tooltip(
          message: '$title（打开磨砂玻璃大色轮 / 吸管）',
          child: UiPressable(
            onTap: () => showComicColorWheelPopover(
              context,
              title: title,
              initialColor: currentColor,
              allowAlpha: allowAlpha,
              allowClear: allowClear,
              clearLabel: clearLabel,
              recentColors: recentColors,
              onChanged: (col) => onSelected(col.toARGB32()),
              onClear: onClear,
              onPickFromCanvas: onPickFromCanvas,
              onColorCommitted: onColorCommitted,
            ),
            builder: (_, hover) => Container(
              width: dotSize + 4,
              height: dotSize + 4,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const SweepGradient(
                  colors: [
                    Color(0xFFFF3B30),
                    Color(0xFFFFCC00),
                    Color(0xFF34C759),
                    Color(0xFF00C7BE),
                    Color(0xFF007AFF),
                    Color(0xFFAF52DE),
                    Color(0xFFFF2D55),
                    Color(0xFFFF3B30),
                  ],
                ),
                border: Border.all(
                  color: isCustom || hover ? c.ink : c.line,
                  width: isCustom ? 1.6 : 1.0,
                ),
              ),
              padding: const EdgeInsets.all(2.8),
              child: Container(
                decoration: BoxDecoration(
                  color: selectedColorValue != null
                      ? currentColor
                      : Colors.transparent,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.9),
                    width: 1.0,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// WOF 原生磨砂玻璃大色轮弹窗：
/// - 360° 色相环 + 中心 SV 方块（跟手实时预览）；
/// - 顶部画布吸管按钮 + 透明棋盘格「旧色 / 新色」预览；
/// - 精确 RGBA 渐变滑条 / `#RRGGBBAA` HEX 模式切换（无 3D HDR 干扰）；
/// - 漫画常用色板 + 最近使用色历史条。
class ComicColorWheelPopover extends StatefulWidget {
  const ComicColorWheelPopover({
    super.key,
    required this.initialColor,
    required this.onChanged,
    this.title = '自定义颜色',
    this.allowAlpha = true,
    this.allowClear = false,
    this.clearLabel = '原色 / 透明',
    this.onClear,
    this.onPickFromCanvas,
    this.recentColors = const [],
    this.onColorCommitted,
    this.onClose,
  });

  final Color initialColor;
  final ValueChanged<Color> onChanged;
  final String title;
  final bool allowAlpha;
  final bool allowClear;
  final String clearLabel;
  final VoidCallback? onClear;
  final VoidCallback? onPickFromCanvas;
  final List<int> recentColors;
  final ValueChanged<Color>? onColorCommitted;
  final VoidCallback? onClose;

  @override
  State<ComicColorWheelPopover> createState() => _ComicColorWheelPopoverState();
}

class _ComicColorWheelPopoverState extends State<ComicColorWheelPopover> {
  late double _hue;
  late double _sat;
  late double _val;
  late double _alpha;
  late final Color _initialColor;
  bool _hexMode = false;
  late final TextEditingController _hexCtrl;

  @override
  void initState() {
    super.initState();
    _initialColor = widget.initialColor;
    final hsv = HSVColor.fromColor(_initialColor);
    _hue = hsv.hue;
    _sat = hsv.saturation;
    _val = hsv.value;
    _alpha = widget.allowAlpha ? _initialColor.a : 1.0;
    _hexCtrl = TextEditingController(
      text: ComicColorPresets.toHex(
        _currentColor,
        includeAlpha: widget.allowAlpha,
      ),
    );
  }

  @override
  void dispose() {
    _hexCtrl.dispose();
    super.dispose();
  }

  Color get _currentColor =>
      HSVColor.fromAHSV(_alpha.clamp(0.0, 1.0), _hue, _sat, _val).toColor();

  void _updateHsv({double? h, double? s, double? v, double? a}) {
    setState(() {
      if (h != null) _hue = h % 360.0;
      if (s != null) _sat = s.clamp(0.0, 1.0);
      if (v != null) _val = v.clamp(0.0, 1.0);
      if (a != null) _alpha = widget.allowAlpha ? a.clamp(0.0, 1.0) : 1.0;
      final hex = ComicColorPresets.toHex(
        _currentColor,
        includeAlpha: widget.allowAlpha,
      );
      if (_hexCtrl.text != hex) {
        _hexCtrl.text = hex;
      }
    });
    widget.onChanged(_currentColor);
  }

  void _applyColor(Color col) {
    final hsv = HSVColor.fromColor(col);
    setState(() {
      if (hsv.saturation > 0.001) _hue = hsv.hue;
      _sat = hsv.saturation;
      _val = hsv.value;
      _alpha = widget.allowAlpha ? col.a : 1.0;
      _hexCtrl.text = ComicColorPresets.toHex(
        _currentColor,
        includeAlpha: widget.allowAlpha,
      );
    });
    widget.onChanged(_currentColor);
  }

  void _setRgbChannel({int? r, int? g, int? b, int? a}) {
    final cur = _currentColor;
    final next = Color.fromARGB(
      a ?? (widget.allowAlpha ? (cur.a * 255).round() : 255),
      r ?? (cur.r * 255).round(),
      g ?? (cur.g * 255).round(),
      b ?? (cur.b * 255).round(),
    );
    _applyColor(next);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final cur = _currentColor;
    const radius = BorderRadius.all(Radius.circular(12));
    final rVal = (cur.r * 255).round();
    final gVal = (cur.g * 255).round();
    final bVal = (cur.b * 255).round();
    final aVal = (cur.a * 255).round();

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: GenFormat.shadow(c),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: StudioGlassSurface(
        borderRadius: radius,
        backdropBlur: true,
        useGradient: false,
        child: SizedBox(
          width: 296,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                // 顶栏：标题 + 画布吸管 + 旧/新色对比预览 + 关闭
                Row(
                  spacing: 6,
                  children: [
                    Expanded(
                      child: Text(
                        widget.title,
                        style: UiText.sans(
                          13,
                          weight: FontWeight.w700,
                          color: c.ink,
                        ),
                      ),
                    ),
                    if (widget.onPickFromCanvas != null)
                      GenIb(
                        glyph: ComicColorPresets.eyedropperGlyph,
                        size: 26,
                        glyphSize: 14,
                        bordered: true,
                        tooltip: '画布吸管取色（从漫画页任意像素吸取）',
                        onTap: widget.onPickFromCanvas,
                      ),
                    // 棋盘格旧色/新色双对比预览块
                    Tooltip(
                      message: '左：原色（点击还原） / 右：当前色',
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: Container(
                          width: 48,
                          height: 24,
                          decoration: BoxDecoration(
                            border: Border.all(color: c.line),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: CustomPaint(
                            painter: _MiniCheckerPainter(c),
                            child: Row(
                              children: [
                                Expanded(
                                  child: GestureDetector(
                                    onTap: () => _applyColor(_initialColor),
                                    child: ColoredBox(color: _initialColor),
                                  ),
                                ),
                                Expanded(child: ColoredBox(color: cur)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    GenIb(
                      glyph: UiGlyphs.close,
                      size: 24,
                      glyphSize: 13,
                      tooltip: '关闭',
                      onTap: () {
                        widget.onColorCommitted?.call(cur);
                        widget.onClose?.call();
                      },
                    ),
                  ],
                ),

                // 大尺寸 360° 色相环 + 中心 SV 方块
                Center(
                  child: _HueRingSvWheel(
                    size: 204,
                    hue: _hue,
                    saturation: _sat,
                    value: _val,
                    onHueChanged: (h) => _updateHsv(h: h),
                    onSvChanged: (s, v) => _updateHsv(s: s, v: v),
                  ),
                ),

                // RGBA / HEX 切换
                Row(
                  children: [
                    UiSeg<bool>(
                      values: const [false, true],
                      selected: _hexMode,
                      labelOf: (hex) => hex ? 'HEX' : 'RGBA',
                      onChanged: (hex) => setState(() => _hexMode = hex),
                    ),
                    const Spacer(),
                    Text(
                      ComicColorPresets.toHex(
                        cur,
                        includeAlpha: widget.allowAlpha,
                      ),
                      style: UiText.mono(11.5, color: c.muted),
                    ),
                  ],
                ),

                if (!_hexMode) ...[
                  _GradientChannelSlider(
                    label: 'R',
                    value: rVal,
                    colors: [
                      Color.fromARGB(255, 0, gVal, bVal),
                      Color.fromARGB(255, 255, gVal, bVal),
                    ],
                    onChanged: (v) => _setRgbChannel(r: v),
                  ),
                  _GradientChannelSlider(
                    label: 'G',
                    value: gVal,
                    colors: [
                      Color.fromARGB(255, rVal, 0, bVal),
                      Color.fromARGB(255, rVal, 255, bVal),
                    ],
                    onChanged: (v) => _setRgbChannel(g: v),
                  ),
                  _GradientChannelSlider(
                    label: 'B',
                    value: bVal,
                    colors: [
                      Color.fromARGB(255, rVal, gVal, 0),
                      Color.fromARGB(255, rVal, gVal, 255),
                    ],
                    onChanged: (v) => _setRgbChannel(b: v),
                  ),
                  if (widget.allowAlpha)
                    _GradientChannelSlider(
                      label: 'A',
                      value: aVal,
                      showChecker: true,
                      colors: [
                        Color.fromARGB(0, rVal, gVal, bVal),
                        Color.fromARGB(255, rVal, gVal, bVal),
                      ],
                      onChanged: (v) => _setRgbChannel(a: v),
                    ),
                ] else ...[
                  Row(
                    spacing: 6,
                    children: [
                      Expanded(
                        child: Container(
                          height: 30,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          alignment: Alignment.centerLeft,
                          decoration: BoxDecoration(
                            color: GenFormat.promptBg(c),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: c.line),
                          ),
                          child: TextField(
                            controller: _hexCtrl,
                            style: UiText.mono(12.5, color: c.ink),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(
                                RegExp(r'[#0-9a-fA-F]'),
                              ),
                              LengthLimitingTextInputFormatter(9),
                            ],
                            decoration: uiBareDecoration(
                              hintText: widget.allowAlpha
                                  ? '#RRGGBBAA'
                                  : '#RRGGBB',
                            ),
                            onChanged: (raw) {
                              final parsed = ComicColorPresets.tryParseHex(raw);
                              if (parsed != null) _applyColor(parsed);
                            },
                          ),
                        ),
                      ),
                      GenIb(
                        glyph: UiGlyphs.copy,
                        size: 30,
                        glyphSize: 14,
                        bordered: true,
                        tooltip: '复制色值 HEX',
                        onTap: () => Clipboard.setData(
                          ClipboardData(text: _hexCtrl.text),
                        ),
                      ),
                    ],
                  ),
                ],

                Container(height: 1, color: c.line),

                // 漫画常用色板
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final item in ComicColorPresets.mangaPalette)
                      Tooltip(
                        message: item.name,
                        child: _SwatchDot(
                          color: Color(item.value),
                          size: 20,
                          selected: cur.toARGB32() == item.value,
                          onTap: () => _applyColor(Color(item.value)),
                        ),
                      ),
                    if (widget.allowAlpha)
                      Tooltip(
                        message: '完全透明',
                        child: _SwatchDot(
                          color: Colors.transparent,
                          size: 20,
                          showChecker: true,
                          selected: aVal == 0,
                          onTap: () => _updateHsv(a: 0.0),
                        ),
                      ),
                  ],
                ),

                // 最近使用色历史条
                if (widget.recentColors.isNotEmpty) ...[
                  Row(
                    spacing: 6,
                    children: [
                      Text('最近', style: UiText.sans(11, color: c.muted)),
                      Expanded(
                        child: Wrap(
                          spacing: 5,
                          runSpacing: 5,
                          children: [
                            for (final hex in widget.recentColors.take(8))
                              _SwatchDot(
                                color: Color(hex),
                                size: 17,
                                showChecker: Color(hex).a < 0.99,
                                selected: cur.toARGB32() == hex,
                                onTap: () => _applyColor(Color(hex)),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],

                // 底部按钮行
                Row(
                  spacing: 8,
                  children: [
                    if (widget.allowClear && widget.onClear != null)
                      UiBtn(
                        size: UiBtnSize.small,
                        onTap: widget.onClear,
                        children: [Text(widget.clearLabel)],
                      ),
                    const Spacer(),
                    UiBtn(
                      size: UiBtnSize.small,
                      tone: UiBtnTone.primary,
                      onTap: () {
                        widget.onColorCommitted?.call(cur);
                        widget.onClose?.call();
                      },
                      children: const [Text('确定')],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HueRingSvWheel extends StatefulWidget {
  const _HueRingSvWheel({
    required this.size,
    required this.hue,
    required this.saturation,
    required this.value,
    required this.onHueChanged,
    required this.onSvChanged,
  });

  final double size;
  final double hue;
  final double saturation;
  final double value;
  final ValueChanged<double> onHueChanged;
  final void Function(double sat, double val) onSvChanged;

  @override
  State<_HueRingSvWheel> createState() => _HueRingSvWheelState();
}

enum _WheelDragMode { none, hue, sv }

class _HueRingSvWheelState extends State<_HueRingSvWheel> {
  _WheelDragMode _mode = _WheelDragMode.none;

  double get _outerR => widget.size / 2.0 - 4.0;
  double get _ringThickness => 19.0;
  double get _innerR => _outerR - _ringThickness;
  Rect get _svRect {
    final half = (_innerR - 7.0) / math.sqrt2;
    final center = Offset(widget.size / 2.0, widget.size / 2.0);
    return Rect.fromCenter(center: center, width: half * 2, height: half * 2);
  }

  void _handlePos(Offset pos, {required bool isStart}) {
    final center = Offset(widget.size / 2.0, widget.size / 2.0);
    final diff = pos - center;
    final dist = diff.distance;

    if (isStart) {
      if (_svRect.inflate(6).contains(pos) && dist < _innerR) {
        _mode = _WheelDragMode.sv;
      } else if (dist >= _innerR - 4 && dist <= _outerR + 8) {
        _mode = _WheelDragMode.hue;
      } else {
        _mode = _WheelDragMode.none;
      }
    }

    if (_mode == _WheelDragMode.hue) {
      var deg = math.atan2(diff.dy, diff.dx) * 180.0 / math.pi;
      if (deg < 0) deg += 360.0;
      widget.onHueChanged(deg);
    } else if (_mode == _WheelDragMode.sv) {
      final r = _svRect;
      final sat = ((pos.dx - r.left) / r.width).clamp(0.0, 1.0);
      final val = (1.0 - (pos.dy - r.top) / r.height).clamp(0.0, 1.0);
      widget.onSvChanged(sat, val);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanDown: (d) => _handlePos(d.localPosition, isStart: true),
        onPanUpdate: (d) => _handlePos(d.localPosition, isStart: false),
        onPanEnd: (_) => _mode = _WheelDragMode.none,
        onPanCancel: () => _mode = _WheelDragMode.none,
        child: CustomPaint(
          painter: _HueRingSvPainter(
            hue: widget.hue,
            saturation: widget.saturation,
            value: widget.value,
            outerR: _outerR,
            ringThickness: _ringThickness,
            svRect: _svRect,
          ),
        ),
      ),
    );
  }
}

class _HueRingSvPainter extends CustomPainter {
  const _HueRingSvPainter({
    required this.hue,
    required this.saturation,
    required this.value,
    required this.outerR,
    required this.ringThickness,
    required this.svRect,
  });

  final double hue;
  final double saturation;
  final double value;
  final double outerR;
  final double ringThickness;
  final Rect svRect;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2.0, size.height / 2.0);
    final midR = outerR - ringThickness / 2.0;

    // 1. 360° 色相环
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = ringThickness
      ..shader = const SweepGradient(
        colors: [
          Color(0xFFFF0000),
          Color(0xFFFFFF00),
          Color(0xFF00FF00),
          Color(0xFF00FFFF),
          Color(0xFF0000FF),
          Color(0xFFFF00FF),
          Color(0xFFFF0000),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: midR));
    canvas.drawCircle(center, midR, ringPaint);

    // 色相环当前游标
    final rad = hue * math.pi / 180.0;
    final huePos = center + Offset(math.cos(rad) * midR, math.sin(rad) * midR);
    final pureHue = HSVColor.fromAHSV(1.0, hue, 1.0, 1.0).toColor();
    canvas.drawCircle(
      huePos,
      8.0,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
    );
    canvas.drawCircle(huePos, 7.5, Paint()..color = pureHue);
    canvas.drawCircle(
      huePos,
      7.5,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );

    // 2. 中心 SV 方块
    final svRRect = RRect.fromRectAndRadius(svRect, const Radius.circular(4));
    canvas.save();
    canvas.clipRRect(svRRect);
    canvas.drawRect(
      svRect,
      Paint()
        ..shader = LinearGradient(
          colors: [Colors.white, pureHue],
        ).createShader(svRect),
    );
    canvas.drawRect(
      svRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Colors.black],
        ).createShader(svRect),
    );
    canvas.restore();
    canvas.drawRRect(
      svRRect,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.25)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    // SV 游标
    final svPos = Offset(
      svRect.left + saturation * svRect.width,
      svRect.top + (1.0 - value) * svRect.height,
    );
    final selected = HSVColor.fromAHSV(1.0, hue, saturation, value).toColor();
    canvas.drawCircle(
      svPos,
      7.5,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.4)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
    );
    canvas.drawCircle(svPos, 6.5, Paint()..color = selected);
    canvas.drawCircle(
      svPos,
      6.5,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
  }

  @override
  bool shouldRepaint(_HueRingSvPainter old) =>
      old.hue != hue || old.saturation != saturation || old.value != value;
}

class _GradientChannelSlider extends StatelessWidget {
  const _GradientChannelSlider({
    required this.label,
    required this.value,
    required this.colors,
    required this.onChanged,
    this.showChecker = false,
  });

  final String label;
  final int value;
  final List<Color> colors;
  final ValueChanged<int> onChanged;
  final bool showChecker;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Row(
      spacing: 8,
      children: [
        SizedBox(
          width: 14,
          child: Text(
            label,
            style: UiText.mono(11, weight: FontWeight.w600, color: c.muted),
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final w = math.max(1.0, box.maxWidth);
              void pick(Offset local) {
                final v = ((local.dx / w).clamp(0.0, 1.0) * 255).round();
                onChanged(v);
              }

              final ratio = (value / 255.0).clamp(0.0, 1.0);
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => pick(d.localPosition),
                onHorizontalDragUpdate: (d) => pick(d.localPosition),
                child: SizedBox(
                  height: 18,
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(5),
                        child: SizedBox(
                          height: 10,
                          width: double.infinity,
                          child: CustomPaint(
                            painter: showChecker ? _MiniCheckerPainter(c) : null,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(colors: colors),
                                border: Border.all(
                                  color: c.line.withValues(alpha: 0.7),
                                  width: 0.7,
                                ),
                                borderRadius: BorderRadius.circular(5),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: (ratio * (w - 14)).clamp(0.0, math.max(0.0, w - 14)),
                        child: Container(
                          width: 14,
                          height: 14,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            border: Border.all(color: c.accent, width: 2),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x38000000),
                                blurRadius: 3,
                                offset: Offset(0, 1),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        SizedBox(
          width: 30,
          child: Text(
            '$value',
            textAlign: TextAlign.right,
            style: UiText.mono(11, color: c.ink),
          ),
        ),
      ],
    );
  }
}

class _SwatchDot extends StatelessWidget {
  const _SwatchDot({
    required this.color,
    required this.size,
    required this.selected,
    required this.onTap,
    this.showChecker = false,
  });

  final Color color;
  final double size;
  final bool selected;
  final VoidCallback onTap;
  final bool showChecker;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return UiPressable(
      onTap: onTap,
      builder: (_, _) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? c.accent : c.strong,
            width: selected ? 2.0 : 1.0,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: showChecker
            ? CustomPaint(
                painter: _MiniCheckerPainter(c),
                child: ColoredBox(color: color),
              )
            : ColoredBox(color: color),
      ),
    );
  }
}

class _MiniCheckerPainter extends CustomPainter {
  const _MiniCheckerPainter(this.c);
  final UiColors c;

  @override
  void paint(Canvas canvas, Size size) {
    final a = c.dark ? const Color(0xFF282828) : const Color(0xFFF0F0F0);
    final b = c.dark ? const Color(0xFF1A1A1A) : const Color(0xFFD6D6D6);
    canvas.drawRect(Offset.zero & size, Paint()..color = a);
    final p = Paint()..color = b;
    const cell = 5.0;
    for (var y = 0.0, r = 0; y < size.height; y += cell, r++) {
      for (var x = 0.0, col = 0; x < size.width; x += cell, col++) {
        if ((r + col).isOdd) {
          canvas.drawRect(Rect.fromLTWH(x, y, cell, cell), p);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_MiniCheckerPainter old) => old.c != c;
}
