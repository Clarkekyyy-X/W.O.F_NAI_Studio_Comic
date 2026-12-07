import 'dart:ui';

import 'package:collection/collection.dart';

import 'comic_enums.dart';
import 'comic_panel_gen_config.dart';

const _deepEq = DeepCollectionEquality();

Map<String, double> _offsetToJson(Offset o) => {'x': o.dx, 'y': o.dy};

Offset _offsetFromJson(Map raw) => Offset(
  (raw['x'] as num?)?.toDouble() ?? 0.0,
  (raw['y'] as num?)?.toDouble() ?? 0.0,
);

List<Offset> _offsetListFromJson(Object? raw) {
  if (raw is! List) return const [];
  return raw.whereType<Map>().map(_offsetFromJson).toList();
}

/// 三次贝塞尔曲线节点（坐标系 `0..100`，用于气泡轮廓与自由调尾）。
class BezierNode {
  const BezierNode({
    required this.x,
    required this.y,
    double? inX,
    double? inY,
    double? outX,
    double? outY,
    this.smooth = false,
  }) : inX = inX ?? x,
       inY = inY ?? y,
       outX = outX ?? x,
       outY = outY ?? y;

  final double x;
  final double y;
  final double inX;
  final double inY;
  final double outX;
  final double outY;
  final bool smooth;

  BezierNode copyWith({
    double? x,
    double? y,
    double? inX,
    double? inY,
    double? outX,
    double? outY,
    bool? smooth,
  }) {
    return BezierNode(
      x: x ?? this.x,
      y: y ?? this.y,
      inX: inX ?? this.inX,
      inY: inY ?? this.inY,
      outX: outX ?? this.outX,
      outY: outY ?? this.outY,
      smooth: smooth ?? this.smooth,
    );
  }

  Map<String, dynamic> toJson() => {
    'x': x,
    'y': y,
    'inX': inX,
    'inY': inY,
    'outX': outX,
    'outY': outY,
    if (smooth) 'smooth': true,
  };

