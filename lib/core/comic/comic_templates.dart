import 'dart:math' as math;
import 'dart:ui';

import 'package:uuid/uuid.dart';

import '../../data/models/comic/comic_models.dart';
import 'comic_geometry.dart';

const _uuid = Uuid();

ComicTemplatePanel _r(
  double x,
  double y,
  double w,
  double h, {
  double bw = comicDefaultFrameWidth,
  bool ov = false,
  String? layerName,
  double opacity = 1.0,
}) => ComicTemplatePanel(
  points: [
    Offset(x, y),
    Offset(x + w, y),
    Offset(x + w, y + h),
    Offset(x, y + h),
  ],
  type: ov ? ComicPanelType.overlay : ComicPanelType.normal,
  borderWidth: bw,
  layerName: layerName,
  defaultOpacity: opacity,
);

ComicTemplatePanel _p(
  List<List<double>> coords, {
  double bw = comicDefaultFrameWidth,
  bool ov = false,
  String? layerName,
  double opacity = 1.0,
}) => ComicTemplatePanel(
  points: coords.map((c) => Offset(c[0], c[1])).toList(),
  type: ov ? ComicPanelType.overlay : ComicPanelType.normal,
  borderWidth: bw,
  layerName: layerName,
  defaultOpacity: opacity,
);

List<ComicTemplatePanel> _rows(
  List<double> heights,
  List<List<double>> cols, {
  double bw = comicDefaultFrameWidth,
}) {
  final result = <ComicTemplatePanel>[];
  var y = 0.0;
  for (var r = 0; r < heights.length; r++) {
    final h = heights[r];
    var x = 0.0;
    for (final w in cols[r]) {
      result.add(_r(x, y, w, h, bw: bw));
      x += w;
    }
    y += h;
  }
  return result;
}

ComicTemplate _tpl(
  String id,
  String nameZh,
  String nameEn,
  ComicTemplateCategory category,
  List<ComicTemplatePanel> panels, {
  double gutter = comicDefaultGutter,
  bool isSpread = false,
  String descZh = '',
  List<String> tags = const [],
}) => ComicTemplate(
  id: id,
  nameZh: nameZh,
  nameEn: nameEn,
  category: category,
  panels: panels,
  gutter: gutter,
  isSpread: isSpread,
  descriptionZh: descZh,
  tags: tags,
);

