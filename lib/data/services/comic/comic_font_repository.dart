import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show FontWeight;

import 'package:flutter/services.dart' show AssetBundle, FontLoader, rootBundle;
import 'package:path/path.dart' as p;

import '../../../core/comic/comic_page_render_engine.dart';
import '../../../core/utils/app_logger.dart';
import '../../../core/utils/app_support_directory.dart';
import '../../../core/utils/file_explorer_utils.dart';
import '../../../presentation/providers/font_provider.dart'
    show GoogleFontPresets;
import '../../../presentation/themes/studio_typography.dart';
import '../../models/comic/comic_enums.dart';

/// 漫画工作台字体分组枚举。
enum ComicFontGroup {
  wofBuiltin(id: 'wof_builtin', labelZh: 'WOF 原生', labelEn: 'WOF Built-in'),
  claudeStyle(id: 'claude_style', labelZh: '仿 Claude', labelEn: 'Claude Style'),
  mangaDialogue(
    id: 'manga_dialogue',
    labelZh: '日漫对白',
    labelEn: 'Manga Dialogue',
  ),
  doujinSfx(id: 'doujin_sfx', labelZh: '本子/拟声', labelEn: 'Doujin & SFX'),
  cnKrModern(id: 'cn_kr_modern', labelZh: '中/韩现代', labelEn: 'CN / KR Modern'),
  system(id: 'system', labelZh: '系统字体', labelEn: 'System Fonts'),
  custom(id: 'custom', labelZh: '自定义导入', labelEn: 'Custom Fonts');

  const ComicFontGroup({
    required this.id,
    required this.labelZh,
    required this.labelEn,
  });

  final String id;
  final String labelZh;
  final String labelEn;

  static ComicFontGroup fromId(String? value) {
    for (final g in ComicFontGroup.values) {
      if (g.id == value || g.name == value) return g;
    }
    return ComicFontGroup.mangaDialogue;
  }
}

/// 漫画工作台可选字体条目（涵盖 WOF 原生、内置 16 族漫画/仿 Claude 字体、系统字体与用户自定义字体）。
class ComicFontOption {
  const ComicFontOption({
    required this.id,
    required this.family,
    required this.displayNameZh,
    required this.displayNameEn,
    required this.group,
    this.sampleText = 'そんな…嘘でしょ？',
    this.recommendedScaleX = 1.0,
    this.supportsVertical = true,
    this.isGoogleFont = false,
    this.customFilePath,
  });

  final String id;
  final String family;
  final String displayNameZh;
  final String displayNameEn;
  final ComicFontGroup group;
  final String sampleText;
  final double recommendedScaleX;
  final bool supportsVertical;
  final bool isGoogleFont;
  final String? customFilePath;

  bool get isCustom =>
      group == ComicFontGroup.custom &&
      customFilePath != null &&
      customFilePath!.isNotEmpty;

  bool matchesQuery(String rawQuery) {
    final q = rawQuery.trim().toLowerCase();
    if (q.isEmpty) return true;
    final tokens = q.split(RegExp(r'\s+')).where((t) => t.isNotEmpty);
    final haystack = <String>[
      id,
      family,
      displayNameZh,
      displayNameEn,
      group.labelZh,
      group.labelEn,
      sampleText,
    ].join(' ').toLowerCase();
    for (final token in tokens) {
      if (!haystack.contains(token)) return false;
    }
    return true;
  }

  factory ComicFontOption.fromManifestJson(Map<String, dynamic> json) {
    final family = (json['family'] as String?) ?? '';
    return ComicFontOption(
      id: (json['id'] as String?) ?? family,
      family: family,
      displayNameZh: (json['display_name_zh'] as String?) ?? family,
      displayNameEn: (json['display_name_en'] as String?) ?? family,
      group: ComicFontGroup.fromId(json['group'] as String?),
      sampleText: (json['sample_text'] as String?) ?? family,
      recommendedScaleX:
          (json['recommended_scale_x'] as num?)?.toDouble() ?? 1.0,
      supportsVertical: (json['supports_vertical'] as bool?) ?? true,
      isGoogleFont: false,
    );
  }
}

