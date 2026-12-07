import 'dart:typed_data';

import 'package:collection/collection.dart';

import '../../../core/enums/precise_ref_type.dart';
import '../character/character_prompt.dart' as char_model;
import '../image/image_params.dart';
import '../prompt/prompt_preset_mode.dart';
import '../vibe/vibe_reference.dart';

/// 分镜私有 Vibe 参考项（元数据 + 相对工程目录的原始图片/缩略图路径）。
class ComicVibeRefEntry {
  const ComicVibeRefEntry({
    required this.reference,
    this.rawImagePath,
    this.thumbnailPath,
  });

  final VibeReference reference;

  /// 原始图像相对路径（例如 `assets/refs/<id>.png`），仅 rawImage 模式需要。
  final String? rawImagePath;

  /// 缩略图相对路径（可选）。
  final String? thumbnailPath;

  ComicVibeRefEntry copyWith({
    VibeReference? reference,
    String? rawImagePath,
    bool clearRawImagePath = false,
    String? thumbnailPath,
    bool clearThumbnailPath = false,
  }) {
    return ComicVibeRefEntry(
      reference: reference ?? this.reference,
      rawImagePath: clearRawImagePath
          ? null
          : (rawImagePath ?? this.rawImagePath),
      thumbnailPath: clearThumbnailPath
          ? null
          : (thumbnailPath ?? this.thumbnailPath),
    );
  }

  Map<String, dynamic> toJson() => {
    'reference': reference.toJson(),
    if (rawImagePath != null) 'rawImagePath': rawImagePath,
    if (thumbnailPath != null) 'thumbnailPath': thumbnailPath,
  };

