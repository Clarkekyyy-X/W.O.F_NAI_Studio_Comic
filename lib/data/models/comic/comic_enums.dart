import 'dart:ui';

/// 漫画工作台画布视图模式：无限画布多页总览 vs 单页精编工作模式。
enum ComicViewMode {
  overview,
  pageEdit;

  static ComicViewMode fromName(String? value) {
    return ComicViewMode.values.asNameMap()[value] ?? ComicViewMode.overview;
  }
}

/// 漫画页面版式类型。
///
/// 对齐 NovelAI Local 4 种画布版式：单页竖/横版 + 双列/双行跨页。
enum ComicLayoutType {
  portrait(
    defaultWidth: 896,
    defaultHeight: 1280,
    sections: 1,
    sectionWidth: 896,
    sectionHeight: 1280,
  ),
  landscape(
    defaultWidth: 1280,
    defaultHeight: 896,
    sections: 1,
    sectionWidth: 1280,
    sectionHeight: 896,
  ),
  spreadPortrait(
    defaultWidth: 2560,
    defaultHeight: 896,
    sections: 2,
    sectionWidth: 1280,
    sectionHeight: 896,
  ),
  spreadLandscape(
    defaultWidth: 1280,
    defaultHeight: 1792,
    sections: 2,
    sectionWidth: 1280,
    sectionHeight: 896,
  );

  const ComicLayoutType({
    required this.defaultWidth,
    required this.defaultHeight,
    required this.sections,
    required this.sectionWidth,
    required this.sectionHeight,
  });

  final int defaultWidth;
  final int defaultHeight;
  final int sections;
  final int sectionWidth;
  final int sectionHeight;

  bool get isSpread => sections == 2;

  /// 将单页短边×长边默认尺寸换算为当前版式对应的整数宽高。
  Size resolveDimensions(Size? singlePageDefaults) {
    if (singlePageDefaults == null) {
      return Size(defaultWidth.toDouble(), defaultHeight.toDouble());
    }
    final shortSide = singlePageDefaults.shortestSide;
    final longSide = singlePageDefaults.longestSide;
    final isPortraitLike =
        this == ComicLayoutType.portrait ||
        this == ComicLayoutType.spreadPortrait;
    final w =
        (isPortraitLike ? shortSide : longSide) *
        (this == ComicLayoutType.spreadPortrait ? 2 : 1);
    final h =
        (isPortraitLike ? longSide : shortSide) *
        (this == ComicLayoutType.spreadLandscape ? 2 : 1);
    return Size(w.roundToDouble(), h.roundToDouble());
  }

  static ComicLayoutType fromName(String? value) {
    return ComicLayoutType.values.asNameMap()[value] ??
        ComicLayoutType.portrait;
  }
}

/// 阅读方向：日漫从右到左 (rtl) 或条漫/美漫从左到右 (ltr)。
enum ComicReadingDirection {
  rtl,
  ltr;

  static ComicReadingDirection fromName(String? value) {
    return ComicReadingDirection.values.asNameMap()[value] ??
        ComicReadingDirection.rtl;
  }
}

/// 分镜画框类型：普通分镜格 vs 可跨框的叠加/画中画格。
enum ComicPanelType {
  normal,
  overlay;

  static ComicPanelType fromName(String? value) {
    if (value == 'regular') return ComicPanelType.normal;
    return ComicPanelType.values.asNameMap()[value] ?? ComicPanelType.normal;
  }
}

/// 图层分类。
enum ComicLayerKind {
  panel,
  overlay,
  bubble,
  text,
  sticker,
  drawing;

  static ComicLayerKind fromName(String? value) {
    return switch (value) {
      'panels' => ComicLayerKind.panel,
      'overlays' => ComicLayerKind.overlay,
      'dialogue' => ComicLayerKind.bubble,
      'custom' => ComicLayerKind.drawing,
      _ => ComicLayerKind.values.asNameMap()[value] ?? ComicLayerKind.drawing,
    };
  }
}

/// 非画框可编辑元素类型。
enum ComicElementKind {
  bubble,
  text,
  sticker;

  static ComicElementKind fromName(String? value) {
    return ComicElementKind.values.asNameMap()[value] ??
        ComicElementKind.bubble;
  }
}

/// 文字排布方向：横排或日漫竖排（从右到左换列）。
enum ComicWritingMode {
  horizontalTb,
  verticalRl;