/// 全部 96 套内置日漫分镜模板（覆盖 8 大创作场景分类，完整保留 NovelAI Local 原 28 套 + 扩容 68 套）。
final List<ComicTemplate> builtinComicTemplates = List.unmodifiable([
  // ==========================================================================
  // 分类 1：基础留白与常规均分 (basic_grid, 10 套)
  // ==========================================================================
  _tpl('blank', '单格留白', 'Single panel', ComicTemplateCategory.basicGrid, [
    _r(0, 0, 1, 1),
  ], descZh: '单图或自由切割起手'),
  _tpl(
    'two-horizontal',
    '双横格',
    'Two horizontal',
    ComicTemplateCategory.basicGrid,
    _rows([0.5, 0.5], [
      [1],
      [1],
    ]),
  ),
  _tpl(
    'two-vertical',
    '双竖格',
    'Two vertical',
    ComicTemplateCategory.basicGrid,
    _rows([1], [
      [0.5, 0.5],
    ]),
  ),
  _tpl(
    'three-horizontal',
    '三段叙事',
    'Three horizontal',
    ComicTemplateCategory.basicGrid,
    _rows([1 / 3, 1 / 3, 1 / 3], [
      [1],
      [1],
      [1],
    ]),
  ),
  _tpl(
    'three-vertical',
    '三列并行',
    'Three vertical',
    ComicTemplateCategory.basicGrid,
    _rows([1], [
      [1 / 3, 1 / 3, 1 / 3],
    ]),
  ),
  _tpl(
    'grid-four',
    '四格均分',
    'Four panel grid',
    ComicTemplateCategory.basicGrid,
    _rows([0.5, 0.5], [
      [0.5, 0.5],
      [0.5, 0.5],
    ]),
  ),
  _tpl(
    'grid-six',
    '六格叙事',
    'Six panel grid',
    ComicTemplateCategory.basicGrid,
    _rows([1 / 3, 1 / 3, 1 / 3], [
      [0.5, 0.5],
      [0.5, 0.5],
      [0.5, 0.5],
    ]),
  ),
  _tpl(
    'grid-nine',
    '九格节奏',
    'Nine panel grid',
    ComicTemplateCategory.basicGrid,
    _rows([1 / 3, 1 / 3, 1 / 3], [
      [1 / 3, 1 / 3, 1 / 3],
      [1 / 3, 1 / 3, 1 / 3],
      [1 / 3, 1 / 3, 1 / 3],
    ]),
  ),
  _tpl(
    'grid-eight',
    '八格紧凑',
    'Eight panel grid',
    ComicTemplateCategory.basicGrid,
    _rows([0.25, 0.25, 0.25, 0.25], [
      [0.5, 0.5],
      [0.5, 0.5],
      [0.5, 0.5],
      [0.5, 0.5],
    ]),
  ),
  _tpl(
    'grid-twelve',
    '十二格全览',
    'Twelve panel grid',
    ComicTemplateCategory.basicGrid,
    _rows([0.25, 0.25, 0.25, 0.25], [
      [1 / 3, 1 / 3, 1 / 3],
      [1 / 3, 1 / 3, 1 / 3],
      [1 / 3, 1 / 3, 1 / 3],
      [1 / 3, 1 / 3, 1 / 3],
    ]),
    descZh: '表情集或快剪蒙太奇',
  ),

  // ==========================================================================
  // 分类 2：四格与条漫节奏 (yonkoma_strip, 12 套)
  // ==========================================================================
  _tpl(
    'four-horizontal',
    '四段停顿',
    'Four horizontal',
    ComicTemplateCategory.yonkomaStrip,
    _rows([0.25, 0.25, 0.25, 0.25], [
      [1],
      [1],
      [1],
      [1],
    ]),
  ),
  _tpl(
    'yonkoma-classic',
    '日漫标准四格',
    'Classic 4-koma',
    ComicTemplateCategory.yonkomaStrip,
    [
      _r(0.12, 0.0, 0.76, 0.08),
      _r(0.12, 0.08, 0.76, 0.23),
      _r(0.12, 0.31, 0.76, 0.23),
      _r(0.12, 0.54, 0.76, 0.23),
      _r(0.12, 0.77, 0.76, 0.23),
    ],
    descZh: '顶标题栏 + 起承转合，两侧留白槽',
  ),
  _tpl(
    'yonkoma-dual',
    '双列双则四格',
    'Dual 4-koma',
    ComicTemplateCategory.yonkomaStrip,
    [
      for (var i = 0; i < 4; i++) _r(0.52, i * 0.25, 0.48, 0.25),
      for (var i = 0; i < 4; i++) _r(0.0, i * 0.25, 0.48, 0.25),
    ],
    descZh: '经典杂志双列两则四格同页',
  ),
  _tpl(
    'yonkoma-punchline',
    '起承转合·包袱放大',
    '4-koma punchline',
    ComicTemplateCategory.yonkomaStrip,
    _rows([0.20, 0.22, 0.22, 0.36], [
      [1],
      [1],
      [1],
      [1],
    ]),
  ),
  _tpl(
    'strip-five-beats',
    '五段呼吸纵条',
    'Five rhythm strips',
    ComicTemplateCategory.yonkomaStrip,
    _rows([0.16, 0.24, 0.16, 0.24, 0.20], [
      [1],
      [1],
      [1],
      [1],
      [1],
    ]),
  ),
  _tpl(
    'strip-establish-zoom',
    '全景引入·三连推进',
    'Establish & zoom',
    ComicTemplateCategory.yonkomaStrip,
    _rows([0.40, 0.20, 0.20, 0.20], [
      [1],
      [1],
      [1],
      [1],
    ]),
  ),
  _tpl(
    'strip-duo-talk',
    '双人交错四行',
    'Alternating dialogue',
    ComicTemplateCategory.yonkomaStrip,
    _rows([0.24, 0.26, 0.26, 0.24], [
      [1],
      [0.58, 0.42],
      [0.42, 0.58],
      [1],
    ]),
  ),
  _tpl(
    'strip-vertical-four',
    '四连竖切时光条',
    'Four vertical strips',
    ComicTemplateCategory.yonkomaStrip,
    [for (var i = 0; i < 4; i++) _r(i * 0.25, 0, 0.25, 1)],
  ),
  _tpl(
    'yonkoma-sidebar-wide',
    '四格·旁白立绘侧栏',
    '4-koma with sidebar',
    ComicTemplateCategory.yonkomaStrip,
    [
      _r(0, 0, 0.24, 1, bw: 0),
      for (var i = 0; i < 4; i++) _r(0.24, i * 0.25, 0.76, 0.25),
    ],
  ),
  _tpl(
    'strip-crescendo-4',
    '四格渐大蓄力',
    'Crescendo four',
    ComicTemplateCategory.yonkomaStrip,
    _rows([0.15, 0.20, 0.27, 0.38], [
      [1],
      [1],
      [1],
      [1],
    ]),
  ),
  _tpl(
    'strip-decrescendo-4',
    '四格渐小余韵',
    'Decrescendo four',
    ComicTemplateCategory.yonkomaStrip,
    _rows([0.38, 0.27, 0.20, 0.15], [
      [1],
      [1],
      [1],
      [1],
    ]),
  ),
  _tpl(
    'strip-three-split-mid',
    '三段·中行三连快切',
    'Mid triple cut',
    ComicTemplateCategory.yonkomaStrip,
    _rows([0.32, 0.30, 0.38], [
      [1],
      [1 / 3, 1 / 3, 1 / 3],
      [1],
    ]),
  ),

  // ==========================================================================
  // 分类 3：电影感主镜头与特写 (hero_cinematic, 14 套)
  // ==========================================================================
  _tpl(
    'hero-top',
    '上方主镜头',
    'Top hero',
    ComicTemplateCategory.heroCinematic,
    _rows([0.62, 0.38], [
      [1],
      [0.5, 0.5],
    ]),
  ),
  _tpl(
    'hero-bottom',
    '下方主镜头',
    'Bottom hero',
    ComicTemplateCategory.heroCinematic,
    _rows([0.38, 0.62], [
      [0.5, 0.5],
      [1],
    ]),
  ),
  _tpl(
    'hero-left',
    '左侧主镜头',
    'Left hero',
    ComicTemplateCategory.heroCinematic,
    [_r(0, 0, 0.62, 1), _r(0.62, 0, 0.38, 0.5), _r(0.62, 0.5, 0.38, 0.5)],
  ),
  _tpl(
    'hero-right',
    '右侧主镜头',
    'Right hero',
    ComicTemplateCategory.heroCinematic,
    [_r(0, 0, 0.38, 0.5), _r(0, 0.5, 0.38, 0.5), _r(0.38, 0, 0.62, 1)],
  ),
  _tpl(
    'cinematic',
    '宽景与特写',
    'Scene and closeups',
    ComicTemplateCategory.heroCinematic,
    _rows([0.24, 0.52, 0.24], [
      [1],
      [0.35, 0.65],
      [1],
    ]),
  ),
  _tpl(
    'opening-panorama',
    '开场全景',
    'Opening panorama',
    ComicTemplateCategory.heroCinematic,
    _rows([0.30, 0.35, 0.35], [
      [1],
      [0.5, 0.5],
      [0.5, 0.5],
    ]),
  ),
  _tpl(
    'closing-panorama',
    '结尾全景',
    'Closing panorama',
    ComicTemplateCategory.heroCinematic,
    _rows([0.35, 0.35, 0.30], [
      [0.5, 0.5],
      [0.5, 0.5],
      [1],
    ]),
  ),
  _tpl(
    'hero-right-tall3',
    '右侧大立绘·左三格',
    'Right tall hero + 3',
    ComicTemplateCategory.heroCinematic,
    [
      _r(0.45, 0, 0.55, 1),
      _r(0, 0, 0.45, 1 / 3),
      _r(0, 1 / 3, 0.45, 1 / 3),
      _r(0, 2 / 3, 0.45, 1 / 3),
    ],
  ),
  _tpl(
    'hero-left-tall3',
    '左侧大立绘·右三格',
    'Left tall hero + 3',
    ComicTemplateCategory.heroCinematic,
    [
      _r(0, 0, 0.55, 1),
      _r(0.55, 0, 0.45, 1 / 3),
      _r(0.55, 1 / 3, 0.45, 1 / 3),
      _r(0.55, 2 / 3, 0.45, 1 / 3),
    ],
  ),
  _tpl(
    'cinema-letterbox-hero',
    '宽银幕主镜·上下双格',
    'Letterbox hero',
    ComicTemplateCategory.heroCinematic,
    _rows([0.28, 0.44, 0.28], [
      [0.6, 0.4],
      [1],
      [0.4, 0.6],
    ]),
  ),
  _tpl(
    'hero-l-shape-corner',
    '顶引入·右下主画',
    'L-corner hero',
    ComicTemplateCategory.heroCinematic,
    [
      _r(0, 0, 1, 0.32),
      _r(0, 0.32, 0.36, 0.34),
      _r(0, 0.66, 0.36, 0.34),
      _r(0.36, 0.32, 0.64, 0.68),
    ],
  ),
  _tpl(
    'hero-top-triple',
    '顶主镜+底三连反打',
    'Top hero + triple',
    ComicTemplateCategory.heroCinematic,
    _rows([0.64, 0.36], [
      [1],
      [1 / 3, 1 / 3, 1 / 3],
    ]),
  ),
  _tpl(
    'hero-bottom-triple',
    '顶三连铺垫+底主镜',
    'Triple + bottom hero',
    ComicTemplateCategory.heroCinematic,
    _rows([0.36, 0.64], [
      [1 / 3, 1 / 3, 1 / 3],
      [1],
    ]),
  ),
  _tpl(
    'hero-corner-wrap',
    '右上大镜·L形环绕',
    'Corner wrap hero',
    ComicTemplateCategory.heroCinematic,
    [
      _r(0.36, 0, 0.64, 0.66),
      _r(0, 0, 0.36, 0.33),
      _r(0, 0.33, 0.36, 0.33),
      _r(0, 0.66, 0.5, 0.34),
      _r(0.5, 0.66, 0.5, 0.34),
    ],
  ),

  // ==========================================================================
  // 分类 4：日漫剧情推进与情绪节拍 (manga_narrative, 14 套)
  // ==========================================================================
  _tpl(
    'five-beats',
    '五格推进',
    'Five beats',
    ComicTemplateCategory.mangaNarrative,
    _rows([0.28, 0.44, 0.28], [
      [0.5, 0.5],
      [1],
      [0.5, 0.5],
    ]),
  ),
  _tpl(
    'six-alternating',
    '错位六格',
    'Alternating six',
    ComicTemplateCategory.mangaNarrative,
    _rows([0.30, 0.40, 0.30], [
      [0.35, 0.65],
      [0.65, 0.35],
      [0.40, 0.60],
    ]),
  ),
  _tpl(
    'tall-center',
    '中央长镜头',
    'Tall center',
    ComicTemplateCategory.mangaNarrative,
    [
      _r(0, 0, 0.25, 0.5),
      _r(0, 0.5, 0.25, 0.5),
      _r(0.25, 0, 0.5, 1),
      _r(0.75, 0, 0.25, 0.5),
      _r(0.75, 0.5, 0.25, 0.5),
    ],
  ),
  _tpl(
    'manga-classic-5',
    '日漫王道五格',
    'Classic manga 5',
    ComicTemplateCategory.mangaNarrative,
    _rows([0.30, 0.36, 0.34], [
      [0.42, 0.58],
      [1],
      [0.58, 0.42],
    ]),
  ),
  _tpl(
    'manga-dialogue-5',
    '双人交锋五格',
    'Dialogue clash 5',
    ComicTemplateCategory.mangaNarrative,
    [
      _r(0, 0, 1, 0.24),
      _r(0.55, 0.24, 0.45, 0.48),
      _r(0, 0.24, 0.55, 0.24),
      _r(0, 0.48, 0.55, 0.24),
      _r(0, 0.72, 1, 0.28),
    ],
  ),
  _tpl(
    'manga-reaction-6',
    '六格情绪递进',
    'Reaction progression 6',
    ComicTemplateCategory.mangaNarrative,
    _rows([0.22, 0.28, 0.50], [
      [1],
      [0.34, 0.33, 0.33],
      [0.62, 0.38],
    ]),
  ),
  _tpl(
    'manga-seven-dense',
    '七格高密剧情',
    'Dense story 7',
    ComicTemplateCategory.mangaNarrative,
    _rows([0.25, 0.25, 0.25, 0.25], [
      [0.4, 0.6],
      [0.6, 0.4],
      [0.5, 0.5],
      [1],
    ]),
  ),
  _tpl(
    'manga-whisper-pause',
    '三格留白静默',
    'Quiet pause 3',
    ComicTemplateCategory.mangaNarrative,
    [
      _r(0.54, 0, 0.46, 0.56),
      _r(0, 0.16, 0.50, 0.40),
      _r(0, 0.60, 1, 0.40),
    ],
    descZh: '左上留白可放内心独白',
  ),
  _tpl(
    'manga-flashback-rows',
    '闪回三切条+现实',
    'Flashback strips',
    ComicTemplateCategory.mangaNarrative,
    _rows([0.14, 0.14, 0.14, 0.58], [
      [1],
      [1],
      [1],
      [0.45, 0.55],
    ]),
  ),
  _tpl(
    'manga-staircase-5',
    '错层五格（无十字缝）',
    'Staircase 5',
    ComicTemplateCategory.mangaNarrative,
    [
      _r(0, 0, 0.42, 0.54),
      _r(0, 0.54, 0.42, 0.46),
      _r(0.42, 0, 0.58, 0.34),
      _r(0.42, 0.34, 0.58, 0.34),
      _r(0.42, 0.68, 0.58, 0.32),
    ],
  ),
  _tpl(
    'manga-climax-reveal',
    '四小格铺垫·底大揭晓',
    'Four setup + reveal',
    ComicTemplateCategory.mangaNarrative,
    _rows([0.22, 0.22, 0.56], [
      [0.5, 0.5],
      [0.5, 0.5],
      [1],
    ]),
  ),
  _tpl(
    'manga-asymmetric-4',
    '黄金错缝四格',
    'Asymmetric four',
    ComicTemplateCategory.mangaNarrative,
    _rows([0.44, 0.56], [
      [0.62, 0.38],
      [0.38, 0.62],
    ]),
  ),
  _tpl(
    'manga-trio-tall-top',
    '顶双高格+底双横条',
    'Tall duo + strips',
    ComicTemplateCategory.mangaNarrative,
    _rows([0.56, 0.22, 0.22], [
      [0.46, 0.54],
      [1],
      [1],
    ]),
  ),
  _tpl(
    'manga-six-story-rtl',
    '日漫商业六格',
    'Commercial manga 6',
    ComicTemplateCategory.mangaNarrative,
    _rows([0.30, 0.38, 0.32], [
      [0.48, 0.52],
      [0.32, 0.68],
      [0.56, 0.44],
    ]),
  ),

  // ==========================================================================
  // 分类 5：斜切冲击与动作张力 (diagonal_action, 14 套)
  // ==========================================================================
  _tpl(
    'diagonal-duo',
    '斜切双格',
    'Diagonal duo',
    ComicTemplateCategory.diagonalAction,
    [
      _p([[0, 0], [1, 0], [1, 0.35], [0, 0.65]]),
      _p([[0, 0.65], [1, 0.35], [1, 1], [0, 1]]),
    ],
  ),
  _tpl(
    'diagonal-action',
    '斜向动作',
    'Diagonal action',
    ComicTemplateCategory.diagonalAction,
    [
      _p([[0, 0], [0.7, 0], [0.3, 1], [0, 1]]),
      _p([[0.7, 0], [1, 0], [1, 1], [0.3, 1]]),
    ],
  ),
  _tpl(
    'diagonal-three',
    '三段斜切',
    'Three diagonal beats',
    ComicTemplateCategory.diagonalAction,
    [
      _p([[0, 0], [1, 0], [1, 0.2], [0, 0.42]]),
      _p([[0, 0.42], [1, 0.2], [1, 0.68], [0, 0.8]]),
      _p([[0, 0.8], [1, 0.68], [1, 1], [0, 1]]),
    ],
  ),
  _tpl(
    'diagonal-opening',
    '斜格开场',
    'Diagonal opening',
    ComicTemplateCategory.diagonalAction,
    [
      _p([[0, 0], [0.65, 0], [0.4, 0.55], [0, 0.55]]),
      _p([[0.65, 0], [1, 0], [1, 0.55], [0.4, 0.55]]),
      _r(0, 0.55, 1, 0.45),
    ],
  ),
  _tpl(
    'diagonal-ending',
    '斜格收束',
    'Diagonal ending',
    ComicTemplateCategory.diagonalAction,
    [
      _r(0, 0, 1, 0.45),
      _p([[0, 0.45], [0.6, 0.45], [0.35, 1], [0, 1]]),
      _p([[0.6, 0.45], [1, 0.45], [1, 1], [0.35, 1]]),
    ],
  ),
  _tpl(
    'triangle-impact',
    '三角冲击',
    'Triangle impact',
    ComicTemplateCategory.diagonalAction,
    [
      _p([[0, 0], [1, 0], [0.5, 0.6]]),
      _p([[0, 0], [0.5, 0.6], [0, 1]]),
      _p([[1, 0], [1, 1], [0.5, 0.6]]),
      _p([[0, 1], [0.5, 0.6], [1, 1]]),
    ],
  ),
  _tpl(
    'slash-center-cut',
    '一刀斜劈三格',
    'Center slash 3',
    ComicTemplateCategory.diagonalAction,
    [
      _p([[0, 0], [1, 0], [1, 0.22], [0, 0.42]]),
      _p([[0, 0.42], [1, 0.22], [1, 0.58], [0, 0.78]]),
      _p([[0, 0.78], [1, 0.58], [1, 1], [0, 1]]),
    ],
  ),
  _tpl(
    'v-burst-four',
    'V 字下压冲击',
    'V-burst four',
    ComicTemplateCategory.diagonalAction,
    [
      _p([[0, 0], [1, 0], [0.5, 0.38]]),
      _p([[0, 0], [0.5, 0.38], [0.38, 1], [0, 1]]),
      _p([[1, 0], [1, 1], [0.62, 1], [0.5, 0.38]]),
      _p([[0.5, 0.38], [0.62, 1], [0.38, 1]]),
    ],
  ),
  _tpl(
    'diagonal-cross-clash',
    '对峙双斜四格',
    'Diagonal clash 4',
    ComicTemplateCategory.diagonalAction,
    [
      _r(0, 0, 1, 0.22),
      _p([[0, 0.22], [0.58, 0.22], [0.42, 0.72], [0, 0.72]]),
      _p([[0.58, 0.22], [1, 0.22], [1, 0.72], [0.42, 0.72]]),
      _r(0, 0.72, 1, 0.28),
    ],
  ),
  _tpl(
    'shatter-radial-5',
    '中心爆裂五格',
    'Radial shatter 5',
    ComicTemplateCategory.diagonalAction,
    [
      _p([[0, 0], [1, 0], [0.70, 0.30], [0.30, 0.34]]),
      _p([[1, 0], [1, 1], [0.74, 0.68], [0.70, 0.30]]),
      _p([[0.26, 0.70], [0.74, 0.68], [1, 1], [0, 1]]),
      _p([[0, 0], [0.30, 0.34], [0.26, 0.70], [0, 1]]),
      _p([[0.30, 0.34], [0.70, 0.30], [0.74, 0.68], [0.26, 0.70]]),
    ],
  ),
  _tpl(
    'diagonal-z-lightning',
    'Z 字闪电四格',
    'Z-lightning 4',
    ComicTemplateCategory.diagonalAction,
    [
      _p([[0, 0], [1, 0], [1, 0.28], [0, 0.44]]),
      _p([[0, 0.44], [0.56, 0.35], [0.42, 0.72], [0, 0.78]]),
      _p([[0.56, 0.35], [1, 0.28], [1, 0.66], [0.42, 0.72]]),
      _p([[0, 0.78], [1, 0.66], [1, 1], [0, 1]]),
    ],
  ),
  _tpl(
    'diagonal-wedge-burst',
    '楔形突刺三格',
    'Wedge thrust 3',
    ComicTemplateCategory.diagonalAction,
    [
      _p([[0, 0], [0.78, 0], [0.22, 0.50], [0, 0.50]]),
      _p([[0.78, 0], [1, 0], [1, 1], [0.22, 0.50]]),
      _p([[0, 0.50], [0.22, 0.50], [1, 1], [0, 1]]),
    ],
  ),
  _tpl(
    'diagonal-twin-slashes',
    '双斜斩五格',
    'Twin slashes 5',
    ComicTemplateCategory.diagonalAction,
    [
      _p([[0, 0], [1, 0], [1, 0.20], [0, 0.32]]),
      _p([[0, 0.32], [1, 0.20], [1, 0.44], [0, 0.56]]),
      _p([[0, 0.56], [1, 0.44], [1, 0.68], [0, 0.80]]),
      _p([[0, 0.80], [0.52, 0.74], [0.48, 1], [0, 1]]),
      _p([[0.52, 0.74], [1, 0.68], [1, 1], [0.48, 1]]),
    ],
  ),
  _tpl(
    'radial-speed-focus-4',
    '偏心放射四格',
    'Off-center radial 4',
    ComicTemplateCategory.diagonalAction,
    [
      _p([[0, 0], [1, 0], [0.38, 0.48]]),
      _p([[1, 0], [1, 1], [0.38, 0.48]]),
      _p([[0.38, 0.48], [1, 1], [0, 1]]),
      _p([[0, 0], [0.38, 0.48], [0, 1]]),
    ],
  ),

  // ==========================================================================
  // 分类 6：无框出血与抒情/回忆演出 (borderless_lyric, 8 套)
  // ==========================================================================
  _tpl(
    'borderless',
    '无框整页',
    'Borderless page',
    ComicTemplateCategory.borderlessLyric,
    [_r(0, 0, 1, 1, bw: 0)],
  ),
  _tpl(
    'borderless-pair',
    '无框双景',
    'Borderless pair',
    ComicTemplateCategory.borderlessLyric,
    _rows([0.6, 0.4], [
      [1],
      [1],
    ], bw: 0),
  ),
  _tpl(
    'open-hero',
    '无框主镜头',
    'Open hero',
    ComicTemplateCategory.borderlessLyric,
    [_r(0, 0, 1, 0.65, bw: 0), _r(0, 0.65, 0.5, 0.35), _r(0.5, 0.65, 0.5, 0.35)],
  ),
  _tpl(
    'lyric-floating-two',
    '留白浮岛双格',
    'Floating lyric duo',
    ComicTemplateCategory.borderlessLyric,
    [_r(0.08, 0.08, 0.54, 0.42), _r(0.38, 0.54, 0.54, 0.38)],
    gutter: 0,
  ),
  _tpl(
    'lyric-bleed-top-fade',
    '顶满版出血+底三回忆',
    'Bleed top + 3 memories',
    ComicTemplateCategory.borderlessLyric,
    [
      _r(0, 0, 1, 0.68, bw: 0),
      _r(0.04, 0.72, 0.28, 0.24, bw: 2),
      _r(0.36, 0.72, 0.28, 0.24, bw: 2),
      _r(0.68, 0.72, 0.28, 0.24, bw: 2),
    ],
    gutter: 0,
  ),
  _tpl(
    'flashback-diagonal-bleed',
    '回想斜切无框组',
    'Diagonal flashback',
    ComicTemplateCategory.borderlessLyric,
    [
      _p([[0, 0], [1, 0], [1, 0.30], [0, 0.44]], bw: 0),
      _p([[0, 0.44], [1, 0.30], [1, 0.68], [0, 0.80]], bw: 0),
      _p([[0, 0.80], [1, 0.68], [1, 1], [0, 1]], bw: 0),
    ],
  ),
  _tpl(
    'lyric-open-right-column',
    '出血大立绘+左双浮框',
    'Open portrait + 2 floats',
    ComicTemplateCategory.borderlessLyric,
    [
      _r(0, 0, 1, 1, bw: 0),
      _r(0.05, 0.08, 0.42, 0.38, bw: 2, ov: true),
      _r(0.05, 0.52, 0.42, 0.38, bw: 2, ov: true),
    ],
    gutter: 0,
  ),
  _tpl(
    'lyric-horizon-triptych',
    '三段宽银幕空镜',
    'Horizon triptych',
    ComicTemplateCategory.borderlessLyric,
    [
      _r(0, 0.06, 1, 0.26, bw: 0),
      _r(0, 0.37, 1, 0.26, bw: 0),
      _r(0, 0.68, 1, 0.26, bw: 0),
    ],
    gutter: 0,
  ),

  // ==========================================================================
  // 分类 7：本子与情绪特写演出 (closeup_overlay_fx, 16 套)
  // ==========================================================================
  _tpl(
    'bleed-inset-corner',
    '满版主图+角部画中画',
    'Bleed + corner inset',
    ComicTemplateCategory.closeupOverlayFx,
    [
      _r(0, 0, 1, 1, bw: 0),
      _r(0.56, 0.64, 0.40, 0.32, bw: 3, ov: true),
    ],
    gutter: 0,
  ),
  _tpl(
    'bleed-dual-insets',
    '满版高潮+双叠格特写',
    'Bleed + dual insets',
    ComicTemplateCategory.closeupOverlayFx,
    [
      _r(0, 0, 1, 1, bw: 0),
      _r(0.58, 0.04, 0.38, 0.28, bw: 3, ov: true),
      _r(0.04, 0.66, 0.42, 0.30, bw: 3, ov: true),
    ],
    gutter: 0,
  ),
  _tpl(
    'eye-strip-focus',
    '眼神切条+开放主画',
    'Eye strip + open hero',
    ComicTemplateCategory.closeupOverlayFx,
    [
      _r(0, 0, 1, 0.16),
      _r(0, 0.16, 1, 0.58, bw: 0),
      _r(0, 0.74, 0.5, 0.26),
      _r(0.5, 0.74, 0.5, 0.26),
    ],
  ),
  _tpl(
    'triple-closeup-strips',
    '三连表情切条+满版底',
    'Triple closeup strips',
    ComicTemplateCategory.closeupOverlayFx,
    [
      _r(0, 0, 1, 1, bw: 0),
      _r(0.06, 0.05, 0.88, 0.13, bw: 3, ov: true),
      _r(0.06, 0.21, 0.88, 0.13, bw: 3, ov: true),
      _r(0.06, 0.37, 0.88, 0.13, bw: 3, ov: true),
    ],
    gutter: 0,
  ),
  _tpl(
    'center-spotlight-overlay',
    '四格底+中心破格叠框',
    'Center spotlight overlay',
    ComicTemplateCategory.closeupOverlayFx,
    [
      ..._rows([0.5, 0.5], [
        [0.5, 0.5],
        [0.5, 0.5],
      ]),
      _r(0.22, 0.24, 0.56, 0.52, bw: 4, ov: true),
    ],
  ),
  _tpl(
    'vertical-strip-overlay',
    '满版底+左侧三连演进',
    'Bleed + 3 side overlays',
    ComicTemplateCategory.closeupOverlayFx,
    [
      _r(0, 0, 1, 1, bw: 0),
      _r(0.04, 0.06, 0.32, 0.26, bw: 3, ov: true),
      _r(0.04, 0.36, 0.32, 0.26, bw: 3, ov: true),
      _r(0.04, 0.66, 0.32, 0.26, bw: 3, ov: true),
    ],
    gutter: 0,
  ),
  _tpl(
    'diagonal-cutin-overlay',
    '满版底+斜切 Cut-in',
    'Diagonal cut-in overlay',
    ComicTemplateCategory.closeupOverlayFx,
    [
      _r(0, 0, 1, 1, bw: 0),
      _p([[0, 0.36], [1, 0.26], [1, 0.44], [0, 0.54]], bw: 3, ov: true),
    ],
    gutter: 0,
  ),
  _tpl(
    'closeup-four-eyes-ladder',
    '四连眼神阶梯+满版底',
    'Four eye-strip ladder',
    ComicTemplateCategory.closeupOverlayFx,
    [
      _r(0, 0, 1, 1, bw: 0),
      _r(0.04, 0.04, 0.68, 0.10, bw: 3, ov: true),
      _r(0.28, 0.16, 0.68, 0.10, bw: 3, ov: true),
      _r(0.04, 0.28, 0.68, 0.10, bw: 3, ov: true),
      _r(0.28, 0.40, 0.68, 0.10, bw: 3, ov: true),
    ],
    gutter: 0,
  ),
  _tpl(
    'closeup-vertical-escalate-4',
    '竖条四连渐进反应',
    'Escalating vertical 4',
    ComicTemplateCategory.closeupOverlayFx,
    [
      _r(0, 0, 0.16, 1),
      _r(0.16, 0, 0.20, 1),
      _r(0.36, 0, 0.26, 1),
      _r(0.62, 0, 0.38, 1),
    ],
  ),
  _tpl(
    'closeup-nested-pip',
    '大小画中画双重叠格',
    'Nested double PiP',
    ComicTemplateCategory.closeupOverlayFx,
    [
      _r(0, 0, 1, 1, bw: 0),
      _r(0.42, 0.44, 0.54, 0.52, bw: 3, ov: true),
      _r(0.06, 0.66, 0.42, 0.28, bw: 3, ov: true),
    ],
    gutter: 0,
  ),
  _tpl(
    'climax-shatter-bleed-hero',
    '高潮失神破格大主镜',
    'Climax bleed hero',
    ComicTemplateCategory.closeupOverlayFx,
    [
      _r(0, 0, 1 / 3, 0.24),
      _r(1 / 3, 0, 1 / 3, 0.24),
      _r(2 / 3, 0, 1 / 3, 0.24),
      _r(0, 0.24, 1, 0.76, bw: 0),
      _r(0.60, 0.66, 0.36, 0.30, bw: 4, ov: true),
    ],
  ),
  _tpl(
    'closeup-center-radial-burst',
    '中心菱形破格聚焦',
    'Diamond center focus',
    ComicTemplateCategory.closeupOverlayFx,
    [
      ..._rows([0.5, 0.5], [
        [0.5, 0.5],
        [0.5, 0.5],
      ]),
      _p([[0.50, 0.18], [0.82, 0.50], [0.50, 0.82], [0.18, 0.50]], bw: 4, ov: true),
    ],
  ),
  _tpl(
    'closeup-dual-vertical-split-pip',
    '双竖对切+上下横贯特写',
    'Split + dual strips',
    ComicTemplateCategory.closeupOverlayFx,
    [
      _r(0, 0, 0.5, 1),
      _r(0.5, 0, 0.5, 1),
      _r(0.06, 0.06, 0.88, 0.15, bw: 3, ov: true),
      _r(0.06, 0.79, 0.88, 0.15, bw: 3, ov: true),
    ],
  ),
  _tpl(
    'closeup-heartbeat-three-overlay',
    '满版底+三连递增叠格',
    'Heartbeat growing 3',
    ComicTemplateCategory.closeupOverlayFx,
    [
      _r(0, 0, 1, 1, bw: 0),
      _r(0.66, 0.06, 0.30, 0.20, bw: 3, ov: true),
      _r(0.60, 0.30, 0.36, 0.26, bw: 3, ov: true),
      _r(0.52, 0.60, 0.44, 0.34, bw: 4, ov: true),
    ],
    gutter: 0,
  ),
  _tpl(
    'closeup-tilt-memory-stack',
    '斜倾叠卡迷离演出',
    'Tilted memory cards',
    ComicTemplateCategory.closeupOverlayFx,
    [
      _r(0, 0, 1, 1, bw: 0),
      _p([[0.06, 0.08], [0.56, 0.04], [0.59, 0.42], [0.09, 0.46]], bw: 3, ov: true),
      _p([[0.42, 0.50], [0.94, 0.54], [0.90, 0.94], [0.38, 0.90]], bw: 3, ov: true),
    ],
    gutter: 0,
  ),
  _tpl(
    'closeup-side-whisper-focus',
    '满版特写+五连侧切条',
    'Bleed + 5 side strips',
    ComicTemplateCategory.closeupOverlayFx,
    [
      _r(0, 0, 1, 1, bw: 0),
      for (var i = 0; i < 5; i++)
        _r(0.03, 0.05 + i * 0.185, 0.26, 0.16, bw: 3, ov: true),
    ],
    gutter: 0,
  ),

  // ==========================================================================
  // 分类 8：跨页 / 双页大场面 (spread_panorama, 8 套)
  // ==========================================================================
  _tpl(
    'spread-full-bleed',
    '跨页震撼满版',
    'Spread full bleed',
    ComicTemplateCategory.spreadPanorama,
    [_r(0, 0, 1, 1, bw: 0)],
    isSpread: true,
    gutter: 0,
  ),
  _tpl(
    'spread-hero-with-sidebar',
    '跨页主景+缘边三连',
    'Spread hero + 3 sidebar',
    ComicTemplateCategory.spreadPanorama,
    [
      _r(0.24, 0, 0.76, 1, bw: 0),
      _r(0, 0, 0.24, 1 / 3),
      _r(0, 1 / 3, 0.24, 1 / 3),
      _r(0, 2 / 3, 0.24, 1 / 3),
    ],
    isSpread: true,
  ),
  _tpl(
    'spread-panoramic-ribbon',
    '跨页横贯长卷',
    'Spread panoramic ribbon',
    ComicTemplateCategory.spreadPanorama,
    _rows([0.26, 0.46, 0.28], [
      [0.25, 0.25, 0.25, 0.25],
      [1],
      [0.35, 0.30, 0.35],
    ]),
    isSpread: true,
  ),
  _tpl(
    'spread-climax-inset',
    '跨页满版+双侧叠格',
    'Spread bleed + 2 insets',
    ComicTemplateCategory.spreadPanorama,
    [
      _r(0, 0, 1, 1, bw: 0),
      _r(0.72, 0.05, 0.24, 0.32, bw: 3, ov: true),
      _r(0.04, 0.60, 0.26, 0.35, bw: 3, ov: true),
    ],
    isSpread: true,
    gutter: 0,
  ),
  _tpl(
    'spread-diagonal-clash',
    '跨页对冲大激战',
    'Spread diagonal clash',
    ComicTemplateCategory.spreadPanorama,
    [
      _p([[0, 0], [0.56, 0], [0.44, 1], [0, 1]]),
      _p([[0.56, 0], [1, 0], [1, 1], [0.44, 1]]),
      _r(0.37, 0.30, 0.26, 0.40, bw: 4, ov: true),
    ],
    isSpread: true,
  ),
  _tpl(
    'spread-asymmetric-duo',
    '跨页右溢大立绘',
    'Spread asymmetric overflow',
    ComicTemplateCategory.spreadPanorama,
    [
      _r(0, 0, 0.48, 0.62),
      _r(0, 0.62, 0.48, 0.38),
      _r(0.48, 0, 0.52, 1, bw: 0),
    ],
    isSpread: true,
  ),
  _tpl(
    'spread-center-gate-5',
    '跨页中轴大门幅',
    'Spread center gate 5',
    ComicTemplateCategory.spreadPanorama,
    [
      _r(0, 0, 0.24, 0.5),
      _r(0, 0.5, 0.24, 0.5),
      _r(0.24, 0, 0.52, 1, bw: 0),
      _r(0.76, 0, 0.24, 0.5),
      _r(0.76, 0.5, 0.24, 0.5),
    ],
    isSpread: true,
  ),
  _tpl(
    'spread-montage-cascade',
    '跨页六格瀑布+中叠格',
    'Spread montage + overlay',
    ComicTemplateCategory.spreadPanorama,
    [
      for (var i = 0; i < 3; i++) _r(i / 3, 0, 1 / 3, 0.48),
      for (var i = 0; i < 3; i++) _r(i / 3, 0.52, 1 / 3, 0.48),
      _r(0.32, 0.22, 0.36, 0.56, bw: 4, ov: true),
    ],
    isSpread: true,
  ),

  // =========================================================================
  // 2.0 扩容精品模板（+72 套，总计 168 套 / 10 大内置分类）
  // =========================================================================

  // --- 基础均分扩容 (+4) ---
  _tpl(
    'basic-golden-three',
    '黄金比例三行',
    'Golden ratio 3-row',
    ComicTemplateCategory.basicGrid,
    _rows([0.382, 0.382, 0.236], [[1], [1], [1]]),
    tags: const ['基础', '均分'],
  ),
  _tpl(
    'basic-wide-top-quad',
    '顶宽底四格',
    'Wide top + 2x2 bottom',
    ComicTemplateCategory.basicGrid,
    _rows([0.36, 0.32, 0.32], [[1], [0.5, 0.5], [0.5, 0.5]]),
    tags: const ['基础', '五格'],
  ),
  _tpl(
    'basic-asym-four',
    '错落四格网格',
    'Asymmetric 4-grid',
    ComicTemplateCategory.basicGrid,
    _rows([0.45, 0.55], [[0.62, 0.38], [0.38, 0.62]]),
    tags: const ['基础', '错落'],
  ),
  _tpl(
    'basic-six-balanced',
    '均衡六格（2+2+2）',
    'Balanced 6-panel 2x3',
    ComicTemplateCategory.basicGrid,
    _rows([0.33, 0.34, 0.33], [[0.56, 0.44], [0.44, 0.56], [0.56, 0.44]]),
    tags: const ['基础', '六格'],
  ),

  // --- 四格条漫扩容 (+4) ---
  _tpl(
    'yonkoma-title-header',
    '标题栏+四格条漫',
    '4-koma with title header',
    ComicTemplateCategory.yonkomaStrip,
    [
      _r(0.12, 0.0, 0.76, 0.12, bw: 2),
      _r(0.12, 0.15, 0.76, 0.19),
      _r(0.12, 0.36, 0.76, 0.19),
      _r(0.12, 0.57, 0.76, 0.19),
      _r(0.12, 0.78, 0.76, 0.22),
    ],
    tags: const ['四格', '日常', '日漫'],
  ),
  _tpl(
    'yonkoma-five-beat',
    '五拍紧凑条漫',
    '5-beat tight strip',
    ComicTemplateCategory.yonkomaStrip,
    [
      for (var i = 0; i < 5; i++) _r(0.08, i * 0.2, 0.84, 0.2),
    ],
    tags: const ['条漫', '喜剧'],
  ),
  _tpl(
    'yonkoma-punchline-zoom',
    '收尾放大四格',
    '4-koma punchline zoom',
    ComicTemplateCategory.yonkomaStrip,
    [
      _r(0.14, 0.0, 0.72, 0.2),
      _r(0.14, 0.22, 0.72, 0.2),
      _r(0.14, 0.44, 0.72, 0.2),
      _r(0.04, 0.66, 0.92, 0.34, bw: 4),
    ],
    tags: const ['四格', '吐槽', '喜剧'],
  ),
  _tpl(
    'yonkoma-side-comment',
    '四格+右侧吐槽小格',
    '4-koma + side reaction',
    ComicTemplateCategory.yonkomaStrip,
    [
      _r(0.0, 0.0, 0.72, 0.25),
      _r(0.0, 0.25, 0.72, 0.25),
      _r(0.0, 0.50, 0.72, 0.25),
      _r(0.0, 0.75, 0.72, 0.25),
      _r(0.75, 0.62, 0.25, 0.38, bw: 2.5),
    ],
    tags: const ['四格', '吐槽'],
  ),

  // --- 电影主镜扩容 (+4) ---
  _tpl(
    'hero-anamorphic-trio',
    '宽银幕三连电影镜',
    'Anamorphic letterbox trio',
    ComicTemplateCategory.heroCinematic,
    [
      _r(0.0, 0.06, 1.0, 0.26),
      _r(0.0, 0.37, 1.0, 0.26),
      _r(0.0, 0.68, 1.0, 0.26),
    ],
    tags: const ['电影感', '宽银幕'],
  ),
  _tpl(
    'hero-imax-dual-react',
    '巨幕主镜+底双反应',
    'IMAX hero + dual reactions',
    ComicTemplateCategory.heroCinematic,
    _rows([0.66, 0.34], [[1], [0.5, 0.5]]),
    tags: const ['电影感', '主镜'],
  ),
  _tpl(
    'hero-establish-eye-cut',
    '远景建立+眼神切条',
    'Establishing + macro eye cut',
    ComicTemplateCategory.heroCinematic,
    _rows([0.46, 0.16, 0.38], [[1], [1], [0.42, 0.58]]),
    tags: const ['电影感', '眼神'],
  ),
  _tpl(
    'hero-bleed-caption-bar',
    '全出血主镜+底台词条',
    'Full bleed + bottom caption',
    ComicTemplateCategory.heroCinematic,
    [
      _r(0.0, 0.0, 1.0, 0.84, bw: 0),
      _r(0.06, 0.86, 0.88, 0.14, bw: 2.5),
    ],
    gutter: 8,
    tags: const ['电影感', '出血'],
  ),

  // --- 全年龄日漫剧情扩容 (+10) ---
  _tpl(
    'manga-shonen-breakout',
    '少年漫热血破框',
    'Shonen breakout frame',
    ComicTemplateCategory.mangaNarrative,
    [
      _r(0.0, 0.0, 0.45, 0.30),
      _r(0.45, 0.0, 0.55, 0.30),
      _r(0.0, 0.30, 1.0, 0.42, bw: 4),
      _r(0.0, 0.72, 0.35, 0.28),
      _r(0.35, 0.72, 0.65, 0.28),
    ],
    tags: const ['日漫', '热血', '少年漫'],
  ),
  _tpl(
    'manga-shojo-margin-talk',
    '少女漫留白柔美对话',
    'Shojo breathing dialogue',
    ComicTemplateCategory.mangaNarrative,
    [
      _r(0.04, 0.02, 0.58, 0.34, bw: 2),
      _r(0.42, 0.30, 0.54, 0.32, bw: 2),
      _r(0.06, 0.58, 0.50, 0.38, bw: 2),
      _r(0.60, 0.66, 0.36, 0.30, bw: 2),
    ],
    gutter: 10,
    tags: const ['日漫', '少女漫', '对话'],
  ),
  _tpl(
    'manga-comedy-six-beat',
    '日常喜剧六拍连环',
    'Slice-of-life 6-beat comedy',
    ComicTemplateCategory.mangaNarrative,
    _rows(
      [0.24, 0.24, 0.24, 0.28],
      [[0.5, 0.5], [1], [0.42, 0.58], [1]],
    ),
    tags: const ['日漫', '日常', '喜剧'],
  ),
  _tpl(
    'manga-classroom-l-flow',
    '校园对话 L 型视线流',
    'Classroom L-flow dialogue',
    ComicTemplateCategory.mangaNarrative,
    [
      _r(0.0, 0.0, 0.60, 0.34),
      _r(0.60, 0.0, 0.40, 0.66),
      _r(0.0, 0.34, 0.60, 0.32),
      _r(0.0, 0.66, 1.0, 0.34),
    ],
    tags: const ['日漫', '校园', '对话'],
  ),
  _tpl(
    'manga-confession-pause',
    '告白停顿与近景特写',
    'Confession pause + closeup',
    ComicTemplateCategory.mangaNarrative,
    [
      _r(0.0, 0.0, 1.0, 0.26),
      _r(0.0, 0.26, 0.36, 0.30),
      _r(0.36, 0.26, 0.64, 0.30),
      _r(0.08, 0.60, 0.84, 0.40, bw: 2.5),
    ],
    tags: const ['日漫', '恋爱', '少女漫'],
  ),
  _tpl(
    'manga-entrance-crowd',
    '登场亮相+群像三连反应',
    'Entrance reveal + 3 reactions',
    ComicTemplateCategory.mangaNarrative,
    _rows([0.56, 0.44], [[1], [1 / 3, 1 / 3, 1 / 3]]),
    tags: const ['日漫', '登场', '反应'],
  ),
  _tpl(
    'manga-daily-five-rhythm',
    '日常五格舒缓节奏',
    'Daily 5-panel rhythm',
    ComicTemplateCategory.mangaNarrative,
    _rows([0.30, 0.36, 0.34], [[0.45, 0.55], [1], [0.60, 0.40]]),
    tags: const ['日漫', '日常'],
  ),
  _tpl(
    'manga-flashback-inset',
    '现在对话+内嵌回忆格',
    'Present talk + flashback inset',
    ComicTemplateCategory.mangaNarrative,
    [
      _r(0.0, 0.0, 1.0, 0.32),
      _r(0.0, 0.32, 1.0, 0.36),
      _r(0.0, 0.68, 0.52, 0.32),
      _r(0.52, 0.68, 0.48, 0.32),
      _r(0.56, 0.36, 0.38, 0.28, bw: 2.5, ov: true),
    ],
    tags: const ['日漫', '回忆', '叠层'],
  ),
  _tpl(
    'manga-page-turn-hook',
    '翻页悬念（右下大停顿）',
    'Page-turn cliffhanger',
    ComicTemplateCategory.mangaNarrative,
    [
      _r(0.0, 0.0, 0.50, 0.28),
      _r(0.50, 0.0, 0.50, 0.28),
      _r(0.0, 0.28, 1.0, 0.24),
      _r(0.0, 0.52, 0.36, 0.48),
      _r(0.36, 0.52, 0.64, 0.48, bw: 4),
    ],
    tags: const ['日漫', '悬念'],
  ),
  _tpl(
    'manga-shojo-flower-frame',
    '少女漫斜角装饰四格',
    'Shojo angled soft 4-panel',
    ComicTemplateCategory.mangaNarrative,
    [
      _p([[0.04, 0.02], [0.96, 0.02], [0.96, 0.30], [0.04, 0.35]], bw: 2),
      _p([[0.04, 0.38], [0.54, 0.34], [0.54, 0.68], [0.04, 0.68]], bw: 2),
      _p([[0.58, 0.34], [0.96, 0.32], [0.96, 0.68], [0.58, 0.68]], bw: 2),
      _r(0.08, 0.72, 0.84, 0.26, bw: 2),
    ],
    gutter: 8,
    tags: const ['日漫', '少女漫', '斜切'],
  ),

  // --- 斜切动作张力扩容 (+6) ---
  _tpl(
    'diag-sword-razor-cut',
    '居合拔刀水平利刃切',
    'Sword draw razor slash',
    ComicTemplateCategory.diagonalAction,
    [
      _p([[0.0, 0.0], [1.0, 0.0], [1.0, 0.36], [0.0, 0.24]]),
      _p([[0.0, 0.28], [1.0, 0.40], [1.0, 0.56], [0.0, 0.44]], bw: 4),
      _p([[0.0, 0.48], [1.0, 0.60], [1.0, 1.0], [0.0, 1.0]]),
    ],
    tags: const ['斜切', '热血', '动作'],
  ),
  _tpl(
    'diag-cross-slash-burst',
    '十字交错爆发五格',
    'Cross-slash impact 5-panel',
    ComicTemplateCategory.diagonalAction,
    [
      _p([[0.0, 0.0], [0.58, 0.0], [0.42, 0.44], [0.0, 0.36]]),
      _p([[0.58, 0.0], [1.0, 0.0], [1.0, 0.40], [0.42, 0.44]]),
      _p([[0.0, 0.36], [0.42, 0.44], [0.54, 0.64], [0.0, 0.72]]),
      _p([[0.42, 0.44], [1.0, 0.40], [1.0, 0.68], [0.54, 0.64]]),
      _p([[0.0, 0.72], [0.54, 0.64], [1.0, 0.68], [1.0, 1.0], [0.0, 1.0]]),
    ],
    tags: const ['斜切', '热血', '爆发'],
  ),
  _tpl(
    'diag-chase-triple-slant',
    '高速追逐三连斜切条',
    'High-speed triple slant',
    ComicTemplateCategory.diagonalAction,
    [
      _p([[0.0, 0.0], [1.0, 0.0], [1.0, 0.24], [0.0, 0.34]]),
      _p([[0.0, 0.34], [1.0, 0.24], [1.0, 0.58], [0.0, 0.68]]),
      _p([[0.0, 0.68], [1.0, 0.58], [1.0, 1.0], [0.0, 1.0]]),
    ],
    tags: const ['斜切', '速度', '动作'],
  ),
  _tpl(
    'diag-uppercut-rise',
    '升势爆发斜冲四格',
    'Uppercut rising diagonal',
    ComicTemplateCategory.diagonalAction,
    [
      _p([[0.0, 0.0], [0.46, 0.0], [0.34, 0.52], [0.0, 0.62]]),
      _p([[0.46, 0.0], [1.0, 0.0], [1.0, 0.46], [0.34, 0.52]], bw: 4),
      _p([[0.0, 0.62], [0.34, 0.52], [0.56, 1.0], [0.0, 1.0]]),
      _p([[0.34, 0.52], [1.0, 0.46], [1.0, 1.0], [0.56, 1.0]]),
    ],
    tags: const ['斜切', '热血'],
  ),
  _tpl(
    'diag-shattered-five',
    '碎裂冲击五片构图',
    'Shattered impact 5-shard',
    ComicTemplateCategory.diagonalAction,
    [
      _p([[0.0, 0.0], [0.52, 0.0], [0.46, 0.34], [0.0, 0.28]]),
      _p([[0.52, 0.0], [1.0, 0.0], [1.0, 0.32], [0.46, 0.34]]),
      _p([[0.0, 0.28], [0.46, 0.34], [0.36, 0.72], [0.0, 0.66]]),
      _p([[0.46, 0.34], [1.0, 0.32], [1.0, 0.70], [0.36, 0.72]]),
      _p([[0.0, 0.66], [0.36, 0.72], [1.0, 0.70], [1.0, 1.0], [0.0, 1.0]]),
    ],
    tags: const ['斜切', '碎裂', '动作'],
  ),
  _tpl(
    'diag-rush-dive',
    '俯冲突袭三格',
    'Dive rush diagonal trio',
    ComicTemplateCategory.diagonalAction,
    [
      _p([[0.0, 0.0], [1.0, 0.0], [0.68, 0.44], [0.0, 0.30]]),
      _p([[1.0, 0.0], [1.0, 0.66], [0.54, 0.58], [0.68, 0.44]]),
      _p([[0.0, 0.30], [0.68, 0.44], [0.54, 0.58], [1.0, 0.66], [1.0, 1.0], [0.0, 1.0]]),
    ],
    tags: const ['斜切', '动作'],
  ),

  // --- 无框抒情扩容 (+4) ---
  _tpl(
    'lyric-floating-trio',
    '漂浮无框三段抒情',
    'Floating borderless trio',
    ComicTemplateCategory.borderlessLyric,
    [
      _r(0.06, 0.04, 0.88, 0.28, bw: 0),
      _r(0.14, 0.36, 0.78, 0.28, bw: 0),
      _r(0.06, 0.68, 0.82, 0.28, bw: 0),
    ],
    gutter: 0,
    tags: const ['无框', '少女漫', '抒情'],
  ),
  _tpl(
    'lyric-starry-whisper',
    '全幅星空出血+双低语',
    'Full bleed + 2 whisper frames',
    ComicTemplateCategory.borderlessLyric,
    [
      _r(0.0, 0.0, 1.0, 1.0, bw: 0),
      _r(0.08, 0.10, 0.38, 0.24, bw: 1.5, ov: true),
      _r(0.54, 0.66, 0.38, 0.24, bw: 1.5, ov: true),
    ],
    gutter: 0,
    tags: const ['无框', '出血', '叠层'],
  ),
  _tpl(
    'lyric-fading-memory',
    '渐隐回忆留白双格',
    'Fading memory twin frames',
    ComicTemplateCategory.borderlessLyric,
    [
      _r(0.08, 0.08, 0.84, 0.38, bw: 0),
      _r(0.14, 0.54, 0.72, 0.38, bw: 0),
    ],
    gutter: 0,
    tags: const ['无框', '回忆', '少女漫'],
  ),
  _tpl(
    'lyric-parting-split',
    '擦肩告别无框纵切',
    'Bittersweet vertical split',
    ComicTemplateCategory.borderlessLyric,
    [
      _r(0.02, 0.04, 0.46, 0.92, bw: 0),
      _r(0.52, 0.04, 0.46, 0.92, bw: 0),
    ],
    gutter: 0,
    tags: const ['无框', '抒情'],
  ),

  // --- R18 日漫本子特写与情绪演出扩容 (+12) ---
  _tpl(
    'doujin-rapid-five-strip',
    '本子密集五连反应切条',
    'Rapid-fire 5-strip reaction',
    ComicTemplateCategory.closeupOverlayFx,
    [
      _r(0.0, 0.0, 1.0, 0.42, bw: 3.5),
      _r(0.0, 0.44, 0.20, 0.56),
      _r(0.20, 0.44, 0.20, 0.56),
      _r(0.40, 0.44, 0.20, 0.56),
      _r(0.60, 0.44, 0.20, 0.56),
      _r(0.80, 0.44, 0.20, 0.56),
    ],
    gutter: 10,
    tags: const ['R18', '本子', '连拍', '日漫'],
  ),
  _tpl(
    'doujin-eye-lip-body-step',
    '眼神·嘴唇·肢体三段递进',
    'Eye-lip-body 3-step closeup',
    ComicTemplateCategory.closeupOverlayFx,
    [
      _r(0.0, 0.0, 1.0, 0.18),
      _r(0.0, 0.18, 1.0, 0.18),
      _r(0.0, 0.36, 1.0, 0.22),
      _r(0.0, 0.58, 1.0, 0.42, bw: 4),
    ],
    tags: const ['R18', '本子', '递进', '特写'],
  ),
  _tpl(
    'doujin-climax-four-corners',
    '高潮大主镜+四角反应叠格',
    'Climax hero + 4 corner overlays',
    ComicTemplateCategory.closeupOverlayFx,
    [
      _r(0.0, 0.0, 1.0, 1.0, bw: 0),
      _r(0.03, 0.04, 0.28, 0.22, bw: 3, ov: true),
      _r(0.69, 0.04, 0.28, 0.22, bw: 3, ov: true),
      _r(0.03, 0.74, 0.28, 0.22, bw: 3, ov: true),
      _r(0.69, 0.74, 0.28, 0.22, bw: 3, ov: true),
    ],
    gutter: 0,
    tags: const ['R18', '本子', '高潮', '叠层'],
  ),
  _tpl(
    'doujin-trance-bleed-gaze',
    '失神无框出血+视线特写条',
    'Trance bleed + gaze strip',
    ComicTemplateCategory.closeupOverlayFx,
    [
      _r(0.0, 0.0, 1.0, 1.0, bw: 0),
      _r(0.06, 0.06, 0.88, 0.18, bw: 3, ov: true),
      _r(0.58, 0.72, 0.36, 0.22, bw: 3, ov: true),
    ],
    gutter: 0,
    tags: const ['R18', '本子', '无框', '失神'],
  ),
  _tpl(
    'doujin-dual-pov-sync',
    '双视角同步对照六格',
    'Dual-POV synchronized 6-panel',
    ComicTemplateCategory.closeupOverlayFx,
    _rows(
      [0.34, 0.33, 0.33],
      [[0.5, 0.5], [0.5, 0.5], [0.5, 0.5]],
    ),
    gutter: 12,
    tags: const ['R18', '本子', '双视角'],
  ),
  _tpl(
    'doujin-heartbeat-four-slice',
    '急促心跳四切条+中心焦距',
    'Heartbeat 4-slice + focal',
    ComicTemplateCategory.closeupOverlayFx,
    [
      _r(0.0, 0.0, 0.25, 1.0),
      _r(0.25, 0.0, 0.25, 1.0),
      _r(0.50, 0.0, 0.25, 1.0),
      _r(0.75, 0.0, 0.25, 1.0),
      _r(0.18, 0.28, 0.64, 0.44, bw: 4, ov: true),
    ],
    tags: const ['R18', '本子', '叠层'],
  ),
  _tpl(
    'doujin-tremble-ladder',
    '颤抖特写斜阶梯五格',
    'Trembling closeup ladder',
    ComicTemplateCategory.closeupOverlayFx,
    [
      _r(0.0, 0.0, 0.56, 0.34),
      _r(0.56, 0.0, 0.44, 0.34),
      _r(0.0, 0.34, 0.40, 0.32),
      _r(0.40, 0.34, 0.60, 0.32),
      _r(0.0, 0.66, 1.0, 0.34, bw: 4),
    ],
    tags: const ['R18', '本子', '特写'],
  ),
  _tpl(
    'doujin-whisper-ear-face',
    '贴耳低语→脸红反应',
    'Whisper ear-to-face progression',
    ComicTemplateCategory.closeupOverlayFx,
    [
      _r(0.0, 0.0, 0.62, 0.36),
      _r(0.62, 0.0, 0.38, 0.36),
      _r(0.0, 0.36, 1.0, 0.64, bw: 3.5),
      _r(0.06, 0.42, 0.34, 0.22, bw: 3, ov: true),
    ],
    tags: const ['R18', '本子', '低语'],
  ),
  _tpl(
    'doujin-impact-twin-react',
    '冲击斜切主镜+双反应盒',
    'Impact slant + twin reaction boxes',
    ComicTemplateCategory.closeupOverlayFx,
    [
      _p([[0.0, 0.0], [1.0, 0.0], [1.0, 0.64], [0.0, 0.52]], bw: 4),
      _p([[0.0, 0.55], [0.50, 0.61], [0.50, 1.0], [0.0, 1.0]]),
      _p([[0.50, 0.61], [1.0, 0.67], [1.0, 1.0], [0.50, 1.0]]),
    ],
    tags: const ['R18', '本子', '斜切'],
  ),
  _tpl(
    'doujin-slowburn-six-montage',
    '慢燃亲密六拍蒙太奇',
    'Slow-burn 6-beat montage',
    ComicTemplateCategory.closeupOverlayFx,
    [
      _r(0.0, 0.0, 0.44, 0.24),
      _r(0.44, 0.0, 0.56, 0.24),
      _r(0.0, 0.24, 0.62, 0.26),
      _r(0.62, 0.24, 0.38, 0.26),
      _r(0.0, 0.50, 0.38, 0.50),
      _r(0.38, 0.50, 0.62, 0.50, bw: 3.5),
    ],
    tags: const ['R18', '本子', '蒙太奇'],
  ),
  _tpl(
    'doujin-center-spotlight',
    '中心聚焦大特写+侧边三格',
    'Center spotlight + 3 side cuts',
    ComicTemplateCategory.closeupOverlayFx,
    [
      _r(0.0, 0.0, 0.30, 0.33),
      _r(0.0, 0.33, 0.30, 0.34),
      _r(0.0, 0.67, 0.30, 0.33),
      _r(0.30, 0.0, 0.70, 1.0, bw: 4),
    ],
    tags: const ['R18', '本子', '聚焦'],
  ),
  _tpl(
    'doujin-afterglow-bleed',
    '余韵无框大镜+底角呼吸小格',
    'Afterglow bleed + whisper inset',
    ComicTemplateCategory.closeupOverlayFx,
    [
      _r(0.0, 0.0, 1.0, 0.76, bw: 0),
      _r(0.04, 0.78, 0.44, 0.20, bw: 2),
      _r(0.52, 0.78, 0.44, 0.20, bw: 2),
    ],
    gutter: 6,
    tags: const ['R18', '本子', '余韵', '无框'],
  ),

  // =========================================================================
  // 新增分类 8：韩漫 / Webtoon 竖长条漫 (webtoonScroll, 12 套)
  // =========================================================================
  _tpl(
    'wt-breathing-two-beat',
    '韩漫大留白呼吸双镜',
    'Webtoon wide breathing 2-beat',
    ComicTemplateCategory.webtoonScroll,
    [
      _r(0.06, 0.04, 0.88, 0.36, bw: 2),
      _r(0.06, 0.58, 0.88, 0.36, bw: 2),
    ],
    gutter: 0,
    tags: const ['韩漫', '条漫', '留白'],
  ),
  _tpl(
    'wt-fullbody-whisper',
    '韩漫全身破格长条+低语条',
    'Webtoon full-body + whisper bar',
    ComicTemplateCategory.webtoonScroll,
    [
      _r(0.08, 0.02, 0.84, 0.72, bw: 2),
      _r(0.14, 0.82, 0.72, 0.14, bw: 2),
    ],
    gutter: 0,
    tags: const ['韩漫', '条漫', '全身'],
  ),
  _tpl(
    'wt-fade-three-slice',
    '竖屏三段渐变切屏',
    'Webtoon vertical 3-slice',
    ComicTemplateCategory.webtoonScroll,
    [
      _r(0.04, 0.02, 0.92, 0.26, bw: 0),
      _r(0.04, 0.36, 0.92, 0.26, bw: 0),
      _r(0.04, 0.70, 0.92, 0.28, bw: 0),
    ],
    gutter: 0,
    tags: const ['韩漫', '条漫', '无框'],
  ),
  _tpl(
    'wt-entrance-top-air',
    '顶部留白台词+长条登场',
    'Webtoon top air + entrance',
    ComicTemplateCategory.webtoonScroll,
    [
      _r(0.16, 0.04, 0.68, 0.14, bw: 1.5),
      _r(0.04, 0.28, 0.92, 0.68, bw: 2.5),
    ],
    gutter: 0,
    tags: const ['韩漫', '条漫', '登场'],
  ),
  _tpl(
    'wt-comedy-four-scroll',
    '韩漫竖屏四拍喜剧',
    'Webtoon 4-beat comedy scroll',
    ComicTemplateCategory.webtoonScroll,
    [
      _r(0.08, 0.02, 0.84, 0.20, bw: 2),
      _r(0.08, 0.26, 0.84, 0.20, bw: 2),
      _r(0.08, 0.50, 0.84, 0.20, bw: 2),
      _r(0.04, 0.74, 0.92, 0.24, bw: 3),
    ],
    gutter: 0,
    tags: const ['韩漫', '条漫', '喜剧'],
  ),
  _tpl(
    'wt-vertical-drop-shock',
    '垂直坠落+底端震惊特写',
    'Webtoon vertical drop + shock',
    ComicTemplateCategory.webtoonScroll,
    [
      _r(0.18, 0.02, 0.64, 0.56, bw: 2.5),
      _r(0.02, 0.68, 0.96, 0.30, bw: 4),
    ],
    gutter: 0,
    tags: const ['韩漫', '条漫', '转场'],
  ),
  _tpl(
    'wt-corridor-macro-eye',
    '竖长走廊+居中眼神细条',
    'Webtoon corridor + eye strip',
    ComicTemplateCategory.webtoonScroll,
    [
      _r(0.10, 0.02, 0.80, 0.38, bw: 2),
      _r(0.02, 0.45, 0.96, 0.12, bw: 3),
      _r(0.10, 0.62, 0.80, 0.36, bw: 2),
    ],
    gutter: 0,
    tags: const ['韩漫', '条漫', '眼神'],
  ),
  _tpl(
    'wt-staggered-cards',
    '错落漂浮韩漫三卡',
    'Webtoon staggered floating cards',
    ComicTemplateCategory.webtoonScroll,
    [
      _r(0.04, 0.04, 0.64, 0.28, bw: 2),
      _r(0.32, 0.36, 0.64, 0.28, bw: 2),
      _r(0.08, 0.68, 0.72, 0.28, bw: 2),
    ],
    gutter: 0,
    tags: const ['韩漫', '条漫', '错落'],
  ),
  _tpl(
    'wt-panorama-dual-inset',
    '韩漫竖幅长镜+双侧小窗',
    'Webtoon tall splash + 2 insets',
    ComicTemplateCategory.webtoonScroll,
    [
      _r(0.04, 0.02, 0.92, 0.96, bw: 0),
      _r(0.08, 0.10, 0.40, 0.22, bw: 2.5, ov: true),
      _r(0.52, 0.66, 0.40, 0.22, bw: 2.5, ov: true),
    ],
    gutter: 0,
    tags: const ['韩漫', '条漫', '叠层'],
  ),
  _tpl(
    'wt-silence-three-gap',
    '情绪沉默三间隔长条',
    'Webtoon emotional silence gaps',
    ComicTemplateCategory.webtoonScroll,
    [
      _r(0.12, 0.04, 0.76, 0.20, bw: 1.5),
      _r(0.12, 0.40, 0.76, 0.20, bw: 1.5),
      _r(0.12, 0.76, 0.76, 0.20, bw: 1.5),
    ],
    gutter: 0,
    tags: const ['韩漫', '条漫', '情绪'],
  ),
  _tpl(
    'wt-battle-vertical-slash',
    '韩漫垂直斩击+余波双镜',
    'Webtoon vertical slash + aftermath',
    ComicTemplateCategory.webtoonScroll,
    [
      _p([[0.04, 0.02], [0.96, 0.02], [0.96, 0.34], [0.04, 0.44]], bw: 3),
      _p([[0.04, 0.48], [0.96, 0.38], [0.96, 0.68], [0.04, 0.74]], bw: 3.5),
      _r(0.06, 0.78, 0.88, 0.20, bw: 2),
    ],
    gutter: 0,
    tags: const ['韩漫', '条漫', '动作'],
  ),
  _tpl(
    'wt-full-height-caption',
    '全高竖版主视觉+浮动字幕',
    'Webtoon full splash + caption',
    ComicTemplateCategory.webtoonScroll,
    [
      _r(0.0, 0.0, 1.0, 1.0, bw: 0),
      _r(0.10, 0.74, 0.80, 0.18, bw: 2, ov: true),
    ],
    gutter: 0,
    tags: const ['韩漫', '条漫', '出血'],
  ),

  // =========================================================================
  // 新增分类 9：自带多图层叠层演出 (multiLayerOverlay, 16 套)
  // =========================================================================
  _tpl(
    'ml-cross-char-intro',
    '跨格人物介绍镜',
    'Cross-panel character intro',
    ComicTemplateCategory.multiLayerOverlay,
    [
      _r(0.0, 0.0, 1.0, 0.33),
      _r(0.0, 0.33, 1.0, 0.34),
      _r(0.0, 0.67, 1.0, 0.33),
      _r(0.54, 0.06, 0.40, 0.88, bw: 4, ov: true, layerName: '跨格人物介绍镜'),
    ],
    tags: const ['叠层', '人物介绍', '日漫'],
  ),
  _tpl(
    'ml-fullbody-over-trio',
    '全身立绘压三格背景',
    'Full-body standee over 3 panels',
    ComicTemplateCategory.multiLayerOverlay,
    [
      _r(0.0, 0.0, 0.68, 0.33),
      _r(0.0, 0.33, 0.68, 0.34),
      _r(0.0, 0.67, 0.68, 0.33),
      _r(0.46, 0.04, 0.50, 0.92, bw: 3.5, ov: true, layerName: '全身立绘层'),
    ],
    tags: const ['叠层', '立绘', '日漫'],
  ),
  _tpl(
    'ml-diagonal-eye-over-hero',
    '斜切眼神特写压主镜',
    'Diagonal eye closeup over hero',
    ComicTemplateCategory.multiLayerOverlay,
    [
      _r(0.0, 0.0, 1.0, 1.0, bw: 3),
      _p(
        [[0.04, 0.18], [0.96, 0.10], [0.96, 0.30], [0.04, 0.38]],
        bw: 4,
        ov: true,
        layerName: '眼神特写层',
      ),
    ],
    tags: const ['叠层', '斜切', '眼神'],
  ),
  _tpl(
    'ml-pip-reaction-monitor',
    '画中画双表情监视格',
    'Dual PiP reaction monitor',
    ComicTemplateCategory.multiLayerOverlay,
    [
      _r(0.0, 0.0, 1.0, 0.62),
      _r(0.0, 0.62, 1.0, 0.38),
      _r(0.64, 0.05, 0.31, 0.24, bw: 3.5, ov: true, layerName: '画中画反应层'),
      _r(0.64, 0.33, 0.31, 0.24, bw: 3.5, ov: true, layerName: '画中画反应层'),
    ],
    tags: const ['叠层', '画中画', '反应'],
  ),
  _tpl(
    'ml-memory-double-overlay',
    '回忆双层半透明叠影',
    'Memory translucent double layer',
    ComicTemplateCategory.multiLayerOverlay,
    [
      _r(0.0, 0.0, 1.0, 0.50),
      _r(0.0, 0.50, 1.0, 0.50),
      _r(
        0.10,
        0.18,
        0.80,
        0.64,
        bw: 2,
        ov: true,
        layerName: '回忆叠影层',
        opacity: 0.85,
      ),
    ],
    tags: const ['叠层', '回忆', '少女漫'],
  ),
  _tpl(
    'ml-character-profile-card',
    '角色档案卡双叠层',
    'Character profile card overlay',
    ComicTemplateCategory.multiLayerOverlay,
    [
      _r(0.0, 0.0, 1.0, 0.55),
      _r(0.0, 0.55, 1.0, 0.45),
      _r(0.08, 0.14, 0.54, 0.72, bw: 4, ov: true, layerName: '角色档案层'),
      _r(0.66, 0.16, 0.26, 0.26, bw: 3, ov: true, layerName: '角色头像层'),
    ],
    tags: const ['叠层', '角色档案', '人物介绍'],
  ),
  _tpl(
    'ml-dual-standoff-cross',
    '双人立绘跨格对峙',
    'Dual standee cross-panel standoff',
    ComicTemplateCategory.multiLayerOverlay,
    [
      _r(0.0, 0.0, 1.0, 0.32),
      _r(0.0, 0.32, 1.0, 0.36),
      _r(0.0, 0.68, 1.0, 0.32),
      _r(0.04, 0.08, 0.36, 0.84, bw: 4, ov: true, layerName: '双人立绘层'),
      _r(0.60, 0.08, 0.36, 0.84, bw: 4, ov: true, layerName: '双人立绘层'),
    ],
    tags: const ['叠层', '对峙', '热血'],
  ),
  _tpl(
    'ml-triple-closeup-ladder',
    '三层递进特写叠镜',
    'Triple progressive closeup overlay',
    ComicTemplateCategory.multiLayerOverlay,
    [
      _r(0.0, 0.0, 1.0, 1.0, bw: 2),
      _r(0.06, 0.08, 0.46, 0.24, bw: 3.5, ov: true, layerName: '递进特写层'),
      _r(0.27, 0.38, 0.46, 0.24, bw: 3.5, ov: true, layerName: '递进特写层'),
      _r(0.48, 0.68, 0.46, 0.24, bw: 3.5, ov: true, layerName: '递进特写层'),
    ],
    tags: const ['叠层', '特写', 'R18'],
  ),
  _tpl(
    'ml-climax-burst-reactions',
    '高潮出血大镜+四方反应层',
    'Climax bleed + 4-way reaction layer',
    ComicTemplateCategory.multiLayerOverlay,
    [
      _r(0.0, 0.0, 1.0, 1.0, bw: 0),
      _r(0.04, 0.04, 0.30, 0.20, bw: 3.5, ov: true, layerName: '四方反应层'),
      _r(0.66, 0.04, 0.30, 0.20, bw: 3.5, ov: true, layerName: '四方反应层'),
      _r(0.04, 0.76, 0.30, 0.20, bw: 3.5, ov: true, layerName: '四方反应层'),
      _r(0.66, 0.76, 0.30, 0.20, bw: 3.5, ov: true, layerName: '四方反应层'),
    ],
    gutter: 0,
    tags: const ['叠层', '高潮', 'R18'],
  ),
  _tpl(
    'ml-shonen-breakout-hero',
    '少年漫四格底+中央破框主角',
    'Shonen 4-grid + center breakout hero',
    ComicTemplateCategory.multiLayerOverlay,
    [
      _r(0.0, 0.0, 0.50, 0.50),
      _r(0.50, 0.0, 0.50, 0.50),
      _r(0.0, 0.50, 0.50, 0.50),
      _r(0.50, 0.50, 0.50, 0.50),
      _r(0.24, 0.14, 0.52, 0.72, bw: 4.5, ov: true, layerName: '破框主角层'),
    ],
    tags: const ['叠层', '破框', '热血'],
  ),
  _tpl(
    'ml-shojo-inner-voice-layer',
    '少女漫柔美双格+心声浮层',
    'Shojo soft twin + inner voice layer',
    ComicTemplateCategory.multiLayerOverlay,
    [
      _r(0.0, 0.0, 1.0, 0.48, bw: 2),
      _r(0.0, 0.52, 1.0, 0.48, bw: 2),
      _r(0.18, 0.34, 0.64, 0.32, bw: 2.5, ov: true, layerName: '心声特写层'),
    ],
    tags: const ['叠层', '少女漫', '抒情'],
  ),
  _tpl(
    'ml-whisper-inset-duo',
    '大特写底镜+唇耳双细节层',
    'Closeup base + lip/ear detail layer',
    ComicTemplateCategory.multiLayerOverlay,
    [
      _r(0.0, 0.0, 1.0, 1.0, bw: 2),
      _r(0.06, 0.08, 0.38, 0.24, bw: 3, ov: true, layerName: '细节特写层'),
      _r(0.56, 0.66, 0.38, 0.26, bw: 3, ov: true, layerName: '细节特写层'),
    ],
    tags: const ['叠层', 'R18', '特写'],
  ),
  _tpl(
    'ml-comic-chapter-cover',
    '章节扉页全幅底+预告三叠格',
    'Chapter cover + 3 preview overlays',
    ComicTemplateCategory.multiLayerOverlay,
    [
      _r(0.0, 0.0, 1.0, 1.0, bw: 0),
      _r(0.06, 0.70, 0.26, 0.24, bw: 3, ov: true, layerName: '预告叠格层'),
      _r(0.37, 0.70, 0.26, 0.24, bw: 3, ov: true, layerName: '预告叠格层'),
      _r(0.68, 0.70, 0.26, 0.24, bw: 3, ov: true, layerName: '预告叠格层'),
    ],
    gutter: 0,
    tags: const ['叠层', '扉页', '封面'],
  ),
  _tpl(
    'ml-cinematic-split-pip',
    '影院上下宽幅+中央监视窗',
    'Cinematic split + center monitor PiP',
    ComicTemplateCategory.multiLayerOverlay,
    [
      _r(0.0, 0.0, 1.0, 0.46),
      _r(0.0, 0.54, 1.0, 0.46),
      _r(0.28, 0.30, 0.44, 0.40, bw: 4, ov: true, layerName: '监视窗叠层'),
    ],
    tags: const ['叠层', '电影感', '画中画'],
  ),
  _tpl(
    'ml-dual-layer-timeline',
    '现在三格底+过去双叠影层',
    'Present 3-panel + past dual overlay',
    ComicTemplateCategory.multiLayerOverlay,
    [
      _r(0.0, 0.0, 1.0, 0.33),
      _r(0.0, 0.33, 1.0, 0.34),
      _r(0.0, 0.67, 1.0, 0.33),
      _r(
        0.54,
        0.10,
        0.40,
        0.34,
        bw: 2.5,
        ov: true,
        layerName: '过去回忆层',
        opacity: 0.9,
      ),
      _r(
        0.06,
        0.56,
        0.40,
        0.34,
        bw: 2.5,
        ov: true,
        layerName: '过去回忆层',
        opacity: 0.9,
      ),
    ],
    tags: const ['叠层', '回忆', '日漫'],
  ),
  _tpl(
    'ml-boss-reveal-throne',
    '压迫感登场立绘+双瞳叠层',
    'Boss reveal standee + twin eye layer',
    ComicTemplateCategory.multiLayerOverlay,
    [
      _r(0.0, 0.0, 1.0, 1.0, bw: 3),
      _r(0.22, 0.08, 0.56, 0.84, bw: 4, ov: true, layerName: '主立绘叠层'),
      _r(0.04, 0.22, 0.92, 0.16, bw: 3.5, ov: true, layerName: '压迫特写层'),
    ],
    tags: const ['叠层', '登场', '热血'],
  ),
]);