  factory BezierNode.fromJson(Map<String, dynamic> json) {
    final x = (json['x'] as num?)?.toDouble() ?? 0.0;
    final y = (json['y'] as num?)?.toDouble() ?? 0.0;
    return BezierNode(
      x: x,
      y: y,
      inX: (json['inX'] as num?)?.toDouble() ?? x,
      inY: (json['inY'] as num?)?.toDouble() ?? y,
      outX: (json['outX'] as num?)?.toDouble() ?? x,
      outY: (json['outY'] as num?)?.toDouble() ?? y,
      smooth: json['smooth'] as bool? ?? false,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BezierNode &&
      x == other.x &&
      y == other.y &&
      inX == other.inX &&
      inY == other.inY &&
      outX == other.outX &&
      outY == other.outY &&
      smooth == other.smooth;

  @override
  int get hashCode => Object.hash(x, y, inX, inY, outX, outY, smooth);
}

/// 对话框气泡造型规格（21 种内置预设 + 自由贝塞尔轮廓 + 尾巴锚点 + 速度线开关）。
class SpeechBubbleSpec {
  const SpeechBubbleSpec({
    this.preset = ComicSpeechBubblePreset.speech,
    this.customContours,
    this.tailTip,
    this.tailRootA,
    this.tailRootB,
    this.showSpeedLines,
    this.fillColorValue = 0xFFFFFFFF,
    this.hasFill = true,
    this.strokeColorValue = 0xFF111111,
    this.strokeWidth = 2.0,
  });

  final ComicSpeechBubblePreset preset;

  /// 自定义修改过的闭合轮廓列表（每条轮廓为 0..100 空间的 [BezierNode]）。
  /// 为 null 时使用 [preset] 默认轮廓。
  final List<List<BezierNode>>? customContours;

  /// 可选快捷尾巴尖点（归一化 0..100 空间，供拖拽手柄快速改尾巴方向）。
  final Offset? tailTip;

  /// 可选尾巴根部锚点 A/B（归一化 0..100 空间）。
  final Offset? tailRootA;
  final Offset? tailRootB;

  /// 是否在气泡内叠加集中速度线；为 null 时遵循 [preset.hasSpeedLines]。
  final bool? showSpeedLines;

  final int fillColorValue;
  final bool hasFill;
  final int strokeColorValue;
  final double strokeWidth;

  bool get effectiveSpeedLines => showSpeedLines ?? preset.hasSpeedLines;

  SpeechBubbleSpec copyWith({
    ComicSpeechBubblePreset? preset,
    List<List<BezierNode>>? customContours,
    bool clearCustomContours = false,
    Offset? tailTip,
    bool clearTailTip = false,
    Offset? tailRootA,
    bool clearTailRootA = false,
    Offset? tailRootB,
    bool clearTailRootB = false,
    bool? showSpeedLines,
    bool clearShowSpeedLines = false,
    int? fillColorValue,
    bool? hasFill,
    int? strokeColorValue,
    double? strokeWidth,
  }) {
    return SpeechBubbleSpec(
      preset: preset ?? this.preset,
      customContours: clearCustomContours
          ? null
          : (customContours ?? this.customContours),
      tailTip: clearTailTip ? null : (tailTip ?? this.tailTip),
      tailRootA: clearTailRootA ? null : (tailRootA ?? this.tailRootA),
      tailRootB: clearTailRootB ? null : (tailRootB ?? this.tailRootB),
      showSpeedLines: clearShowSpeedLines
          ? null
          : (showSpeedLines ?? this.showSpeedLines),
      fillColorValue: fillColorValue ?? this.fillColorValue,
      hasFill: hasFill ?? this.hasFill,
      strokeColorValue: strokeColorValue ?? this.strokeColorValue,
      strokeWidth: strokeWidth ?? this.strokeWidth,
    );
  }

  Map<String, dynamic> toJson() => {
    'preset': preset.id,
    if (customContours != null)
      'customContours': customContours!
          .map((c) => c.map((n) => n.toJson()).toList())
          .toList(),
    if (tailTip != null) 'tailTip': _offsetToJson(tailTip!),
    if (tailRootA != null) 'tailRootA': _offsetToJson(tailRootA!),
    if (tailRootB != null) 'tailRootB': _offsetToJson(tailRootB!),
    if (showSpeedLines != null) 'showSpeedLines': showSpeedLines,
    'fillColorValue': fillColorValue,
    'hasFill': hasFill,
    'strokeColorValue': strokeColorValue,
    'strokeWidth': strokeWidth,
  };

  factory SpeechBubbleSpec.fromJson(Map<String, dynamic> json) {
    List<List<BezierNode>>? contours;
    if (json['customContours'] is List) {
      contours = (json['customContours'] as List)
          .whereType<List>()
          .map(
            (contour) => contour
                .whereType<Map>()
                .map((n) => BezierNode.fromJson(Map<String, dynamic>.from(n)))
                .toList(),
          )
          .where((c) => c.length >= 3)
          .toList();
      if (contours.isEmpty) contours = null;
    }
    return SpeechBubbleSpec(
      preset: ComicSpeechBubblePreset.fromId(json['preset'] as String?),
      customContours: contours,
      tailTip: json['tailTip'] is Map
          ? _offsetFromJson(json['tailTip'] as Map)
          : null,
      tailRootA: json['tailRootA'] is Map
          ? _offsetFromJson(json['tailRootA'] as Map)
          : null,
      tailRootB: json['tailRootB'] is Map
          ? _offsetFromJson(json['tailRootB'] as Map)
          : null,
      showSpeedLines: json['showSpeedLines'] as bool?,
      fillColorValue: (json['fillColorValue'] as num?)?.toInt() ?? 0xFFFFFFFF,
      hasFill: json['hasFill'] as bool? ?? true,
      strokeColorValue:
          (json['strokeColorValue'] as num?)?.toInt() ?? 0xFF111111,
      strokeWidth: (json['strokeWidth'] as num?)?.toDouble() ?? 2.0,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SpeechBubbleSpec &&
      preset == other.preset &&
      _deepEq.equals(customContours, other.customContours) &&
      tailTip == other.tailTip &&
      tailRootA == other.tailRootA &&
      tailRootB == other.tailRootB &&
      showSpeedLines == other.showSpeedLines &&
      fillColorValue == other.fillColorValue &&
      hasFill == other.hasFill &&
      strokeColorValue == other.strokeColorValue &&
      strokeWidth == other.strokeWidth;

  @override
  int get hashCode => Object.hash(
    preset,
    _deepEq.hash(customContours),
    tailTip,
    tailRootA,
    tailRootB,
    showSpeedLines,
    fillColorValue,
    hasFill,
    strokeColorValue,
    strokeWidth,
  );
}

/// 漫画图层定义。
class ComicLayer {
  const ComicLayer({
    required this.id,
    required this.name,
    required this.kind,
    this.visible = true,
    this.locked = false,
    this.opacity = 1.0,
    this.order = 0,
  });

  final String id;
  final String name;
  final ComicLayerKind kind;
  final bool visible;
  final bool locked;
  final double opacity;
  final int order;

  static List<ComicLayer> defaultLayers() => const [
    ComicLayer(
      id: 'panels',
      name: '分镜层',
      kind: ComicLayerKind.panel,
      order: 0,
    ),
    ComicLayer(
      id: 'overlays',
      name: '叠加层',
      kind: ComicLayerKind.overlay,
      order: 1,
    ),
    ComicLayer(
      id: 'dialogue',
      name: '气泡与文字',
      kind: ComicLayerKind.bubble,
      order: 2,
    ),
  ];

  ComicLayer copyWith({
    String? id,
    String? name,
    ComicLayerKind? kind,
    bool? visible,
    bool? locked,
    double? opacity,
    int? order,
  }) {
    return ComicLayer(
      id: id ?? this.id,
      name: name ?? this.name,
      kind: kind ?? this.kind,
      visible: visible ?? this.visible,
      locked: locked ?? this.locked,
      opacity: opacity ?? this.opacity,
      order: order ?? this.order,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'kind': kind.name,
    'visible': visible,
    'locked': locked,
    'opacity': opacity,
    'order': order,
  };

  factory ComicLayer.fromJson(Map<String, dynamic> json) {
    return ComicLayer(
      id: json['id'] as String? ?? 'panels',
      name: json['name'] as String? ?? '',
      kind: ComicLayerKind.fromName(json['kind'] as String?),
      visible: json['visible'] as bool? ?? true,
      locked: json['locked'] as bool? ?? false,
      opacity: ((json['opacity'] as num?)?.toDouble() ?? 1.0).clamp(0.0, 1.0),
      order: (json['order'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ComicLayer &&
      id == other.id &&
      name == other.name &&
      kind == other.kind &&
      visible == other.visible &&
      locked == other.locked &&
      opacity == other.opacity &&
      order == other.order;

  @override
  int get hashCode =>
      Object.hash(id, name, kind, visible, locked, opacity, order);
}

/// 单个漫画分镜格（支持任意多边形、独立构图偏移缩放旋转、候选图历史与独立生图参数）。
class ComicPanel {
  const ComicPanel({
    required this.id,
    this.name = '',
    this.type = ComicPanelType.normal,
    this.layerId = 'panels',
    this.order = 0.0,
    this.section = 0,
    required this.points,
    this.initialPoints,
    this.borderWidth = 3.0,
    this.borderColorValue = 0xFF111111,
    this.imagePath,
    this.imageNaturalWidth,
    this.imageNaturalHeight,
    this.imageHistoryPaths = const [],
    this.imageOffset = Offset.zero,
    this.imageScale = 1.0,
    this.imageRotationDeg = 0.0,
    this.genConfig = const ComicPanelGenConfig(),
    this.sourceTemplateId,
  });

  final String id;
  final String name;
  final ComicPanelType type;
  final String layerId;
  final double order;

  /// 所属半页编号：`0` / `1`，叠加框为 `-1`。
  final int section;

  /// 页面像素坐标的多边形顶点列表（至少 3 点）。
  final List<Offset> points;

  /// 初始空白单框顶点快照（仅用于判断修改画布尺寸时是否等比缩放）。
  final List<Offset>? initialPoints;

  final double borderWidth;
  final int borderColorValue;

  /// 当前填入图片的相对工程目录路径（例如 `assets/panels/<id>.png`）。
  final String? imagePath;

  /// 当前图片的原始像素尺寸，用于精确构图定位与裁切恢复。
  final int? imageNaturalWidth;
  final int? imageNaturalHeight;

  /// 当前分镜生成或导入过的候选图历史列表（相对路径），支持一键切换回看。
  final List<String> imageHistoryPaths;

  /// 图片在页面坐标系下的左上角位置（对齐 NovelAI Local `image.x / image.y`）。
  final Offset imageOffset;

  /// 图片相对原始像素的缩放倍数（`width * scale`, `height * scale`）。
  final double imageScale;

  /// 图片绕自身中心顺时针旋转角度（度）。
  final double imageRotationDeg;

  /// 当前分镜完全独立的 NAI 生图配置。
  final ComicPanelGenConfig genConfig;

  /// 若由自定义模板创建，记录来源模板 ID。
  final String? sourceTemplateId;

  bool get hasImage => imagePath != null && imagePath!.isNotEmpty;

  Size? get imageNaturalSize =>
      imageNaturalWidth != null &&
          imageNaturalHeight != null &&
          imageNaturalWidth! > 0 &&
          imageNaturalHeight! > 0
      ? Size(imageNaturalWidth!.toDouble(), imageNaturalHeight!.toDouble())
      : null;

  ComicPanel copyWith({
    String? id,
    String? name,
    ComicPanelType? type,
    String? layerId,
    double? order,
    int? section,
    List<Offset>? points,
    List<Offset>? initialPoints,
    bool clearInitialPoints = false,
    double? borderWidth,
    int? borderColorValue,
    String? imagePath,
    bool clearImage = false,
    int? imageNaturalWidth,
    int? imageNaturalHeight,
    List<String>? imageHistoryPaths,
    Offset? imageOffset,
    double? imageScale,
    double? imageRotationDeg,
    ComicPanelGenConfig? genConfig,
    String? sourceTemplateId,
    bool clearSourceTemplateId = false,
  }) {
    return ComicPanel(
      id: id ?? this.id,
      name: name ?? this.name,
      type: type ?? this.type,
      layerId: layerId ?? this.layerId,
      order: order ?? this.order,
      section: section ?? this.section,
      points: points ?? this.points,
      initialPoints: clearInitialPoints
          ? null
          : (initialPoints ?? this.initialPoints),
      borderWidth: borderWidth ?? this.borderWidth,
      borderColorValue: borderColorValue ?? this.borderColorValue,
      imagePath: clearImage ? null : (imagePath ?? this.imagePath),
      imageNaturalWidth: clearImage
          ? null
          : (imageNaturalWidth ?? this.imageNaturalWidth),
      imageNaturalHeight: clearImage
          ? null
          : (imageNaturalHeight ?? this.imageNaturalHeight),
      imageHistoryPaths: imageHistoryPaths ?? this.imageHistoryPaths,
      imageOffset: clearImage ? Offset.zero : (imageOffset ?? this.imageOffset),
      imageScale: clearImage ? 1.0 : (imageScale ?? this.imageScale),
      imageRotationDeg: clearImage
          ? 0.0
          : (imageRotationDeg ?? this.imageRotationDeg),
      genConfig: genConfig ?? this.genConfig,
      sourceTemplateId: clearSourceTemplateId
          ? null
          : (sourceTemplateId ?? this.sourceTemplateId),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    if (name.isNotEmpty) 'name': name,
    'type': type.name,
    'layerId': layerId,
    'order': order,
    'section': section,
    'points': points.map(_offsetToJson).toList(),
    if (initialPoints != null)
      'initialPoints': initialPoints!.map(_offsetToJson).toList(),
    'borderWidth': borderWidth,
    'borderColorValue': borderColorValue,
    if (imagePath != null) 'imagePath': imagePath,
    if (imageNaturalWidth != null) 'imageNaturalWidth': imageNaturalWidth,
    if (imageNaturalHeight != null) 'imageNaturalHeight': imageNaturalHeight,
    if (imageHistoryPaths.isNotEmpty) 'imageHistoryPaths': imageHistoryPaths,
    'imageOffset': _offsetToJson(imageOffset),
    'imageScale': imageScale,
    'imageRotationDeg': imageRotationDeg,
    'genConfig': genConfig.toJson(),
    if (sourceTemplateId != null) 'sourceTemplateId': sourceTemplateId,
  };

  factory ComicPanel.fromJson(Map<String, dynamic> json) {
    final pts = _offsetListFromJson(json['points']);
    final initPts = json['initialPoints'] != null
        ? _offsetListFromJson(json['initialPoints'])
        : null;
    return ComicPanel(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      type: ComicPanelType.fromName(json['type'] as String?),
      layerId: json['layerId'] as String? ?? 'panels',
      order: (json['order'] as num?)?.toDouble() ?? 0.0,
      section: (json['section'] as num?)?.toInt() ?? 0,
      points: pts,
      initialPoints: initPts != null && initPts.isNotEmpty ? initPts : null,
      borderWidth: (json['borderWidth'] as num?)?.toDouble() ?? 3.0,
      borderColorValue:
          (json['borderColorValue'] as num?)?.toInt() ?? 0xFF111111,
      imagePath: json['imagePath'] as String?,
      imageNaturalWidth: (json['imageNaturalWidth'] as num?)?.toInt(),
      imageNaturalHeight: (json['imageNaturalHeight'] as num?)?.toInt(),
      imageHistoryPaths: (json['imageHistoryPaths'] as List? ?? const [])
          .whereType<String>()
          .toList(),
      imageOffset: json['imageOffset'] is Map
          ? _offsetFromJson(json['imageOffset'] as Map)
          : Offset.zero,
      imageScale: (json['imageScale'] as num?)?.toDouble() ?? 1.0,
      imageRotationDeg: (json['imageRotationDeg'] as num?)?.toDouble() ?? 0.0,
      genConfig: json['genConfig'] is Map
          ? ComicPanelGenConfig.fromJson(
              Map<String, dynamic>.from(json['genConfig'] as Map),
            )
          : const ComicPanelGenConfig(),
      sourceTemplateId: json['sourceTemplateId'] as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ComicPanel &&
      id == other.id &&
      name == other.name &&
      type == other.type &&
      layerId == other.layerId &&
      order == other.order &&
      section == other.section &&
      _deepEq.equals(points, other.points) &&
      _deepEq.equals(initialPoints, other.initialPoints) &&
      borderWidth == other.borderWidth &&
      borderColorValue == other.borderColorValue &&
      imagePath == other.imagePath &&
      imageNaturalWidth == other.imageNaturalWidth &&
      imageNaturalHeight == other.imageNaturalHeight &&
      _deepEq.equals(imageHistoryPaths, other.imageHistoryPaths) &&
      imageOffset == other.imageOffset &&
      imageScale == other.imageScale &&
      imageRotationDeg == other.imageRotationDeg &&
      genConfig == other.genConfig &&
      sourceTemplateId == other.sourceTemplateId;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    type,
    layerId,
    order,
    section,
    _deepEq.hash(points),
    borderWidth,
    borderColorValue,
    imagePath,
    imageNaturalWidth,
    imageNaturalHeight,
    _deepEq.hash(imageHistoryPaths),
    imageOffset,
    imageScale,
    imageRotationDeg,
    genConfig,
    sourceTemplateId,
  );
}

/// 统一承载漫画气泡、文字与贴纸的可编辑元素。
class ComicElement {
  static const List<Offset> fullMask = [
    Offset(0, 0),
    Offset(1, 0),
    Offset(1, 1),
    Offset(0, 1),
  ];

  const ComicElement({
    required this.id,
    required this.kind,
    this.name = '',
    this.layerId = 'dialogue',
    this.order = 0.0,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    this.rotationDeg = 0.0,
    this.skewXDeg = 0.0,
    this.skewYDeg = 0.0,
    this.flipX = false,
    this.flipY = false,
    this.opacity = 1.0,
    this.featherPx = 0.0,
    this.cropMask = fullMask,
    this.bubble,
    this.text = '',
    this.fontFamily = 'HarmonyOS Sans SC',
    this.fontSize = 28.0,
    int? fontWeightValue,
    bool? bold,
    this.italic = false,
    this.slantDeg = 0.0,
    this.letterSpacing = 0.0,
    this.lineHeight = 1.25,
    this.scaleX = 1.0,
    this.textAlign = TextAlign.center,
    this.writingMode = ComicWritingMode.horizontalTb,
    this.textColorValue = 0xFF111111,
    this.textStrokeColorValue = 0xFFFFFFFF,
    this.textStrokeWidth = 0.0,
    this.glowEnabled = false,
    this.glowColorValue = 0xFFFFFFFF,
    this.glowBlurRadius = 8.0,
    this.glowOffsetX = 0.0,
    this.glowOffsetY = 0.0,
    this.textBgColorValue,
    this.jitterAmount = 0.0,
    this.tateChuYoko = true,
    this.stickerId,
    this.stickerAssetPath,
    this.stickerIsBuiltin = false,
    this.blendMode = BlendMode.srcOver,
    this.tintColorValue,
    this.tileable = false,
    this.tileScale = 1.0,
  }) : fontWeightValue = fontWeightValue ?? ((bold ?? false) ? 700 : 400),
       bold = bold ?? ((fontWeightValue ?? 400) >= 700);

  final String id;
  final ComicElementKind kind;
  final String name;
  final String layerId;
  final double order;

  /// 页面坐标位置与尺寸。
  final double x;
  final double y;
  final double width;
  final double height;

  /// 仿射变形参数。
  final double rotationDeg;
  final double skewXDeg;
  final double skewYDeg;
  final bool flipX;
  final bool flipY;
  final double opacity;
  final double featherPx;

  /// 归一化 0..1 四角多边形裁剪蒙版。
  final List<Offset> cropMask;

  /// 气泡专用规格（`kind == bubble`）。
  final SpeechBubbleSpec? bubble;

  /// 文字与气泡共用排字参数（专业日漫/本子/韩漫排字扩展）。
  final String text;
  final String fontFamily;
  final double fontSize;
  final int fontWeightValue;
  final bool bold;
  final bool italic;

  /// 文字自由倾斜角（`-30..30` 度，正值向右上方倾斜）。
  final double slantDeg;

  /// 字距（横排为字符间距，竖排为上下字间增量）。
  final double letterSpacing;
  final double lineHeight;

  /// 文字横向缩放比（`0.5..1.6`，经典日漫竖排长体常用 `0.8`）。
  final double scaleX;
  final TextAlign textAlign;
  final ComicWritingMode writingMode;
  final int textColorValue;
  final int textStrokeColorValue;
  final double textStrokeWidth;

  /// 柔光白晕 / 外发光 / 投影参数。
  final bool glowEnabled;
  final int glowColorValue;
  final double glowBlurRadius;
  final double glowOffsetX;
  final double glowOffsetY;

  /// 文字独立底衬色（null 为透明）。
  final int? textBgColorValue;

  /// 颤音 / 发抖特效幅度（`0..12`，基于确定性伪随机逐字微旋转与微偏移）。
  final double jitterAmount;

  /// 竖排纵中横（自动将 `!?` / `!!` / `?!` / 两位数字合并居中横排）。
  final bool tateChuYoko;

  /// 将数值字重映射为 Flutter [FontWeight]。
  FontWeight get resolvedFontWeight => switch (fontWeightValue) {
    <= 150 => FontWeight.w100,
    <= 250 => FontWeight.w200,
    <= 350 => FontWeight.w300,
    <= 450 => FontWeight.w400,
    <= 550 => FontWeight.w500,
    <= 650 => FontWeight.w600,
    <= 750 => FontWeight.w700,
    <= 850 => FontWeight.w800,
    _ => FontWeight.w900,
  };

  /// 贴纸或自定义图片气泡参数。
  final String? stickerId;

  /// 贴纸资源路径：若 [stickerIsBuiltin] 为 true 则为 Flutter asset 路径（如
  /// `assets/comic_stickers/...`），否则为相对工程目录或 `user-data/comic_stickers/` 路径。
  final String? stickerAssetPath;
  final bool stickerIsBuiltin;
  final BlendMode blendMode;
  final int? tintColorValue;
  final bool tileable;
  final double tileScale;

  Rect get rect => Rect.fromLTWH(x, y, width, height);

  ComicElement copyWith({
    String? id,
    ComicElementKind? kind,
    String? name,
    String? layerId,
    double? order,
    double? x,
    double? y,
    double? width,
    double? height,
    double? rotationDeg,
    double? skewXDeg,
    double? skewYDeg,
    bool? flipX,
    bool? flipY,
    double? opacity,
    double? featherPx,
    List<Offset>? cropMask,
    SpeechBubbleSpec? bubble,
    bool clearBubble = false,
    String? text,
    String? fontFamily,
    double? fontSize,
    int? fontWeightValue,
    bool? bold,
    bool? italic,
    double? slantDeg,
    double? letterSpacing,
    double? lineHeight,
    double? scaleX,
    TextAlign? textAlign,
    ComicWritingMode? writingMode,
    int? textColorValue,
    int? textStrokeColorValue,
    double? textStrokeWidth,
    bool? glowEnabled,
    int? glowColorValue,
    double? glowBlurRadius,
    double? glowOffsetX,
    double? glowOffsetY,
    int? textBgColorValue,
    bool clearTextBgColor = false,
    double? jitterAmount,
    bool? tateChuYoko,
    String? stickerId,
    bool clearStickerId = false,
    String? stickerAssetPath,
    bool clearStickerAssetPath = false,
    bool? stickerIsBuiltin,
    BlendMode? blendMode,
    int? tintColorValue,
    bool clearTintColor = false,
    bool? tileable,
    double? tileScale,
  }) {
    final nextWeight = fontWeightValue ??
        (bold != null
            ? (bold
                  ? (this.fontWeightValue >= 700 ? this.fontWeightValue : 700)
                  : (this.fontWeightValue >= 700 ? 400 : this.fontWeightValue))
            : this.fontWeightValue);
    final nextBold = bold ?? (fontWeightValue != null ? fontWeightValue >= 700 : this.bold);
    return ComicElement(
      id: id ?? this.id,
      kind: kind ?? this.kind,
      name: name ?? this.name,
      layerId: layerId ?? this.layerId,
      order: order ?? this.order,
      x: x ?? this.x,
      y: y ?? this.y,
      width: width ?? this.width,
      height: height ?? this.height,
      rotationDeg: rotationDeg ?? this.rotationDeg,
      skewXDeg: skewXDeg ?? this.skewXDeg,
      skewYDeg: skewYDeg ?? this.skewYDeg,
      flipX: flipX ?? this.flipX,
      flipY: flipY ?? this.flipY,
      opacity: opacity ?? this.opacity,
      featherPx: featherPx ?? this.featherPx,
      cropMask: cropMask ?? this.cropMask,
      bubble: clearBubble ? null : (bubble ?? this.bubble),
      text: text ?? this.text,
      fontFamily: fontFamily ?? this.fontFamily,
      fontSize: fontSize ?? this.fontSize,
      fontWeightValue: nextWeight,
      bold: nextBold,
      italic: italic ?? this.italic,
      slantDeg: slantDeg ?? this.slantDeg,
      letterSpacing: letterSpacing ?? this.letterSpacing,
      lineHeight: lineHeight ?? this.lineHeight,
      scaleX: scaleX ?? this.scaleX,
      textAlign: textAlign ?? this.textAlign,
      writingMode: writingMode ?? this.writingMode,
      textColorValue: textColorValue ?? this.textColorValue,
      textStrokeColorValue: textStrokeColorValue ?? this.textStrokeColorValue,
      textStrokeWidth: textStrokeWidth ?? this.textStrokeWidth,
      glowEnabled: glowEnabled ?? this.glowEnabled,
      glowColorValue: glowColorValue ?? this.glowColorValue,
      glowBlurRadius: glowBlurRadius ?? this.glowBlurRadius,
      glowOffsetX: glowOffsetX ?? this.glowOffsetX,
      glowOffsetY: glowOffsetY ?? this.glowOffsetY,
      textBgColorValue: clearTextBgColor
          ? null
          : (textBgColorValue ?? this.textBgColorValue),
      jitterAmount: jitterAmount ?? this.jitterAmount,
      tateChuYoko: tateChuYoko ?? this.tateChuYoko,
      stickerId: clearStickerId ? null : (stickerId ?? this.stickerId),
      stickerAssetPath: clearStickerAssetPath
          ? null
          : (stickerAssetPath ?? this.stickerAssetPath),
      stickerIsBuiltin: stickerIsBuiltin ?? this.stickerIsBuiltin,
      blendMode: blendMode ?? this.blendMode,
      tintColorValue: clearTintColor
          ? null
          : (tintColorValue ?? this.tintColorValue),
      tileable: tileable ?? this.tileable,
      tileScale: tileScale ?? this.tileScale,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.name,
    if (name.isNotEmpty) 'name': name,
    'layerId': layerId,
    'order': order,
    'x': x,
    'y': y,
    'width': width,
    'height': height,
    'rotationDeg': rotationDeg,
    'skewXDeg': skewXDeg,
    'skewYDeg': skewYDeg,
    'flipX': flipX,
    'flipY': flipY,
    'opacity': opacity,
    'featherPx': featherPx,
    'cropMask': cropMask.map(_offsetToJson).toList(),
    if (bubble != null) 'bubble': bubble!.toJson(),
    'text': text,
    'fontFamily': fontFamily,
    'fontSize': fontSize,
    'fontWeightValue': fontWeightValue,
    'bold': bold,
    'italic': italic,
    'slantDeg': slantDeg,
    'letterSpacing': letterSpacing,
    'lineHeight': lineHeight,
    'scaleX': scaleX,
    'textAlign': textAlign.name,
    'writingMode': writingMode.cssValue,
    'textColorValue': textColorValue,
    'textStrokeColorValue': textStrokeColorValue,
    'textStrokeWidth': textStrokeWidth,
    'glowEnabled': glowEnabled,
    'glowColorValue': glowColorValue,
    'glowBlurRadius': glowBlurRadius,
    'glowOffsetX': glowOffsetX,
    'glowOffsetY': glowOffsetY,
    if (textBgColorValue != null) 'textBgColorValue': textBgColorValue,
    'jitterAmount': jitterAmount,
    'tateChuYoko': tateChuYoko,
    if (stickerId != null) 'stickerId': stickerId,
    if (stickerAssetPath != null) 'stickerAssetPath': stickerAssetPath,
    'stickerIsBuiltin': stickerIsBuiltin,
    'blendMode': blendMode.name,
    if (tintColorValue != null) 'tintColorValue': tintColorValue,
    'tileable': tileable,
    'tileScale': tileScale,
  };

  factory ComicElement.fromJson(Map<String, dynamic> json) {
    final mask = _offsetListFromJson(json['cropMask']);
    final rawBold = json['bold'] as bool?;
    final rawWeight = (json['fontWeightValue'] as num?)?.toInt();
    final resolvedWeight = (rawWeight ?? ((rawBold ?? false) ? 700 : 400))
        .clamp(100, 900);
    return ComicElement(
      id: json['id'] as String? ?? '',
      kind: ComicElementKind.fromName(json['kind'] as String?),
      name: json['name'] as String? ?? '',
      layerId: json['layerId'] as String? ?? 'dialogue',
      order: (json['order'] as num?)?.toDouble() ?? 0.0,
      x: (json['x'] as num?)?.toDouble() ?? 0.0,
      y: (json['y'] as num?)?.toDouble() ?? 0.0,
      width: (json['width'] as num?)?.toDouble() ?? 200.0,
      height: (json['height'] as num?)?.toDouble() ?? 120.0,
      rotationDeg: (json['rotationDeg'] as num?)?.toDouble() ?? 0.0,
      skewXDeg: (json['skewXDeg'] as num?)?.toDouble() ?? 0.0,
      skewYDeg: (json['skewYDeg'] as num?)?.toDouble() ?? 0.0,
      flipX: json['flipX'] as bool? ?? false,
      flipY: json['flipY'] as bool? ?? false,
      opacity: ((json['opacity'] as num?)?.toDouble() ?? 1.0).clamp(0.0, 1.0),
      featherPx: ((json['featherPx'] as num?)?.toDouble() ?? 0.0).clamp(
        0.0,
        64.0,
      ),
      cropMask: mask.length >= 3 ? mask : fullMask,
      bubble: json['bubble'] is Map
          ? SpeechBubbleSpec.fromJson(
              Map<String, dynamic>.from(json['bubble'] as Map),
            )
          : null,
      text: json['text'] as String? ?? '',
      fontFamily: json['fontFamily'] as String? ?? 'HarmonyOS Sans SC',
      fontSize: ((json['fontSize'] as num?)?.toDouble() ?? 28.0).clamp(
        6.0,
        400.0,
      ),
      fontWeightValue: resolvedWeight,
      bold: rawBold ?? (resolvedWeight >= 700),
      italic: json['italic'] as bool? ?? false,
      slantDeg: ((json['slantDeg'] as num?)?.toDouble() ?? 0.0).clamp(
        -30.0,
        30.0,
      ),
      letterSpacing: ((json['letterSpacing'] as num?)?.toDouble() ?? 0.0).clamp(
        -20.0,
        60.0,
      ),
      lineHeight: ((json['lineHeight'] as num?)?.toDouble() ?? 1.25).clamp(
        0.8,
        3.0,
      ),
      scaleX: ((json['scaleX'] as num?)?.toDouble() ?? 1.0).clamp(0.5, 1.6),
      textAlign:
          TextAlign.values.asNameMap()[json['textAlign']] ?? TextAlign.center,
      writingMode: ComicWritingMode.fromName(json['writingMode'] as String?),
      textColorValue: (json['textColorValue'] as num?)?.toInt() ?? 0xFF111111,
      textStrokeColorValue:
          (json['textStrokeColorValue'] as num?)?.toInt() ?? 0xFFFFFFFF,
      textStrokeWidth: (json['textStrokeWidth'] as num?)?.toDouble() ?? 0.0,
      glowEnabled: json['glowEnabled'] as bool? ?? false,
      glowColorValue: (json['glowColorValue'] as num?)?.toInt() ?? 0xFFFFFFFF,
      glowBlurRadius: ((json['glowBlurRadius'] as num?)?.toDouble() ?? 8.0)
          .clamp(0.0, 64.0),
      glowOffsetX: ((json['glowOffsetX'] as num?)?.toDouble() ?? 0.0).clamp(
        -64.0,
        64.0,
      ),
      glowOffsetY: ((json['glowOffsetY'] as num?)?.toDouble() ?? 0.0).clamp(
        -64.0,
        64.0,
      ),
      textBgColorValue: (json['textBgColorValue'] as num?)?.toInt(),
      jitterAmount: ((json['jitterAmount'] as num?)?.toDouble() ?? 0.0).clamp(
        0.0,
        12.0,
      ),
      tateChuYoko: json['tateChuYoko'] as bool? ?? true,
      stickerId: json['stickerId'] as String?,
      stickerAssetPath: json['stickerAssetPath'] as String?,
      stickerIsBuiltin: json['stickerIsBuiltin'] as bool? ?? false,
      blendMode:
          BlendMode.values.asNameMap()[json['blendMode']] ?? BlendMode.srcOver,
      tintColorValue: (json['tintColorValue'] as num?)?.toInt(),
      tileable: json['tileable'] as bool? ?? false,
      tileScale: ((json['tileScale'] as num?)?.toDouble() ?? 1.0).clamp(
        0.1,
        8.0,
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ComicElement &&
      id == other.id &&
      kind == other.kind &&
      name == other.name &&
      layerId == other.layerId &&
      order == other.order &&
      x == other.x &&
      y == other.y &&
      width == other.width &&
      height == other.height &&
      rotationDeg == other.rotationDeg &&
      skewXDeg == other.skewXDeg &&
      skewYDeg == other.skewYDeg &&
      flipX == other.flipX &&
      flipY == other.flipY &&
      opacity == other.opacity &&
      featherPx == other.featherPx &&
      _deepEq.equals(cropMask, other.cropMask) &&
      bubble == other.bubble &&
      text == other.text &&
      fontFamily == other.fontFamily &&
      fontSize == other.fontSize &&
      fontWeightValue == other.fontWeightValue &&
      bold == other.bold &&
      italic == other.italic &&
      slantDeg == other.slantDeg &&
      letterSpacing == other.letterSpacing &&
      lineHeight == other.lineHeight &&
      scaleX == other.scaleX &&
      textAlign == other.textAlign &&
      writingMode == other.writingMode &&
      textColorValue == other.textColorValue &&
      textStrokeColorValue == other.textStrokeColorValue &&
      textStrokeWidth == other.textStrokeWidth &&
      glowEnabled == other.glowEnabled &&
      glowColorValue == other.glowColorValue &&
      glowBlurRadius == other.glowBlurRadius &&
      glowOffsetX == other.glowOffsetX &&
      glowOffsetY == other.glowOffsetY &&
      textBgColorValue == other.textBgColorValue &&
      jitterAmount == other.jitterAmount &&
      tateChuYoko == other.tateChuYoko &&
      stickerId == other.stickerId &&
      stickerAssetPath == other.stickerAssetPath &&
      stickerIsBuiltin == other.stickerIsBuiltin &&
      blendMode == other.blendMode &&
      tintColorValue == other.tintColorValue &&
      tileable == other.tileable &&
      tileScale == other.tileScale;

  @override
  int get hashCode => Object.hashAll([
    id,
    kind,
    name,
    layerId,
    order,
    x,
    y,
    width,
    height,
    rotationDeg,
    skewXDeg,
    skewYDeg,
    flipX,
    flipY,
    opacity,
    featherPx,
    _deepEq.hash(cropMask),
    bubble,
    text,
    fontFamily,
    fontSize,
    fontWeightValue,
    bold,
    italic,
    slantDeg,
    letterSpacing,
    lineHeight,
    scaleX,
    textAlign,
    writingMode,
    textColorValue,
    textStrokeColorValue,
    textStrokeWidth,
    glowEnabled,
    glowColorValue,
    glowBlurRadius,
    glowOffsetX,
    glowOffsetY,
    textBgColorValue,
    jitterAmount,
    tateChuYoko,
    stickerId,
    stickerAssetPath,
    stickerIsBuiltin,
    blendMode,
    tintColorValue,
    tileable,
    tileScale,
  ]);
}

/// 手绘画笔或非破坏性白色涂抹橡皮笔迹。
class ComicStroke {
  const ComicStroke({
    required this.id,
    required this.layerId,
    this.order = 0.0,
    required this.points,
    this.isEraser = false,
    this.colorValue = 0xFF111111,
    this.strokeWidth = 5.0,
    this.opacity = 1.0,
  });

  final String id;
  final String layerId;
  final double order;
  final List<Offset> points;
  final bool isEraser;
  final int colorValue;
  final double strokeWidth;
  final double opacity;

  ComicStroke copyWith({
    String? id,
    String? layerId,
    double? order,
    List<Offset>? points,
    bool? isEraser,
    int? colorValue,
    double? strokeWidth,
    double? opacity,
  }) {
    return ComicStroke(
      id: id ?? this.id,
      layerId: layerId ?? this.layerId,
      order: order ?? this.order,
      points: points ?? this.points,
      isEraser: isEraser ?? this.isEraser,
      colorValue: colorValue ?? this.colorValue,
      strokeWidth: strokeWidth ?? this.strokeWidth,
      opacity: opacity ?? this.opacity,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'layerId': layerId,
    'order': order,
    'points': points.map(_offsetToJson).toList(),
    'isEraser': isEraser,
    'colorValue': colorValue,
    'strokeWidth': strokeWidth,
    'opacity': opacity,
  };

  factory ComicStroke.fromJson(Map<String, dynamic> json) {
    return ComicStroke(
      id: json['id'] as String? ?? '',
      layerId: json['layerId'] as String? ?? 'dialogue',
      order: (json['order'] as num?)?.toDouble() ?? 0.0,
      points: _offsetListFromJson(json['points']),
      isEraser: json['isEraser'] as bool? ?? false,
      colorValue: (json['colorValue'] as num?)?.toInt() ?? 0xFF111111,
      strokeWidth: (json['strokeWidth'] as num?)?.toDouble() ?? 5.0,
      opacity: ((json['opacity'] as num?)?.toDouble() ?? 1.0).clamp(0.0, 1.0),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ComicStroke &&
      id == other.id &&
      layerId == other.layerId &&
      order == other.order &&
      _deepEq.equals(points, other.points) &&
      isEraser == other.isEraser &&
      colorValue == other.colorValue &&
      strokeWidth == other.strokeWidth &&
      opacity == other.opacity;

  @override
  int get hashCode => Object.hash(
    id,
    layerId,
    order,
    _deepEq.hash(points),
    isEraser,
    colorValue,
    strokeWidth,
    opacity,
  );
}

/// 随页面或工程打包的自定义字体记录。
class ComicFontAsset {
  const ComicFontAsset({
    required this.id,
    required this.family,
    required this.name,
    required this.assetPath,
  });

  final String id;
  final String family;
  final String name;
  final String assetPath;

  Map<String, dynamic> toJson() => {
    'id': id,
    'family': family,
    'name': name,
    'assetPath': assetPath,
  };

  factory ComicFontAsset.fromJson(Map<String, dynamic> json) {
    return ComicFontAsset(
      id: json['id'] as String? ?? '',
      family: json['family'] as String? ?? '',
      name: json['name'] as String? ?? '',
      assetPath: json['assetPath'] as String? ?? '',
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ComicFontAsset &&
      id == other.id &&
      family == other.family &&
      name == other.name &&
      assetPath == other.assetPath;

  @override
  int get hashCode => Object.hash(id, family, name, assetPath);
}

/// 分镜模板内的单个画框定义（归一化 0..1 坐标）。
class ComicTemplatePanel {
  const ComicTemplatePanel({
    required this.points,
    this.type = ComicPanelType.normal,
    this.borderWidth = 3.0,
    this.borderColorValue = 0xFF111111,
    this.layerName,
    this.defaultOpacity = 1.0,
  });

  final List<Offset> points;
  final ComicPanelType type;
  final double borderWidth;
  final int borderColorValue;

  /// 可选独立图层名（用于多图层叠层模板自动创建独立叠层，如「跨格人物介绍镜」）。
  final String? layerName;

  /// 自动创建独立图层时的默认不透明度（`0..1`）。
  final double defaultOpacity;

  bool get isOverlay => type == ComicPanelType.overlay;

  Map<String, dynamic> toJson() => {
    'type': type.name,
    'borderWidth': borderWidth,
    'borderColorValue': borderColorValue,
    if (layerName != null && layerName!.isNotEmpty) 'layerName': layerName,
    if (defaultOpacity < 0.999) 'defaultOpacity': defaultOpacity,
    'points': points.map(_offsetToJson).toList(),
  };

  factory ComicTemplatePanel.fromJson(Map<String, dynamic> json) {
    final rawLayer = json['layerName'] as String?;
    return ComicTemplatePanel(
      type: ComicPanelType.fromName(json['type'] as String?),
      borderWidth: (json['borderWidth'] as num?)?.toDouble() ?? 3.0,
      borderColorValue:
          (json['borderColorValue'] as num?)?.toInt() ?? 0xFF111111,
      layerName: (rawLayer != null && rawLayer.trim().isNotEmpty)
          ? rawLayer.trim()
          : null,
      defaultOpacity: ((json['defaultOpacity'] as num?)?.toDouble() ?? 1.0)
          .clamp(0.05, 1.0),
      points: _offsetListFromJson(json['points']),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ComicTemplatePanel &&
      type == other.type &&
      borderWidth == other.borderWidth &&
      borderColorValue == other.borderColorValue &&
      layerName == other.layerName &&
      defaultOpacity == other.defaultOpacity &&
      _deepEq.equals(points, other.points);

  @override
  int get hashCode => Object.hash(
    type,
    borderWidth,
    borderColorValue,
    layerName,
    defaultOpacity,
    _deepEq.hash(points),
  );
}

/// 内置 160+ 套与用户自定义分镜模板统一模型。
class ComicTemplate {
  static const String formatId = 'wof-comic-template';
  static const int schemaVersion = 1;

  const ComicTemplate({
    required this.id,
    required this.nameZh,
    required this.nameEn,
    required this.category,
    required this.panels,
    this.gutter = 14.0,
    this.custom = false,
    this.isSpread = false,
    this.tags = const [],
    this.descriptionZh = '',
    this.descriptionEn = '',
    this.readingDirection = ComicReadingDirection.rtl,
    this.aspectRatio = 0.7,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String nameZh;
  final String nameEn;
  final ComicTemplateCategory category;
  final List<ComicTemplatePanel> panels;
  final double gutter;
  final bool custom;
  final bool isSpread;
  final List<String> tags;
  final String descriptionZh;
  final String descriptionEn;
  final ComicReadingDirection readingDirection;
  final double aspectRatio;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  /// 该模板是否自带叠格或多图层叠层演出结构。
  bool get hasOverlayLayer => panels.any(
    (p) => p.isOverlay || (p.layerName != null && p.layerName!.isNotEmpty),
  );

  ComicTemplate copyWith({
    String? id,
    String? nameZh,
    String? nameEn,
    ComicTemplateCategory? category,
    List<ComicTemplatePanel>? panels,
    double? gutter,
    bool? custom,
    bool? isSpread,
    List<String>? tags,
    String? descriptionZh,
    String? descriptionEn,
    ComicReadingDirection? readingDirection,
    double? aspectRatio,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return ComicTemplate(
      id: id ?? this.id,
      nameZh: nameZh ?? this.nameZh,
      nameEn: nameEn ?? this.nameEn,
      category: category ?? this.category,
      panels: panels ?? this.panels,
      gutter: gutter ?? this.gutter,
      custom: custom ?? this.custom,
      isSpread: isSpread ?? this.isSpread,
      tags: tags ?? this.tags,
      descriptionZh: descriptionZh ?? this.descriptionZh,
      descriptionEn: descriptionEn ?? this.descriptionEn,
      readingDirection: readingDirection ?? this.readingDirection,
      aspectRatio: aspectRatio ?? this.aspectRatio,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'format': formatId,
    'schemaVersion': schemaVersion,
    'id': id,
    'name': nameZh,
    'nameZh': nameZh,
    'nameEn': nameEn,
    'category': category.id,
    'tags': tags,
    'orientation': isSpread ? 'spread' : (aspectRatio > 1 ? 'landscape' : 'portrait'),
    'aspectRatio': aspectRatio,
    'readingDirection': readingDirection.name,
    'gutter': gutter,
    'custom': custom,
    if (descriptionZh.isNotEmpty) 'descriptionZh': descriptionZh,
    if (descriptionEn.isNotEmpty) 'descriptionEn': descriptionEn,
    if (createdAt != null) 'createdAt': createdAt!.toIso8601String(),
    if (updatedAt != null) 'updatedAt': updatedAt!.toIso8601String(),
    'panels': panels.map((p) => p.toJson()).toList(),
  };

  factory ComicTemplate.fromJson(Map<String, dynamic> json) {
    final nameFallback = json['name'] as String? ?? '自定义模板';
    final panels = (json['panels'] as List? ?? const [])
        .whereType<Map>()
        .map((p) => ComicTemplatePanel.fromJson(Map<String, dynamic>.from(p)))
        .where((p) => p.points.length >= 3)
        .toList();
    return ComicTemplate(
      id: json['id'] as String? ?? '',
      nameZh: json['nameZh'] as String? ?? nameFallback,
      nameEn: json['nameEn'] as String? ?? nameFallback,
      category: ComicTemplateCategory.fromId(json['category'] as String?),
      panels: panels,
      gutter: (json['gutter'] as num?)?.toDouble() ?? 0.0,
      custom: json['custom'] as bool? ?? true,
      isSpread: json['orientation'] == 'spread',
      tags: (json['tags'] as List? ?? const []).whereType<String>().toList(),
      descriptionZh: json['descriptionZh'] as String? ?? '',
      descriptionEn: json['descriptionEn'] as String? ?? '',
      readingDirection: ComicReadingDirection.fromName(
        json['readingDirection'] as String?,
      ),
      aspectRatio: (json['aspectRatio'] as num?)?.toDouble() ?? 0.7,
      createdAt: json['createdAt'] is String
          ? DateTime.tryParse(json['createdAt'] as String)
          : null,
      updatedAt: json['updatedAt'] is String
          ? DateTime.tryParse(json['updatedAt'] as String)
          : null,
    );
  }
}

/// 单张漫画页完整数据模型。
class ComicPage {
  const ComicPage({
    required this.id,
    this.title = '',
    this.layout = ComicLayoutType.portrait,
    this.width = 896,
    this.height = 1280,
    this.order = 0,
    this.readingDirection = ComicReadingDirection.rtl,
    this.splitSpreadOnExport = false,
    this.backgroundColorValue = 0xFFFFFFFF,
    this.canvasPosition,
    this.layers = const [],
    this.panels = const [],
    this.elements = const [],
    this.strokes = const [],
    this.fonts = const [],
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final ComicLayoutType layout;
  final int width;
  final int height;
  final int order;
  final ComicReadingDirection readingDirection;
  final bool splitSpreadOnExport;
  final int backgroundColorValue;

  /// 无限画布多页总览中的自定义世界坐标（左上角）。
  /// 为 `null` 时自动跟随横向逐排默认布局；非 `null` 时保留长按拖拽放置的自由位置。
  final Offset? canvasPosition;

  final List<ComicLayer> layers;
  final List<ComicPanel> panels;
  final List<ComicElement> elements;
  final List<ComicStroke> strokes;
  final List<ComicFontAsset> fonts;
  final DateTime createdAt;
  final DateTime updatedAt;

  Size get size => Size(width.toDouble(), height.toDouble());

  /// 确保默认图层齐全，且所有内容均指向有效图层。
  ComicPage ensureLayers() {
    final effectiveLayers = layers.isNotEmpty
        ? layers
        : ComicLayer.defaultLayers();
    final ids = effectiveLayers.map((l) => l.id).toSet();
    String resolveLayer(String candidate, ComicLayerKind preferred) {
      if (ids.contains(candidate)) return candidate;
      for (final layer in effectiveLayers) {
        if (layer.kind == preferred) return layer.id;
      }
      return effectiveLayers.last.id;
    }

    var changed = !identical(effectiveLayers, layers);
    final fixedPanels = [
      for (final panel in panels)
        () {
          final target = resolveLayer(
            panel.layerId,
            panel.type == ComicPanelType.overlay
                ? ComicLayerKind.overlay
                : ComicLayerKind.panel,
          );
          if (target != panel.layerId) {
            changed = true;
            return panel.copyWith(layerId: target);
          }
          return panel;
        }(),
    ];
    final fixedElements = [
      for (final el in elements)
        () {
          final target = resolveLayer(el.layerId, ComicLayerKind.bubble);
          if (target != el.layerId) {
            changed = true;
            return el.copyWith(layerId: target);
          }
          return el;
        }(),
    ];
    final fixedStrokes = [
      for (final st in strokes)
        () {
          final target = resolveLayer(st.layerId, ComicLayerKind.drawing);
          if (target != st.layerId) {
            changed = true;
            return st.copyWith(layerId: target);
          }
          return st;
        }(),
    ];
    if (!changed) return this;
    return copyWith(
      layers: effectiveLayers,
      panels: fixedPanels,
      elements: fixedElements,
      strokes: fixedStrokes,
    );
  }

  ComicPage copyWith({
    String? id,
    String? title,
    ComicLayoutType? layout,
    int? width,
    int? height,
    int? order,
    ComicReadingDirection? readingDirection,
    bool? splitSpreadOnExport,
    int? backgroundColorValue,
    Offset? canvasPosition,
    bool clearCanvasPosition = false,
    List<ComicLayer>? layers,
    List<ComicPanel>? panels,
    List<ComicElement>? elements,
    List<ComicStroke>? strokes,
    List<ComicFontAsset>? fonts,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return ComicPage(
      id: id ?? this.id,
      title: title ?? this.title,
      layout: layout ?? this.layout,
      width: width ?? this.width,
      height: height ?? this.height,
      order: order ?? this.order,
      readingDirection: readingDirection ?? this.readingDirection,
      splitSpreadOnExport: splitSpreadOnExport ?? this.splitSpreadOnExport,
      backgroundColorValue: backgroundColorValue ?? this.backgroundColorValue,
      canvasPosition: clearCanvasPosition
          ? null
          : (canvasPosition ?? this.canvasPosition),
      layers: layers ?? this.layers,
      panels: panels ?? this.panels,
      elements: elements ?? this.elements,
      strokes: strokes ?? this.strokes,
      fonts: fonts ?? this.fonts,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'layout': layout.name,
    'width': width,
    'height': height,
    'order': order,
    'readingDirection': readingDirection.name,
    'splitSpreadOnExport': splitSpreadOnExport,
    'backgroundColorValue': backgroundColorValue,
    if (canvasPosition != null) 'canvasPosition': _offsetToJson(canvasPosition!),
    'layers': layers.map((l) => l.toJson()).toList(),
    'panels': panels.map((p) => p.toJson()).toList(),
    'elements': elements.map((e) => e.toJson()).toList(),
    'strokes': strokes.map((s) => s.toJson()).toList(),
    if (fonts.isNotEmpty) 'fonts': fonts.map((f) => f.toJson()).toList(),
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory ComicPage.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now();
    final layout = ComicLayoutType.fromName(json['layout'] as String?);
    final rawLayers = (json['layers'] as List? ?? const [])
        .whereType<Map>()
        .map((l) => ComicLayer.fromJson(Map<String, dynamic>.from(l)))
        .toList();
    return ComicPage(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '',
      layout: layout,
      width: ((json['width'] as num?)?.toInt() ?? layout.defaultWidth).clamp(
        64,
        16384,
      ),
      height: ((json['height'] as num?)?.toInt() ?? layout.defaultHeight).clamp(
        64,
        16384,
      ),
      order: (json['order'] as num?)?.toInt() ?? 0,
      readingDirection: ComicReadingDirection.fromName(
        json['readingDirection'] as String?,
      ),
      splitSpreadOnExport: json['splitSpreadOnExport'] as bool? ?? false,
      backgroundColorValue:
          (json['backgroundColorValue'] as num?)?.toInt() ?? 0xFFFFFFFF,
      canvasPosition: json['canvasPosition'] is Map
          ? _offsetFromJson(json['canvasPosition'] as Map)
          : null,
      layers: rawLayers.isEmpty ? ComicLayer.defaultLayers() : rawLayers,
      panels: (json['panels'] as List? ?? const [])
          .whereType<Map>()
          .map((p) => ComicPanel.fromJson(Map<String, dynamic>.from(p)))
          .where((p) => p.points.length >= 3)
          .toList(),
      elements: (json['elements'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => ComicElement.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      strokes: (json['strokes'] as List? ?? const [])
          .whereType<Map>()
          .map((s) => ComicStroke.fromJson(Map<String, dynamic>.from(s)))
          .where((s) => s.points.isNotEmpty)
          .toList(),
      fonts: (json['fonts'] as List? ?? const [])
          .whereType<Map>()
          .map((f) => ComicFontAsset.fromJson(Map<String, dynamic>.from(f)))
          .toList(),
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '') ?? now,
      updatedAt:
          DateTime.tryParse(json['updatedAt'] as String? ?? '') ?? now,
    ).ensureLayers();
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ComicPage &&
      id == other.id &&
      title == other.title &&
      layout == other.layout &&
      width == other.width &&
      height == other.height &&
      order == other.order &&
      readingDirection == other.readingDirection &&
      splitSpreadOnExport == other.splitSpreadOnExport &&
      backgroundColorValue == other.backgroundColorValue &&
      canvasPosition == other.canvasPosition &&
      _deepEq.equals(layers, other.layers) &&
      _deepEq.equals(panels, other.panels) &&
      _deepEq.equals(elements, other.elements) &&
      _deepEq.equals(strokes, other.strokes) &&
      _deepEq.equals(fonts, other.fonts) &&
      createdAt == other.createdAt &&
      updatedAt == other.updatedAt;

  @override
  int get hashCode => Object.hash(
    id,
    title,
    layout,
    width,
    height,
    order,
    readingDirection,
    splitSpreadOnExport,
    backgroundColorValue,
    canvasPosition,
    _deepEq.hash(layers),
    _deepEq.hash(panels),
    _deepEq.hash(elements),
    _deepEq.hash(strokes),
    _deepEq.hash(fonts),
    createdAt,
    updatedAt,
  );
}

/// 漫画工程索引摘要（存入 `comic_projects/index.json`）。
class ComicProjectSummary {
  const ComicProjectSummary({
    required this.id,
    required this.title,
    required this.pageCount,
    required this.readingDirection,
    required this.createdAt,
    required this.updatedAt,
    this.coverThumbnailPath,
  });

  final String id;
  final String title;
  final int pageCount;
  final ComicReadingDirection readingDirection;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? coverThumbnailPath;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'pageCount': pageCount,
    'readingDirection': readingDirection.name,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    if (coverThumbnailPath != null) 'coverThumbnailPath': coverThumbnailPath,
  };

  factory ComicProjectSummary.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now();
    return ComicProjectSummary(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '未命名漫画',
      pageCount: (json['pageCount'] as num?)?.toInt() ?? 0,
      readingDirection: ComicReadingDirection.fromName(
        json['readingDirection'] as String?,
      ),
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ?? now,
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? '') ?? now,
      coverThumbnailPath: json['coverThumbnailPath'] as String?,
    );
  }
}

/// 完整漫画工程数据模型（持久化于 `comic_projects/<id>/project.json`）。
class ComicProject {
  static const String formatId = 'wof-comic-project';
  static const int schemaVersion = 1;

  const ComicProject({
    required this.id,
    required this.title,
    this.readingDirection = ComicReadingDirection.rtl,
    this.defaultSinglePageWidth = 896,
    this.defaultSinglePageHeight = 1280,
    required this.pages,
    this.activePageId,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final ComicReadingDirection readingDirection;
  final int defaultSinglePageWidth;
  final int defaultSinglePageHeight;
  final List<ComicPage> pages;
  final String? activePageId;
  final DateTime createdAt;
  final DateTime updatedAt;

  Size get defaultSinglePageSize => Size(
    defaultSinglePageWidth.toDouble(),
    defaultSinglePageHeight.toDouble(),
  );

  ComicPage? get activePage {
    if (pages.isEmpty) return null;
    if (activePageId != null) {
      for (final page in pages) {
        if (page.id == activePageId) return page;
      }
    }
    return pages.first;
  }

  ComicProjectSummary toSummary({String? coverThumbnailPath}) =>
      ComicProjectSummary(
        id: id,
        title: title,
        pageCount: pages.length,
        readingDirection: readingDirection,
        createdAt: createdAt,
        updatedAt: updatedAt,
        coverThumbnailPath: coverThumbnailPath,
      );

  ComicProject copyWith({
    String? id,
    String? title,
    ComicReadingDirection? readingDirection,
    int? defaultSinglePageWidth,
    int? defaultSinglePageHeight,
    List<ComicPage>? pages,
    String? activePageId,
    bool clearActivePageId = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return ComicProject(
      id: id ?? this.id,
      title: title ?? this.title,
      readingDirection: readingDirection ?? this.readingDirection,
      defaultSinglePageWidth:
          defaultSinglePageWidth ?? this.defaultSinglePageWidth,
      defaultSinglePageHeight:
          defaultSinglePageHeight ?? this.defaultSinglePageHeight,
      pages: pages ?? this.pages,
      activePageId: clearActivePageId
          ? null
          : (activePageId ?? this.activePageId),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'format': formatId,
    'schemaVersion': schemaVersion,
    'id': id,
    'title': title,
    'readingDirection': readingDirection.name,
    'defaultSinglePageWidth': defaultSinglePageWidth,
    'defaultSinglePageHeight': defaultSinglePageHeight,
    'activePageId': activePageId,
    'pages': pages.map((p) => p.toJson()).toList(),
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory ComicProject.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now();
    final pages = (json['pages'] as List? ?? const [])
        .whereType<Map>()
        .map((p) => ComicPage.fromJson(Map<String, dynamic>.from(p)))
        .toList();
    pages.sort((a, b) => a.order.compareTo(b.order));
    return ComicProject(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '未命名漫画',
      readingDirection: ComicReadingDirection.fromName(
        json['readingDirection'] as String?,
      ),
      defaultSinglePageWidth:
          (json['defaultSinglePageWidth'] as num?)?.toInt() ?? 896,
      defaultSinglePageHeight:
          (json['defaultSinglePageHeight'] as num?)?.toInt() ?? 1280,
      pages: pages,
      activePageId: json['activePageId'] as String?,
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ?? now,
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? '') ?? now,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ComicProject &&
      id == other.id &&
      title == other.title &&
      readingDirection == other.readingDirection &&
      defaultSinglePageWidth == other.defaultSinglePageWidth &&
      defaultSinglePageHeight == other.defaultSinglePageHeight &&
      _deepEq.equals(pages, other.pages) &&
      activePageId == other.activePageId &&
      createdAt == other.createdAt &&
      updatedAt == other.updatedAt;

  @override
  int get hashCode => Object.hash(
    id,
    title,
    readingDirection,
    defaultSinglePageWidth,
    defaultSinglePageHeight,
    _deepEq.hash(pages),
    activePageId,
    createdAt,
    updatedAt,
  );
}