  String get cssValue =>
      this == ComicWritingMode.verticalRl ? 'vertical-rl' : 'horizontal-tb';

  static ComicWritingMode fromName(String? value) {
    if (value == 'vertical-rl' || value == 'verticalRl') {
      return ComicWritingMode.verticalRl;
    }
    return ComicWritingMode.horizontalTb;
  }
}

/// 画框内图片的拟合模式。
enum ComicImageFit {
  cover,
  contain;

  static ComicImageFit fromName(String? value) {
    return ComicImageFit.values.asNameMap()[value] ?? ComicImageFit.cover;
  }
}

/// 160+ 套内置分镜模板 + 自定义模板的 10+1 精细分类枚举。
enum ComicTemplateCategory {
  custom,
  basicGrid,
  yonkomaStrip,
  heroCinematic,
  mangaNarrative,
  diagonalAction,
  borderlessLyric,
  closeupOverlayFx,
  webtoonScroll,
  multiLayerOverlay,
  spreadPanorama;

  String get id => switch (this) {
    ComicTemplateCategory.custom => 'custom',
    ComicTemplateCategory.basicGrid => 'basic_grid',
    ComicTemplateCategory.yonkomaStrip => 'yonkoma_strip',
    ComicTemplateCategory.heroCinematic => 'hero_cinematic',
    ComicTemplateCategory.mangaNarrative => 'manga_narrative',
    ComicTemplateCategory.diagonalAction => 'diagonal_action',
    ComicTemplateCategory.borderlessLyric => 'borderless_lyric',
    ComicTemplateCategory.closeupOverlayFx => 'closeup_overlay_fx',
    ComicTemplateCategory.webtoonScroll => 'webtoon_scroll',
    ComicTemplateCategory.multiLayerOverlay => 'multi_layer_overlay',
    ComicTemplateCategory.spreadPanorama => 'spread_panorama',
  };

  String get labelZh => switch (this) {
    ComicTemplateCategory.custom => '我的模板',
    ComicTemplateCategory.basicGrid => '基础均分',
    ComicTemplateCategory.yonkomaStrip => '四格条漫',
    ComicTemplateCategory.heroCinematic => '电影主镜',
    ComicTemplateCategory.mangaNarrative => '日漫剧情',
    ComicTemplateCategory.diagonalAction => '斜切动作',
    ComicTemplateCategory.borderlessLyric => '无框抒情',
    ComicTemplateCategory.closeupOverlayFx => '本子特写',
    ComicTemplateCategory.webtoonScroll => '韩漫条漫',
    ComicTemplateCategory.multiLayerOverlay => '多图层叠层',
    ComicTemplateCategory.spreadPanorama => '跨页大景',
  };

  String get labelEn => switch (this) {
    ComicTemplateCategory.custom => 'Custom',
    ComicTemplateCategory.basicGrid => 'Basic Grid',
    ComicTemplateCategory.yonkomaStrip => '4-Koma & Strip',
    ComicTemplateCategory.heroCinematic => 'Cinematic Hero',
    ComicTemplateCategory.mangaNarrative => 'Manga Narrative',
    ComicTemplateCategory.diagonalAction => 'Diagonal Action',
    ComicTemplateCategory.borderlessLyric => 'Borderless',
    ComicTemplateCategory.closeupOverlayFx => 'Doujin & FX',
    ComicTemplateCategory.webtoonScroll => 'Webtoon Scroll',
    ComicTemplateCategory.multiLayerOverlay => 'Multi-Layer Overlay',
    ComicTemplateCategory.spreadPanorama => 'Spread Panorama',
  };

  static ComicTemplateCategory fromId(String? value) {
    for (final cat in ComicTemplateCategory.values) {
      if (cat.id == value || cat.name == value) return cat;
    }
    return ComicTemplateCategory.basicGrid;
  }

  static ComicTemplateCategory fromName(String? value) => fromId(value);
}

/// 漫画画布交互工具。
enum ComicTool {
  select,
  cut,
  rectangle,
  overlay,
  bubble,
  text,
  sticker,
  brush,
  eraser,
  hand,
  zoom;

  static ComicTool fromName(String? value) {
    return ComicTool.values.asNameMap()[value] ?? ComicTool.select;
  }
}