/// 一键漫画文字样式预设（完整覆盖全部高级漫画排字属性，内置 16 套 + 用户自定义）。
class ComicTextStylePreset {
  const ComicTextStylePreset({
    required this.id,
    required this.name,
    this.nameEn = '',
    this.nameJa = '',
    this.category = 'manga_dialogue',
    this.badgeZh = '',
    this.descriptionZh = '',
    this.sampleText = 'サンプル',
    this.isBuiltin = false,
    required this.fontFamily,
    this.fontSize = 28.0,
    this.fontWeightValue = 400,
    this.italic = false,
    this.slantDeg = 0.0,
    this.writingMode = ComicWritingMode.horizontalTb,
    this.letterSpacing = 0.0,
    this.lineHeight = 1.28,
    this.scaleX = 1.0,
    this.textColorValue = 0xFF111111,
    this.strokeColorValue = 0xFFFFFFFF,
    this.strokeWidth = 0.0,
    this.glowEnabled = false,
    this.glowColorValue = 0xFFFFFFFF,
    this.glowBlurRadius = 0.0,
    this.glowOffsetX = 0.0,
    this.glowOffsetY = 0.0,
    this.textBgColorValue,
    this.jitterAmount = 0.0,
    this.tateChuYoko = true,
    this.recommendedBubble,
  });

  final String id;
  final String name;
  final String nameEn;
  final String nameJa;
  final String category;
  final String badgeZh;
  final String descriptionZh;
  final String sampleText;
  final bool isBuiltin;

  final String fontFamily;
  final double fontSize;
  final int fontWeightValue;
  final bool italic;
  final double slantDeg;
  final ComicWritingMode writingMode;
  final double letterSpacing;
  final double lineHeight;
  final double scaleX;
  final int textColorValue;
  final int strokeColorValue;
  final double strokeWidth;
  final bool glowEnabled;
  final int glowColorValue;
  final double glowBlurRadius;
  final double glowOffsetX;
  final double glowOffsetY;
  final int? textBgColorValue;
  final double jitterAmount;
  final bool tateChuYoko;
  final String? recommendedBubble;

  bool get bold => fontWeightValue >= 600;