/// 按分类查询内置模板。
List<ComicTemplate> templatesByCategory(ComicTemplateCategory category) =>
    builtinComicTemplates.where((t) => t.category == category).toList();

/// 按 ID 查找模板（内置 + 可选自定义列表）。
ComicTemplate? findComicTemplateById(
  String id, {
  List<ComicTemplate> customTemplates = const [],
}) {
  for (final t in builtinComicTemplates) {
    if (t.id == id) return t;
  }
  for (final t in customTemplates) {
    if (t.id == id) return t;
  }
  return null;
}

/// 按阅读方向排序分镜列表（同水平带重叠 > 50% 较矮格高度时按 RTL/LTR 排 X，否则由上到下）。
List<ComicPanel> sortPanelsByReadingOrder(
  List<ComicPanel> panels,
  ComicReadingDirection direction,
) {
  final normal = panels.where((p) => p.type != ComicPanelType.overlay).toList();
  final overlays = panels
      .where((p) => p.type == ComicPanelType.overlay)
      .toList();
  int cmp(ComicPanel a, ComicPanel b) {
    final ba = panelBounds(a.points);
    final bb = panelBounds(b.points);
    final overlap =
        math.min(ba.bottom, bb.bottom) - math.max(ba.top, bb.top);
    if (overlap > math.min(ba.height, bb.height) * 0.5) {
      return ((ba.left - bb.left) *
              (direction == ComicReadingDirection.rtl ? -1 : 1))
          .compareTo(0);
    }
    final yCmp = ba.top.compareTo(bb.top);
    if (yCmp != 0) return yCmp;
    return ((ba.left - bb.left) *
            (direction == ComicReadingDirection.rtl ? -1 : 1))
        .compareTo(0);
  }

  normal.sort(cmp);
  overlays.sort(cmp);
  return [...normal, ...overlays];
}