/// 21 种内置漫画对话框气泡预设。
enum ComicSpeechBubblePreset {
  speech('speech', '对白', 'Speech', Rect.fromLTWH(0.16, 0.14, 0.68, 0.56)),
  speechRight(
    'speech-right',
    '右侧对白',
    'Right speech',
    Rect.fromLTWH(0.16, 0.14, 0.68, 0.56),
  ),
  ellipse('ellipse', '椭圆', 'Oval', Rect.fromLTWH(0.16, 0.2, 0.68, 0.6)),
  roundBox(
    'round-box',
    '圆角对白',
    'Rounded speech',
    Rect.fromLTWH(0.13, 0.14, 0.74, 0.55),
  ),
  caption(
    'caption',
    '旁白方框',
    'Caption',
    Rect.fromLTWH(0.1, 0.12, 0.8, 0.76),
  ),
  thought('thought', '思考', 'Thought', Rect.fromLTWH(0.2, 0.15, 0.6, 0.5)),
  cloud('cloud', '云朵', 'Cloud', Rect.fromLTWH(0.2, 0.2, 0.6, 0.6)),
  shout('shout', '喊叫', 'Shout', Rect.fromLTWH(0.22, 0.23, 0.56, 0.54)),
  impact('impact', '爆发', 'Impact', Rect.fromLTWH(0.24, 0.26, 0.52, 0.48)),
  whisper(
    'whisper',
    '悄悄话',
    'Whisper',
    Rect.fromLTWH(0.16, 0.14, 0.68, 0.56),
  ),
  speed(
    'speed',
    '速度线',
    'Speed lines',
    Rect.fromLTWH(0.24, 0.24, 0.52, 0.52),
  ),
  electric(
    'electric',
    '电波',
    'Electric',
    Rect.fromLTWH(0.2, 0.18, 0.6, 0.54),
  ),
  jaggySmall(
    'jaggy-small',
    '尖角窄框',
    'Narrow jagged',
    Rect.fromLTWH(0.25, 0.2, 0.5, 0.6),
    aspectRatio: 0.72,
  ),
  jaggyWide(
    'jaggy-wide',
    '弧边尖角',
    'Curved jagged',
    Rect.fromLTWH(0.2, 0.22, 0.6, 0.56),
    aspectRatio: 0.9,
  ),
  vibration(
    'vibration',
    '颤抖波纹',
    'Trembling',
    Rect.fromLTWH(0.2, 0.17, 0.6, 0.66),
    aspectRatio: 0.78,
  ),
  mumble(
    'mumble',
    '喃喃细语',
    'Mumble',
    Rect.fromLTWH(0.24, 0.14, 0.52, 0.72),
    aspectRatio: 0.48,
  ),
  announcement(
    'announcement',
    '宣告',
    'Announcement',
    Rect.fromLTWH(0.24, 0.25, 0.52, 0.51),
    aspectRatio: 0.95,
  ),
  whisperOval(
    'whisper-oval',
    '虚线低语',
    'Dotted whisper',
    Rect.fromLTWH(0.2, 0.15, 0.6, 0.7),
    aspectRatio: 0.7,
  ),
  burstFine(
    'burst-fine',
    '细芒爆发',
    'Fine burst',
    Rect.fromLTWH(0.35, 0.35, 0.3, 0.3),
    aspectRatio: 1.0,
  ),
  jaggedStar(
    'jagged-star',
    '不规则锯齿',
    'Jagged star',
    Rect.fromLTWH(0.24, 0.24, 0.52, 0.52),
    aspectRatio: 1.0,
  ),
  speedOval(
    'speed-oval',
    '椭圆集中线',
    'Oval focus lines',
    Rect.fromLTWH(0.28, 0.26, 0.44, 0.48),
    aspectRatio: 0.85,
  );

  const ComicSpeechBubblePreset(
    this.id,
    this.nameZh,
    this.nameEn,
    this.textBox, {
    this.aspectRatio = 4 / 3,
  });

  final String id;
  final String nameZh;
  final String nameEn;
  final Rect textBox;
  final double aspectRatio;

  bool get hasSpeedLines =>
      this == ComicSpeechBubblePreset.speed ||
      this == ComicSpeechBubblePreset.speedOval;

  bool get isDashed =>
      this == ComicSpeechBubblePreset.whisper ||
      this == ComicSpeechBubblePreset.whisperOval;

  static ComicSpeechBubblePreset fromId(String? id) {
    for (final preset in ComicSpeechBubblePreset.values) {
      if (preset.id == id || preset.name == id) return preset;
    }
    return ComicSpeechBubblePreset.speech;
  }
}