  FontWeight get fontWeight => switch (fontWeightValue) {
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

  ComicTextStylePreset copyWith({
    String? id,
    String? name,
    String? nameEn,
    String? nameJa,
    String? category,
    String? badgeZh,
    String? descriptionZh,
    String? sampleText,
    bool? isBuiltin,
    String? fontFamily,
    double? fontSize,
    int? fontWeightValue,
    bool? italic,
    double? slantDeg,
    ComicWritingMode? writingMode,
    double? letterSpacing,
    double? lineHeight,
    double? scaleX,
    int? textColorValue,
    int? strokeColorValue,
    double? strokeWidth,
    bool? glowEnabled,
    int? glowColorValue,
    double? glowBlurRadius,
    double? glowOffsetX,
    double? glowOffsetY,
    int? textBgColorValue,
    bool clearTextBgColor = false,
    double? jitterAmount,
    bool? tateChuYoko,
    String? recommendedBubble,
  }) {
    return ComicTextStylePreset(
      id: id ?? this.id,
      name: name ?? this.name,
      nameEn: nameEn ?? this.nameEn,
      nameJa: nameJa ?? this.nameJa,
      category: category ?? this.category,
      badgeZh: badgeZh ?? this.badgeZh,
      descriptionZh: descriptionZh ?? this.descriptionZh,
      sampleText: sampleText ?? this.sampleText,
      isBuiltin: isBuiltin ?? this.isBuiltin,
      fontFamily: fontFamily ?? this.fontFamily,
      fontSize: fontSize ?? this.fontSize,
      fontWeightValue: fontWeightValue ?? this.fontWeightValue,
      italic: italic ?? this.italic,
      slantDeg: slantDeg ?? this.slantDeg,
      writingMode: writingMode ?? this.writingMode,
      letterSpacing: letterSpacing ?? this.letterSpacing,
      lineHeight: lineHeight ?? this.lineHeight,
      scaleX: scaleX ?? this.scaleX,
      textColorValue: textColorValue ?? this.textColorValue,
      strokeColorValue: strokeColorValue ?? this.strokeColorValue,
      strokeWidth: strokeWidth ?? this.strokeWidth,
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
      recommendedBubble: recommendedBubble ?? this.recommendedBubble,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'name_en': nameEn,
    'name_ja': nameJa,
    'category': category,
    'badge_zh': badgeZh,
    'description_zh': descriptionZh,
    'sample_text': sampleText,
    'is_builtin': isBuiltin,
    'font_family': fontFamily,
    'font_size': fontSize,
    'font_weight_value': fontWeightValue,
    'italic': italic,
    'slant_deg': slantDeg,
    'writing_mode': writingMode.name,
    'letter_spacing': letterSpacing,
    'line_height': lineHeight,
    'scale_x': scaleX,
    'text_color_value': textColorValue,
    'stroke_color_value': strokeColorValue,
    'stroke_width': strokeWidth,
    'glow_enabled': glowEnabled,
    'glow_color_value': glowColorValue,
    'glow_blur_radius': glowBlurRadius,
    'glow_offset_x': glowOffsetX,
    'glow_offset_y': glowOffsetY,
    if (textBgColorValue != null) 'text_bg_color_value': textBgColorValue,
    'jitter_amount': jitterAmount,
    'tate_chu_yoko': tateChuYoko,
    if (recommendedBubble != null) 'recommended_bubble': recommendedBubble,
  };

  /// 同时兼容 `assets/comic_fonts/text_style_presets.json` 规范字段与用户自定义 JSON 字段。
  factory ComicTextStylePreset.fromJson(
    Map<String, dynamic> json, {
    bool? isBuiltinOverride,
  }) {
    final bool hasBoldFlag = (json['bold'] as bool?) ?? false;
    final int weightValue =
        (json['font_weight_value'] as num?)?.toInt() ??
        (hasBoldFlag ? 700 : 400);

    final int? parsedGlowColor =
        _parseColorValue(json['glow_color_value']) ??
        _parseColorValue(json['shadow_color']);
    final double blurRadius =
        (json['glow_blur_radius'] as num?)?.toDouble() ??
        (json['shadow_blur'] as num?)?.toDouble() ??
        0.0;
    final double offsetX =
        (json['glow_offset_x'] as num?)?.toDouble() ??
        (json['shadow_offset_x'] as num?)?.toDouble() ??
        0.0;
    final double offsetY =
        (json['glow_offset_y'] as num?)?.toDouble() ??
        (json['shadow_offset_y'] as num?)?.toDouble() ??
        0.0;
    final bool glowEnabled =
        (json['glow_enabled'] as bool?) ??
        (parsedGlowColor != null &&
            (blurRadius > 0 || offsetX != 0 || offsetY != 0));

    return ComicTextStylePreset(
      id: (json['id'] as String?) ?? '',
      name:
          (json['name'] as String?) ??
          (json['name_zh'] as String?) ??
          (json['id'] as String?) ??
          '自定义样式',
      nameEn: (json['name_en'] as String?) ?? '',
      nameJa: (json['name_ja'] as String?) ?? '',
      category: (json['category'] as String?) ?? 'custom',
      badgeZh: (json['badge_zh'] as String?) ?? '',
      descriptionZh: (json['description_zh'] as String?) ?? '',
      sampleText: (json['sample_text'] as String?) ?? 'サンプル',
      isBuiltin: isBuiltinOverride ?? ((json['is_builtin'] as bool?) ?? false),
      fontFamily: (json['font_family'] as String?) ?? StudioTypography.cjk,
      fontSize: (json['font_size'] as num?)?.toDouble() ?? 28.0,
      fontWeightValue: weightValue,
      italic: (json['italic'] as bool?) ?? false,
      slantDeg:
          (json['slant_deg'] as num?)?.toDouble() ??
          (json['skew_x_deg'] as num?)?.toDouble() ??
          0.0,
      writingMode: ComicWritingMode.fromName(json['writing_mode'] as String?),
      letterSpacing: (json['letter_spacing'] as num?)?.toDouble() ?? 0.0,
      lineHeight: (json['line_height'] as num?)?.toDouble() ?? 1.28,
      scaleX: (json['scale_x'] as num?)?.toDouble() ?? 1.0,
      textColorValue:
          _parseColorValue(json['text_color_value']) ??
          _parseColorValue(json['text_color']) ??
          0xFF111111,
      strokeColorValue:
          _parseColorValue(json['stroke_color_value']) ??
          _parseColorValue(json['stroke_color']) ??
          0xFFFFFFFF,
      strokeWidth: (json['stroke_width'] as num?)?.toDouble() ?? 0.0,
      glowEnabled: glowEnabled,
      glowColorValue: parsedGlowColor ?? 0xFFFFFFFF,
      glowBlurRadius: blurRadius,
      glowOffsetX: offsetX,
      glowOffsetY: offsetY,
      textBgColorValue:
          _parseColorValue(json['text_bg_color_value']) ??
          _parseColorValue(json['text_bg_color']),
      jitterAmount:
          (json['jitter_amount'] as num?)?.toDouble() ??
          (json['jitter_px'] as num?)?.toDouble() ??
          0.0,
      tateChuYoko: (json['tate_chu_yoko'] as bool?) ?? true,
      recommendedBubble: json['recommended_bubble'] as String?,
    );
  }

  static int? _parseColorValue(Object? raw) {
    if (raw == null) return null;
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    if (raw is String) {
      var s = raw.trim();
      if (s.isEmpty) return null;
      if (s.startsWith('#')) s = s.substring(1);
      if (s.startsWith('0x') || s.startsWith('0X')) s = s.substring(2);
      if (s.length == 6) s = 'FF$s';
      if (s.length == 8) return int.tryParse(s, radix: 16);
    }
    return null;
  }
}

/// WOF 漫画字体与文字样式预设仓储：
/// - 整合 WOF 原生字体 + GoogleFontPresets
/// - 读取内置 `assets/comic_fonts/fonts_manifest.json`（16 族仿 Claude / 日漫 / 本子 / 中韩字体）
/// - 热扫描 `user-data/comic_fonts/` 下用户自放的 `.ttf`/`.otf` 并用 `FontLoader` 动态注册到引擎
/// - 读取内置 `assets/comic_fonts/text_style_presets.json`（16 套）并原子持久化用户自定义预设
class ComicFontRepository {
  ComicFontRepository({
    Future<String> Function(String folder)? resolveUserAssetPath,
  }) : _resolveUserAssetPath = resolveUserAssetPath ?? getUserAssetPath;

  static const String assetRoot = 'assets/comic_fonts';
  static const String manifestAssetPath = '$assetRoot/fonts_manifest.json';
  static const String presetsAssetPath = '$assetRoot/text_style_presets.json';
  static const String userFolderName = 'comic_fonts';
  static const String customPresetsFileName = 'custom_text_presets.json';
  static const Set<String> supportedExtensions = {'.ttf', '.otf'};

  final Future<String> Function(String folder) _resolveUserAssetPath;

  /// 已通过 `FontLoader` 注册的自定义字体缓存签名（path -> mtime），避免重复灌入引擎内存。
  final Map<String, int> _registeredCustomFontMtimes = <String, int>{};

  Future<String> getCustomFontsPath() => _resolveUserAssetPath(userFolderName);

  Future<String> _getCustomPresetsPath() async =>
      p.join(await getCustomFontsPath(), customPresetsFileName);

  /// 确保 `user-data/comic_fonts/` 目录存在并写入简明导入说明。
  Future<Directory> ensureCustomFontsDir() async {
    final path = await getCustomFontsPath();
    final dir = Directory(path);
    final existed = await dir.exists();
    if (!existed) {
      await dir.create(recursive: true);
      final readme = File(p.join(path, 'README_字体导入说明.txt'));
      if (!await readme.exists()) {
        await readme.writeAsString(
          'W.O.F NAI Studio 漫画工作台 — 自定义字体目录说明\n'
          '==============================================\n'
          '1. 将任意 .ttf 或 .otf 字体文件放入本目录。\n'
          '2. 在漫画工作台字体选择器中点击「刷新字体」，即可通过 FontLoader 动态加载并立刻使用。\n'
          '3. 自定义保存的文字样式模板位于同目录 custom_text_presets.json。\n',
          flush: true,
        );
      }
    }
    return dir;
  }

  /// WOF 原生自带字体 + GoogleFontPresets 全部在线/内置预设。
  List<ComicFontOption> loadWofBuiltinAndGoogleFonts() {
    final list = <ComicFontOption>[
      const ComicFontOption(
        id: 'wof_harmonyos_sans',
        family: StudioTypography.cjk,
        displayNameZh: '鸿蒙黑体（WOF 默认）',
        displayNameEn: 'HarmonyOS Sans SC',
        group: ComicFontGroup.wofBuiltin,
        sampleText: 'WOF 原生默认中文字体，清晰均衡。',
        recommendedScaleX: 1.0,
        supportsVertical: true,
      ),
      const ComicFontOption(
        id: 'wof_geist',
        family: StudioTypography.sans,
        displayNameZh: 'Geist（WOF 现代英文）',
        displayNameEn: 'Geist Sans',
        group: ComicFontGroup.wofBuiltin,
        sampleText: 'W.O.F NAI Studio Comic Workbench',
        recommendedScaleX: 1.0,
        supportsVertical: false,
      ),
      const ComicFontOption(
        id: 'wof_geist_mono',
        family: StudioTypography.mono,
        displayNameZh: 'Geist Mono（WOF 等宽）',
        displayNameEn: 'Geist Mono',
        group: ComicFontGroup.wofBuiltin,
        sampleText: 'SCENE 04 // 02:18:45',
        recommendedScaleX: 1.0,
        supportsVertical: false,
      ),
      const ComicFontOption(
        id: 'wof_geist_pixel',
        family: StudioTypography.pixel,
        displayNameZh: 'Geist Pixel（像素风）',
        displayNameEn: 'Geist Pixel Line',
        group: ComicFontGroup.wofBuiltin,
        sampleText: 'LEVEL UP!! GAME START',
        recommendedScaleX: 1.0,
        supportsVertical: false,
      ),
    ];

    for (final preset in GoogleFontPresets.all) {
      list.add(
        ComicFontOption(
          id: 'google_${preset.fontFamily.toLowerCase().replaceAll(' ', '_')}',
          family: preset.fontFamily,
          displayNameZh: '${preset.displayName}（Google Fonts）',
          displayNameEn: preset.fontFamily,
          group: ComicFontGroup.wofBuiltin,
          sampleText: '${preset.displayName} / ${preset.fontFamily}',
          recommendedScaleX: 1.0,
          supportsVertical: true,
          isGoogleFont: true,
        ),
      );
    }
    return list;
  }

  /// 读取随包内置的 16 族漫画与仿 Claude 字体清单。
  Future<List<ComicFontOption>> loadBundledComicFonts({
    AssetBundle? bundle,
  }) async {
    final b = bundle ?? rootBundle;
    final raw = await b.loadString(manifestAssetPath);
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final rawFonts = decoded['fonts'];
    if (rawFonts is! List) return const <ComicFontOption>[];
    return rawFonts
        .whereType<Map<String, dynamic>>()
        .map(ComicFontOption.fromManifestJson)
        .toList(growable: false);
  }

  /// 扫描 `user-data/comic_fonts/` 下所有 `.ttf`/`.otf` 并调用 `FontLoader` 动态注册进引擎。
  Future<List<ComicFontOption>> scanAndRegisterCustomFonts() async {
    final dir = await ensureCustomFontsDir();
    final rootPath = dir.path;
    final results = <ComicFontOption>[];
    var registeredAnyNew = false;

    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final ext = p.extension(entity.path).toLowerCase();
      if (!supportedExtensions.contains(ext)) continue;

      final relPath = p.relative(entity.path, from: rootPath);
      final parts = p.split(relPath);
      if (parts.any((segment) => segment.startsWith('.'))) continue;

      final stem = p.basenameWithoutExtension(entity.path);
      final displayName = _cleanFontDisplayName(stem);
      // 使用稳定且无冲突的自定义 family 名，确保与系统字体不互相遮蔽。
      final familyName = displayName;

      try {
        final stat = await entity.stat();
        final mtime = stat.modified.millisecondsSinceEpoch;
        if (_registeredCustomFontMtimes[entity.path] != mtime) {
          final bytes = await entity.readAsBytes();
          final loader = FontLoader(familyName)
            ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
          await loader.load();
          _registeredCustomFontMtimes[entity.path] = mtime;
          registeredAnyNew = true;
        }

        final relPosix = parts.join('/');
        results.add(
          ComicFontOption(
            id: 'custom:$relPosix',
            family: familyName,
            displayNameZh: displayName,
            displayNameEn: displayName,
            group: ComicFontGroup.custom,
            sampleText: '$displayName · 漫画示例 Aa 123',
            recommendedScaleX: 1.0,
            supportsVertical: true,
            isGoogleFont: false,
            customFilePath: entity.path,
          ),
        );
      } catch (e) {
        AppLogger.w(
          'Failed to register custom comic font ${entity.path}: $e',
          'ComicFontRepository',
        );
      }
    }

    if (registeredAnyNew) {
      // 清空文字离屏 Picture 缓存并递增版本，避免画布与导出继续复用注册前的回退字形。
      ComicPageRenderEngine.clearTextRenderCache();
    }

    results.sort(
      (a, b) => a.displayNameZh.toLowerCase().compareTo(
        b.displayNameZh.toLowerCase(),
      ),
    );
    return results;
  }

  /// 复制并动态注册用户导入的 `.ttf`/`.otf` 字体文件。
  Future<ComicFontOption?> importCustomFontFile(String sourceFilePath) async {
    final src = File(sourceFilePath);
    if (!await src.exists()) return null;
    final ext = p.extension(src.path).toLowerCase();
    if (!supportedExtensions.contains(ext)) return null;

    final customDir = await ensureCustomFontsDir();
    final fileName = p.basename(src.path);
    var dstPath = p.join(customDir.path, fileName);
    if (await File(dstPath).exists()) {
      final stem = p.basenameWithoutExtension(fileName);
      final ts = DateTime.now().millisecondsSinceEpoch;
      dstPath = p.join(customDir.path, '${stem}_$ts$ext');
    }
    await src.copy(dstPath);

    final scanned = await scanAndRegisterCustomFonts();
    for (final option in scanned) {
      if (option.customFilePath != null &&
          p.equals(option.customFilePath!, dstPath)) {
        return option;
      }
    }
    return null;
  }

  /// 安全删除自定义字体（仅限 `user-data/comic_fonts/` 内文件）。
  Future<bool> deleteCustomFont(ComicFontOption option) async {
    if (!option.isCustom || option.customFilePath == null) return false;
    final root = p.canonicalize(await getCustomFontsPath());
    final target = p.canonicalize(option.customFilePath!);
    if (!p.isWithin(root, target)) return false;
    final file = File(target);
    if (!await file.exists()) return false;
    await file.delete();
    _registeredCustomFontMtimes.remove(option.customFilePath);
    return true;
  }

  /// 在系统资源管理器中一键打开 `user-data/comic_fonts/`。
  Future<void> openCustomFontsFolder() async {
    final dir = await ensureCustomFontsDir();
    await FileExplorerUtils.openDirectory(dir.path);
  }

  /// 读取内置 16 套漫画文字样式预设。
  Future<List<ComicTextStylePreset>> loadBuiltinTextPresets({
    AssetBundle? bundle,
  }) async {
    final b = bundle ?? rootBundle;
    final raw = await b.loadString(presetsAssetPath);
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final rawPresets = decoded['presets'];
    if (rawPresets is! List) return const <ComicTextStylePreset>[];
    return rawPresets
        .whereType<Map<String, dynamic>>()
        .map(
          (item) => ComicTextStylePreset.fromJson(item, isBuiltinOverride: true),
        )
        .toList(growable: false);
  }

  /// 读取用户保存的自定义文字样式预设。
  Future<List<ComicTextStylePreset>> loadCustomTextPresets() async {
    try {
      final file = File(await _getCustomPresetsPath());
      if (!await file.exists()) return const <ComicTextStylePreset>[];
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) {
        return const <ComicTextStylePreset>[];
      }
      final rawPresets = decoded['presets'];
      if (rawPresets is! List) return const <ComicTextStylePreset>[];
      return rawPresets
          .whereType<Map<String, dynamic>>()
          .map(
            (item) =>
                ComicTextStylePreset.fromJson(item, isBuiltinOverride: false),
          )
          .toList(growable: false);
    } catch (e) {
      AppLogger.w(
        'Failed to load custom comic text presets: $e',
        'ComicFontRepository',
      );
      return const <ComicTextStylePreset>[];
    }
  }

  /// 原子写入用户自定义文字样式预设至 `user-data/comic_fonts/custom_text_presets.json`。
  Future<void> saveCustomTextPresets(List<ComicTextStylePreset> presets) async {
    final targetPath = await _getCustomPresetsPath();
    final targetFile = File(targetPath);
    await targetFile.parent.create(recursive: true);
    final tmpFile = File('$targetPath.tmp');
    final payload = <String, dynamic>{
      'schema_version': 1,
      'updated_at': DateTime.now().toIso8601String(),
      'presets': presets
          .map((e) => e.copyWith(isBuiltin: false).toJson())
          .toList(growable: false),
    };
    final encoded = const JsonEncoder.withIndent('  ').convert(payload);
    await tmpFile.writeAsString(encoded, flush: true);
    if (await targetFile.exists()) {
      await targetFile.delete();
    }
    await tmpFile.rename(targetPath);
  }

  String _cleanFontDisplayName(String stem) {
    final cleaned = stem.replaceAll(RegExp(r'[_-]+'), ' ').trim();
    return cleaned.isEmpty ? stem : cleaned;
  }
}