/// 将模板套用到漫画页指定半页（跨页全幅模板自动应用到整页 `section = -1`）。
///
/// 若模板内分镜携带 `layerName` 或 `overlay` 属性，会自动在页面上创建/复用对应的独立
/// `ComicLayer`（默认插入在对话/气泡层之下、普通画框层之上），保证多图层叠层模板开箱即用。
ComicPage applyTemplateToPage(
  ComicPage page,
  ComicTemplate template, {
  int section = 0,
  double? gutterOverride,
  bool mirrorForRtl = false,
  String? targetLayerId,
}) {
  final ready = page.ensureLayers();
  final layers = List<ComicLayer>.from(ready.layers);
  final editableLayers = layers
      .where(
        (l) =>
            l.visible &&
            !l.locked &&
            (targetLayerId != null
                ? l.id == targetLayerId
                : (l.kind == ComicLayerKind.panel ||
                      l.kind == ComicLayerKind.overlay)),
      )
      .toList();
  if (editableLayers.isEmpty) return page;
  final editableIds = editableLayers.map((l) => l.id).toSet();

  // 辅助：在对话/贴纸/手绘层之前插入新创建的叠层，保持气泡永远位于画框上方。
  ComicLayer ensureNamedLayer(
    String name,
    ComicLayerKind kind,
    double defaultOpacity,
  ) {
    final existing = layers
        .where((l) => l.name == name && l.kind == kind && l.visible && !l.locked)
        .firstOrNull;
    if (existing != null) {
      editableIds.add(existing.id);
      return existing;
    }
    final created = ComicLayer(
      id: 'layer_${_uuid.v4().substring(0, 8)}',
      name: name,
      kind: kind,
      opacity: defaultOpacity.clamp(0.05, 1.0),
    );
    final insertPos = layers.indexWhere(
      (l) =>
          l.kind == ComicLayerKind.bubble ||
          l.kind == ComicLayerKind.text ||
          l.kind == ComicLayerKind.sticker ||
          l.kind == ComicLayerKind.drawing,
    );
    if (insertPos >= 0) {
      layers.insert(insertPos, created);
    } else {
      layers.add(created);
    }
    editableLayers.add(created);
    editableIds.add(created.id);
    return created;
  }

  final effectiveSection = template.isSpread && ready.layout.isSpread
      ? -1
      : section;
  final bounds = sectionBounds(ready, effectiveSection);
  final content = effectiveSection == -1
      ? Rect.fromLTWH(
          comicPageMargin,
          comicPageMargin,
          math.max(1, ready.width - comicPageMargin * 2),
          math.max(1, ready.height - comicPageMargin * 2),
        )
      : comicContentBounds(ready, effectiveSection);
  final templateScale = ((content.left - bounds.left) / comicPageMargin).clamp(
    0.25,
    2.0,
  );
  final gutter = gutterOverride ?? template.gutter;

  final generated = <ComicPanel>[];
  for (var i = 0; i < template.panels.length; i++) {
    final tplPanel = template.panels[i];
    final preferredKind = tplPanel.isOverlay
        ? ComicLayerKind.overlay
        : ComicLayerKind.panel;

    final ComicLayer layer;
    if (targetLayerId != null) {
      layer = editableLayers.first;
    } else if (tplPanel.layerName != null &&
        tplPanel.layerName!.trim().isNotEmpty) {
      layer = ensureNamedLayer(
        tplPanel.layerName!.trim(),
        preferredKind,
        tplPanel.defaultOpacity,
      );
    } else if (tplPanel.isOverlay) {
      final existingOv = editableLayers
          .where((l) => l.kind == ComicLayerKind.overlay)
          .firstOrNull;
      layer =
          existingOv ??
          ensureNamedLayer('叠格层', ComicLayerKind.overlay, tplPanel.defaultOpacity);
    } else {
      layer = editableLayers.firstWhere(
        (l) => l.kind == ComicLayerKind.panel,
        orElse: () => editableLayers.first,
      );
    }
    if (!editableIds.contains(layer.id)) continue;

    var normalizedPts = tplPanel.points;
    if (mirrorForRtl) {
      normalizedPts = normalizedPts
          .map((p) => Offset(1.0 - p.dx, p.dy))
          .toList()
          .reversed
          .toList();
    }
    var mapped = normalizedPts
        .map(
          (p) => Offset(
            (content.left + p.dx * content.width).clamp(
              bounds.left,
              bounds.right,
            ),
            (content.top + p.dy * content.height).clamp(
              bounds.top,
              bounds.bottom,
            ),
          ),
        )
        .toList();

    if (!tplPanel.isOverlay && gutter > 0) {
      final inset = insetPolygon(
        mapped,
        gutter * templateScale / 2.0,
        outerBounds: content,
      );
      if (inset.length >= 3) mapped = inset;
    }

    generated.add(
      ComicPanel(
        id: _uuid.v4(),
        type: tplPanel.type,
        layerId: layer.id,
        order: i.toDouble(),
        section: tplPanel.isOverlay ? -1 : effectiveSection,
        points: mapped,
        initialPoints: template.id == 'blank' && template.panels.length == 1
            ? List<Offset>.from(mapped)
            : null,
        borderWidth: tplPanel.borderWidth,
        borderColorValue: tplPanel.borderColorValue,
        sourceTemplateId: template.custom ? template.id : null,
      ),
    );
  }

  final sortedNew = sortPanelsByReadingOrder(generated, ready.readingDirection);
  final reorderedNew = [
    for (var i = 0; i < sortedNew.length; i++)
      sortedNew[i].copyWith(order: i.toDouble()),
  ];

  final kept = ready.panels.where((p) {
    if (!editableIds.contains(p.layerId)) return true;
    if (effectiveSection == -1) return false;
    if (p.type == ComicPanelType.overlay) return false;
    return p.section != effectiveSection;
  }).toList();

  return ready.copyWith(
    layers: layers,
    panels: [...kept, ...reorderedNew],
    updatedAt: DateTime.now(),
  );
}