  factory ComicVibeRefEntry.fromJson(Map<String, dynamic> json) {
    return ComicVibeRefEntry(
      reference: VibeReference.fromJson(
        Map<String, dynamic>.from(json['reference'] as Map),
      ),
      rawImagePath: json['rawImagePath'] as String?,
      thumbnailPath: json['thumbnailPath'] as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ComicVibeRefEntry &&
      reference == other.reference &&
      rawImagePath == other.rawImagePath &&
      thumbnailPath == other.thumbnailPath;

  @override
  int get hashCode => Object.hash(reference, rawImagePath, thumbnailPath);
}

/// 分镜私有 Precise Reference 参考项（支持随工程目录持久化与导入导出）。
class ComicPreciseRefEntry {
  const ComicPreciseRefEntry({
    required this.id,
    required this.imagePath,
    this.type = PreciseRefType.characterAndStyle,
    this.preferSameOutfit,
    this.strength = 1.0,
    this.fidelity = 1.0,
    this.enabled = true,
    this.displayName = '',
  });

  final String id;

  /// 相对工程目录的图片路径（例如 `assets/refs/pr_<id>.png`）。
  final String imagePath;
  final PreciseRefType type;
  final bool? preferSameOutfit;
  final double strength;
  final double fidelity;
  final bool enabled;
  final String displayName;

  /// 将持久化条目与磁盘字节合成为 WOF 原生 [PreciseReference]。
  PreciseReference toPreciseReference(Uint8List bytes) {
    return PreciseReference(
      image: bytes,
      type: type,
      preferSameOutfit: preferSameOutfit,
      strength: strength,
      fidelity: fidelity,
      enabled: enabled,
    );
  }

  ComicPreciseRefEntry copyWith({
    String? id,
    String? imagePath,
    PreciseRefType? type,
    bool? preferSameOutfit,
    bool clearPreferSameOutfit = false,
    double? strength,
    double? fidelity,
    bool? enabled,
    String? displayName,
  }) {
    return ComicPreciseRefEntry(
      id: id ?? this.id,
      imagePath: imagePath ?? this.imagePath,
      type: type ?? this.type,
      preferSameOutfit: clearPreferSameOutfit
          ? null
          : (preferSameOutfit ?? this.preferSameOutfit),
      strength: strength ?? this.strength,
      fidelity: fidelity ?? this.fidelity,
      enabled: enabled ?? this.enabled,
      displayName: displayName ?? this.displayName,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'imagePath': imagePath,
    'type': type.name,
    if (preferSameOutfit != null) 'preferSameOutfit': preferSameOutfit,
    'strength': strength,
    'fidelity': fidelity,
    'enabled': enabled,
    if (displayName.isNotEmpty) 'displayName': displayName,
  };

  factory ComicPreciseRefEntry.fromJson(Map<String, dynamic> json) {
    return ComicPreciseRefEntry(
      id: json['id'] as String? ?? '',
      imagePath: json['imagePath'] as String? ?? '',
      type:
          PreciseRefType.values.asNameMap()[json['type']] ??
          PreciseRefType.characterAndStyle,
      preferSameOutfit: json['preferSameOutfit'] as bool?,
      strength: (json['strength'] as num?)?.toDouble() ?? 1.0,
      fidelity: (json['fidelity'] as num?)?.toDouble() ?? 1.0,
      enabled: json['enabled'] as bool? ?? true,
      displayName: json['displayName'] as String? ?? '',
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ComicPreciseRefEntry &&
      id == other.id &&
      imagePath == other.imagePath &&
      type == other.type &&
      preferSameOutfit == other.preferSameOutfit &&
      strength == other.strength &&
      fidelity == other.fidelity &&
      enabled == other.enabled &&
      displayName == other.displayName;

  @override
  int get hashCode => Object.hash(
    id,
    imagePath,
    type,
    preferSameOutfit,
    strength,
    fidelity,
    enabled,
    displayName,
  );
}

/// 单个分镜格完全独立的生图配置快照。
///
/// 与主生图页状态完全隔离：切换分镜或切页时直接读写此对象，绝不污染主生图状态。
class ComicPanelGenConfig {
  const ComicPanelGenConfig({
    this.imageParams = const ImageParams(),
    this.characterConfig = const char_model.CharacterPromptConfig(),
    this.qualityPresetMode = PromptPresetMode.naiDefault,
    this.ucPresetMode = PromptPresetMode.naiDefault,
    this.img2imgEnabled = false,
    this.sourceImagePath,
    this.maskImagePath,
    this.vibeReferences = const [],
    this.preciseReferences = const [],
    this.promptPillJson,
    this.negativePillJson,
    this.characterPromptPillJsons = const {},
    this.characterNegativePillJsons = const {},
    this.lastGeneratedSeed,
    this.batchCount = 1,
    this.savedAt,
  });

  /// WOF 原生生成参数（模型、宽高、步数、CFG、采样器、种子、正负提示词、V5 选项等）。
  final ImageParams imageParams;

  /// WOF 原生多角色配置（角色提示词、负词、启用状态、AI/自定义坐标）。
  final char_model.CharacterPromptConfig characterConfig;

  /// 质量词预设模式。
  final PromptPresetMode qualityPresetMode;

  /// 负面词预设模式。
  final PromptPresetMode ucPresetMode;

  /// 是否启用图生图。
  final bool img2imgEnabled;

  /// 图生图源图相对路径（位于 `assets/refs/`）。
  final String? sourceImagePath;

  /// 局部重绘蒙版相对路径（位于 `assets/refs/`）。
  final String? maskImagePath;

  /// 分镜私有 Vibe Transfer 列表。
  final List<ComicVibeRefEntry> vibeReferences;

  /// 分镜私有 Precise Reference 列表。
  final List<ComicPreciseRefEntry> preciseReferences;

  /// 正向提示词药丸编辑器 `PillDocument.toJson()` 快照。
  final Map<String, dynamic>? promptPillJson;

  /// 负向提示词药丸编辑器 `PillDocument.toJson()` 快照。
  final Map<String, dynamic>? negativePillJson;

  /// 各角色正向药丸文档快照（key = character.id）。
  final Map<String, Map<String, dynamic>> characterPromptPillJsons;

  /// 各角色负向药丸文档快照（key = character.id）。
  final Map<String, Map<String, dynamic>> characterNegativePillJsons;

  /// 最近一次成功生图使用的种子，方便复用或锁定。
  final int? lastGeneratedSeed;

  /// 单分镜连续生成批次数量（1..8）。
  final int batchCount;

  /// 最近一次保存参数的时间戳。
  final DateTime? savedAt;

  /// 是否已配置过有效提示词或参考图（用于右侧列表“已设参”状态点显示）。
  bool get hasConfiguredTask =>
      imageParams.prompt.trim().isNotEmpty ||
      characterConfig.characters.any(
        (c) => c.enabled && c.prompt.trim().isNotEmpty,
      ) ||
      vibeReferences.any((v) => v.reference.enabled) ||
      preciseReferences.any((p) => p.enabled) ||
      savedAt != null;

  /// 将多角色配置转为 [ImageParams.characters] 请求列表。
  List<CharacterPrompt> buildRequestCharacters() {
    final normalized = characterConfig.normalizeCustomPositions();
    final useCoords = !normalized.globalAiChoice;
    return [
      for (final c in normalized.characters)
        if (c.enabled && c.prompt.trim().isNotEmpty)
          () {
            final pos = normalized.resolvePosition(c);
            return CharacterPrompt(
              prompt: c.prompt,
              negativePrompt: c.negativePrompt,
              positionX: useCoords ? pos.column : null,
              positionY: useCoords ? pos.row : null,
              position: useCoords && !imageParams.modelSpec.freeformCharacterPosition
                  ? pos.toNaiString()
                  : null,
            );
          }(),
    ];
  }

  /// 组合用于发送给 `ImageGenerationService` 的 [ImageParams]。
  ///
  /// [sourceBytes]、[maskBytes]、[vibeReferencesLoaded]、[preciseReferencesLoaded]
  /// 由编排器从工程目录按需读取后传入。
  ImageParams toRequestImageParams({
    Uint8List? sourceBytes,
    Uint8List? maskBytes,
    List<VibeReference>? vibeReferencesLoaded,
    List<PreciseReference>? preciseReferencesLoaded,
  }) {
    final effectiveChars = buildRequestCharacters();
    final useCoords = !characterConfig.globalAiChoice && effectiveChars.isNotEmpty;
    final hasSource = img2imgEnabled && sourceBytes != null && sourceBytes.isNotEmpty;
    final hasMask = hasSource && maskBytes != null && maskBytes.isNotEmpty;
    final action = hasMask
        ? ImageGenerationAction.infill
        : (hasSource ? ImageGenerationAction.img2img : ImageGenerationAction.generate);
    return imageParams.copyWith(
      action: action,
      sourceImage: hasSource ? sourceBytes : null,
      maskImage: hasMask ? maskBytes : null,
      useCoords: useCoords,
      characters: effectiveChars,
      vibeReferencesV4:
          vibeReferencesLoaded ??
          vibeReferences.map((e) => e.reference).toList(),
      preciseReferences: preciseReferencesLoaded ?? const [],
    );
  }

  ComicPanelGenConfig copyWith({
    ImageParams? imageParams,
    char_model.CharacterPromptConfig? characterConfig,
    PromptPresetMode? qualityPresetMode,
    PromptPresetMode? ucPresetMode,
    bool? img2imgEnabled,
    String? sourceImagePath,
    bool clearSourceImagePath = false,
    String? maskImagePath,
    bool clearMaskImagePath = false,
    List<ComicVibeRefEntry>? vibeReferences,
    List<ComicPreciseRefEntry>? preciseReferences,
    Map<String, dynamic>? promptPillJson,
    bool clearPromptPillJson = false,
    Map<String, dynamic>? negativePillJson,
    bool clearNegativePillJson = false,
    Map<String, Map<String, dynamic>>? characterPromptPillJsons,
    Map<String, Map<String, dynamic>>? characterNegativePillJsons,
    int? lastGeneratedSeed,
    bool clearLastGeneratedSeed = false,
    int? batchCount,
    DateTime? savedAt,
  }) {
    return ComicPanelGenConfig(
      imageParams: imageParams ?? this.imageParams,
      characterConfig: characterConfig ?? this.characterConfig,
      qualityPresetMode: qualityPresetMode ?? this.qualityPresetMode,
      ucPresetMode: ucPresetMode ?? this.ucPresetMode,
      img2imgEnabled: img2imgEnabled ?? this.img2imgEnabled,
      sourceImagePath: clearSourceImagePath
          ? null
          : (sourceImagePath ?? this.sourceImagePath),
      maskImagePath: clearMaskImagePath
          ? null
          : (maskImagePath ?? this.maskImagePath),
      vibeReferences: vibeReferences ?? this.vibeReferences,
      preciseReferences: preciseReferences ?? this.preciseReferences,
      promptPillJson: clearPromptPillJson
          ? null
          : (promptPillJson ?? this.promptPillJson),
      negativePillJson: clearNegativePillJson
          ? null
          : (negativePillJson ?? this.negativePillJson),
      characterPromptPillJsons:
          characterPromptPillJsons ?? this.characterPromptPillJsons,
      characterNegativePillJsons:
          characterNegativePillJsons ?? this.characterNegativePillJsons,
      lastGeneratedSeed: clearLastGeneratedSeed
          ? null
          : (lastGeneratedSeed ?? this.lastGeneratedSeed),
      batchCount: batchCount ?? this.batchCount,
      savedAt: savedAt ?? this.savedAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'imageParams': imageParams.toJson(),
    'characterConfig': characterConfig.toJson(),
    'qualityPresetMode': qualityPresetMode.name,
    'ucPresetMode': ucPresetMode.name,
    'img2imgEnabled': img2imgEnabled,
    if (sourceImagePath != null) 'sourceImagePath': sourceImagePath,
    if (maskImagePath != null) 'maskImagePath': maskImagePath,
    if (vibeReferences.isNotEmpty)
      'vibeReferences': vibeReferences.map((e) => e.toJson()).toList(),
    if (preciseReferences.isNotEmpty)
      'preciseReferences': preciseReferences.map((e) => e.toJson()).toList(),
    if (promptPillJson != null) 'promptPillJson': promptPillJson,
    if (negativePillJson != null) 'negativePillJson': negativePillJson,
    if (characterPromptPillJsons.isNotEmpty)
      'characterPromptPillJsons': characterPromptPillJsons,
    if (characterNegativePillJsons.isNotEmpty)
      'characterNegativePillJsons': characterNegativePillJsons,
    if (lastGeneratedSeed != null) 'lastGeneratedSeed': lastGeneratedSeed,
    'batchCount': batchCount,
    if (savedAt != null) 'savedAt': savedAt!.toIso8601String(),
  };

  factory ComicPanelGenConfig.fromJson(Map<String, dynamic> json) {
    Map<String, Map<String, dynamic>> parseNestedMap(Object? raw) {
      if (raw is! Map) return const {};
      final result = <String, Map<String, dynamic>>{};
      for (final entry in raw.entries) {
        if (entry.key is String && entry.value is Map) {
          result[entry.key as String] = Map<String, dynamic>.from(
            entry.value as Map,
          );
        }
      }
      return result;
    }

    return ComicPanelGenConfig(
      imageParams: json['imageParams'] is Map
          ? ImageParams.fromJson(
              Map<String, dynamic>.from(json['imageParams'] as Map),
            )
          : const ImageParams(),
      characterConfig: json['characterConfig'] is Map
          ? char_model.CharacterPromptConfig.fromJson(
              Map<String, dynamic>.from(json['characterConfig'] as Map),
            )
          : const char_model.CharacterPromptConfig(),
      qualityPresetMode:
          PromptPresetMode.values.asNameMap()[json['qualityPresetMode']] ??
          PromptPresetMode.naiDefault,
      ucPresetMode:
          PromptPresetMode.values.asNameMap()[json['ucPresetMode']] ??
          PromptPresetMode.naiDefault,
      img2imgEnabled: json['img2imgEnabled'] as bool? ?? false,
      sourceImagePath: json['sourceImagePath'] as String?,
      maskImagePath: json['maskImagePath'] as String?,
      vibeReferences: (json['vibeReferences'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => ComicVibeRefEntry.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      preciseReferences: (json['preciseReferences'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (e) => ComicPreciseRefEntry.fromJson(Map<String, dynamic>.from(e)),
          )
          .toList(),
      promptPillJson: json['promptPillJson'] is Map
          ? Map<String, dynamic>.from(json['promptPillJson'] as Map)
          : null,
      negativePillJson: json['negativePillJson'] is Map
          ? Map<String, dynamic>.from(json['negativePillJson'] as Map)
          : null,
      characterPromptPillJsons: parseNestedMap(
        json['characterPromptPillJsons'],
      ),
      characterNegativePillJsons: parseNestedMap(
        json['characterNegativePillJsons'],
      ),
      lastGeneratedSeed: (json['lastGeneratedSeed'] as num?)?.toInt(),
      batchCount: ((json['batchCount'] as num?)?.toInt() ?? 1).clamp(1, 8),
      savedAt: json['savedAt'] is String
          ? DateTime.tryParse(json['savedAt'] as String)
          : null,
    );
  }

  static const _deepEq = DeepCollectionEquality();

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ComicPanelGenConfig &&
      imageParams == other.imageParams &&
      characterConfig == other.characterConfig &&
      qualityPresetMode == other.qualityPresetMode &&
      ucPresetMode == other.ucPresetMode &&
      img2imgEnabled == other.img2imgEnabled &&
      sourceImagePath == other.sourceImagePath &&
      maskImagePath == other.maskImagePath &&
      _deepEq.equals(vibeReferences, other.vibeReferences) &&
      _deepEq.equals(preciseReferences, other.preciseReferences) &&
      _deepEq.equals(promptPillJson, other.promptPillJson) &&
      _deepEq.equals(negativePillJson, other.negativePillJson) &&
      _deepEq.equals(
        characterPromptPillJsons,
        other.characterPromptPillJsons,
      ) &&
      _deepEq.equals(
        characterNegativePillJsons,
        other.characterNegativePillJsons,
      ) &&
      lastGeneratedSeed == other.lastGeneratedSeed &&
      batchCount == other.batchCount &&
      savedAt == other.savedAt;

  @override
  int get hashCode => Object.hash(
    imageParams,
    characterConfig,
    qualityPresetMode,
    ucPresetMode,
    img2imgEnabled,
    sourceImagePath,
    maskImagePath,
    _deepEq.hash(vibeReferences),
    _deepEq.hash(preciseReferences),
    _deepEq.hash(promptPillJson),
    _deepEq.hash(negativePillJson),
    lastGeneratedSeed,
    batchCount,
    savedAt,
  );
}
