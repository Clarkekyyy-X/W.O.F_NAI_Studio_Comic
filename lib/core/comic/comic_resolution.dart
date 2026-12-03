import 'dart:math' as math;
import 'dart:ui';

import '../services/anlas_calculator.dart';

/// 漫画分镜自动推荐分辨率的档位类别。
enum ComicResolutionTier {
  opusFree,
  standard,
  highRes,
}

/// 单个分辨率候选方案。
class ComicResolutionOption {
  const ComicResolutionOption({
    required this.tier,
    required this.width,
    required this.height,
    required this.aspectError,
    required this.estimatedAnlas,
    required this.isOpusFreeEligible,
  });

  final ComicResolutionTier tier;
  final int width;
  final int height;
  final double aspectError;
  final int estimatedAnlas;
  final bool isOpusFreeEligible;

  int get pixelCount => width * height;
  double get aspectRatio => width / height;
  String get label => '$width × $height';
}

/// 分镜自动推荐分辨率完整结果（含首选推荐 + 多档可选方案）。
class ComicResolutionRecommendation {
  const ComicResolutionRecommendation({
    required this.primary,
    required this.options,
    required this.panelAspectRatio,
  });

  final ComicResolutionOption primary;
  final List<ComicResolutionOption> options;
  final double panelAspectRatio;
}

/// 精准移植 NovelAI Local `getPanelResolutionParameters` 的对数比例最优匹配算法。
///
/// 约束：
/// - 宽高均为 64 倍数，且最小边 `minDimension = 512`；
/// - Opus 免费档：`maxProduct = 1,048,576` (`1024×1024`)，`maxDimension = 2048`；
/// - 高清大图档：`maxProduct = 3,145,728` (约 `2048×1536` / `4096×768`)，`maxDimension = 4096`；
/// - 目标函数：最小化 `|ln((w/h) / (panelW/panelH))|`（保证横竖完全对称），同等误差取最大面积。
ComicResolutionRecommendation recommendPanelResolution(
  Rect panelBounds, {
  required String model,
  bool preferOpusFree = true,
  bool isOpus = true,
  bool opusUsageExhausted = false,
  int steps = 28,
  bool smea = false,
  bool smeaDyn = false,
}) {
  final rawW = panelBounds.width <= 0 ? 1.0 : panelBounds.width;
  final rawH = panelBounds.height <= 0 ? 1.0 : panelBounds.height;
  final ratio = rawW / rawH;

  ComicResolutionOption solveTier({
    required ComicResolutionTier tier,
    required int maxProduct,
    required int maxDimension,
    int minDimension = 512,
  }) {
    var bestW = 1024;
    var bestH = 1024;
    var bestDiff = double.infinity;
    var bestArea = 0;

    for (var w = minDimension; w <= maxDimension; w += 64) {
      for (var h = minDimension; h <= maxDimension; h += 64) {
        final area = w * h;
        if (area > maxProduct) continue;
        final diff = math.log((w / h) / ratio).abs();
        if (diff < bestDiff - 1e-10 ||
            ((diff - bestDiff).abs() <= 1e-10 && area > bestArea)) {
          bestW = w;
          bestH = h;
          bestDiff = diff;
          bestArea = area;
        }
      }
    }

    final cost = AnlasCalculator.calculateFromValues(
      width: bestW,
      height: bestH,
      steps: steps,
      nSamples: 1,
      smea: smea,
      smeaDyn: smeaDyn,
      model: model,
      isOpus: isOpus,
      opusUsageExhausted: opusUsageExhausted,
    );

    return ComicResolutionOption(
      tier: tier,
      width: bestW,
      height: bestH,
      aspectError: bestDiff,
      estimatedAnlas: cost,
      isOpusFreeEligible: bestW * bestH <= 1048576 && steps <= 28,
    );
  }

  final opusOption = solveTier(
    tier: ComicResolutionTier.opusFree,
    maxProduct: 1048576,
    maxDimension: 2048,
  );
  // 中等清晰度档（1.5x ~ 1.75MP，适合细节较多的单格大图）
  final standardOption = solveTier(
    tier: ComicResolutionTier.standard,
    maxProduct: 1769472, // ~ 1536 * 1152
    maxDimension: 2560,
  );
  final highResOption = solveTier(
    tier: ComicResolutionTier.highRes,
    maxProduct: 3145728,
    maxDimension: 4096,
  );

  final options = <ComicResolutionOption>[
    opusOption,
    if (standardOption.width != opusOption.width ||
        standardOption.height != opusOption.height)
      standardOption,
    if ((highResOption.width != standardOption.width ||
            highResOption.height != standardOption.height) &&
        highResOption.estimatedAnlas != AnlasCalculator.invalidCost)
      highResOption,
  ];

  final primary = preferOpusFree
      ? opusOption
      : (highResOption.estimatedAnlas != AnlasCalculator.invalidCost
            ? highResOption
            : standardOption);

  return ComicResolutionRecommendation(
    primary: primary,
    options: options,
    panelAspectRatio: ratio,
  );
}