/// 创建新的空白漫画页并套用初始模板。
ComicPage createBlankComicPage({
  ComicLayoutType layout = ComicLayoutType.portrait,
  String templateId = 'blank',
  ComicReadingDirection readingDirection = ComicReadingDirection.rtl,
  Size? singlePageDefaults,
  String title = '',
  int order = 0,
}) {
  final now = DateTime.now();
  final dims = layout.resolveDimensions(singlePageDefaults);
  var page = ComicPage(
    id: _uuid.v4(),
    title: title,
    layout: layout,
    width: dims.width.round(),
    height: dims.height.round(),
    order: order,
    readingDirection: readingDirection,
    splitSpreadOnExport: layout.isSpread,
    layers: ComicLayer.defaultLayers(),
    createdAt: now,
    updatedAt: now,
  );
  final tpl = findComicTemplateById(templateId) ?? builtinComicTemplates.first;
  if (tpl.isSpread && layout.isSpread) {
    page = applyTemplateToPage(page, tpl, section: -1);
  } else {
    for (var s = 0; s < layout.sections; s++) {
      page = applyTemplateToPage(page, tpl, section: s);
    }
  }
  return page;
}

/// 将当前页（指定半页）手动画框几何导出为用户自定义模板（剥离图片与生图参数）。
ComicTemplate createTemplateFromPage(
  ComicPage page, {
  required String name,
  int section = 0,
  List<String> tags = const [],
}) {
  final now = DateTime.now();
  final ready = page.ensureLayers();
  final visibleLayerIds = ready.layers
      .where((l) => l.visible)
      .map((l) => l.id)
      .toSet();
  final bounds = sectionBounds(ready, section);
  final content = comicContentBounds(ready, section);
  final templateScale = ((content.left - bounds.left) / comicPageMargin).clamp(
    0.25,
    2.0,
  );

  final layerById = {for (final l in ready.layers) l.id: l};
  final templatePanels = <ComicTemplatePanel>[];
  for (final panel in ready.panels) {
    if (!visibleLayerIds.contains(panel.layerId)) continue;
    if (panel.type != ComicPanelType.overlay && panel.section != section) {
      continue;
    }
    final pts = panel.type == ComicPanelType.overlay
        ? clipToBounds(panel.points, bounds)
        : panel.points;
    if (!isUsablePolygon(pts, minimumSize: 12.0 * templateScale)) continue;
    final srcLayer = layerById[panel.layerId];
    final customLayerName =
        srcLayer != null &&
            srcLayer.id != 'panels' &&
            srcLayer.id != 'overlays' &&
            srcLayer.name.trim().isNotEmpty
        ? srcLayer.name.trim()
        : null;
    templatePanels.add(
      ComicTemplatePanel(
        type: panel.type,
        borderWidth: panel.borderWidth,
        borderColorValue: panel.borderColorValue,
        layerName: customLayerName,
        defaultOpacity: srcLayer?.opacity ?? 1.0,
        points: pts
            .map(
              (p) => Offset(
                (p.dx - content.left) / content.width,
                (p.dy - content.top) / content.height,
              ),
            )
            .toList(),
      ),
    );
  }

  return ComicTemplate(
    id: _uuid.v4(),
    nameZh: name.trim().isEmpty ? '自定义模板' : name.trim(),
    nameEn: name.trim().isEmpty ? 'Custom template' : name.trim(),
    category: ComicTemplateCategory.custom,
    panels: templatePanels,
    gutter: 0.0,
    custom: true,
    isSpread: section == -1 && ready.layout.isSpread,
    tags: tags,
    readingDirection: ready.readingDirection,
    aspectRatio: bounds.width / math.max(1.0, bounds.height),
    createdAt: now,
    updatedAt: now,
  );
}
