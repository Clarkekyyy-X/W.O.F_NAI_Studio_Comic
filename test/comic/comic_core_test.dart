import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/comic/comic_geometry.dart';
import 'package:nai_launcher/core/comic/comic_resolution.dart';
import 'package:nai_launcher/core/comic/comic_templates.dart';
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/core/services/anlas_calculator.dart';
import 'package:nai_launcher/data/models/comic/comic_models.dart';

void main() {
  group('builtinComicTemplates (168 套 10 分类完整性校验)', () {
    test('确为 168 套、无重复 ID、完整覆盖全部 10 个内置分类', () {
      expect(builtinComicTemplates.length, 168);

      final ids = <String>{};
      for (final tpl in builtinComicTemplates) {
        expect(
          ids.add(tpl.id),
          isTrue,
          reason: '模板 ID 重复: ${tpl.id}',
        );
        expect(tpl.custom, isFalse, reason: '内置模板不应标记 custom: ${tpl.id}');
        expect(
          tpl.category,
          isNot(ComicTemplateCategory.custom),
          reason: '内置模板不应属于 custom 分类: ${tpl.id}',
        );
        expect(tpl.nameZh.trim(), isNotEmpty, reason: '缺少中文名: ${tpl.id}');
        expect(tpl.nameEn.trim(), isNotEmpty, reason: '缺少英文名: ${tpl.id}');
        expect(tpl.panels, isNotEmpty, reason: '模板缺少画框: ${tpl.id}');
      }

      final expectedCategories = ComicTemplateCategory.values
          .where((c) => c != ComicTemplateCategory.custom)
          .toList();
      expect(expectedCategories.length, 10);

      final covered = builtinComicTemplates.map((t) => t.category).toSet();
      expect(covered, equals(expectedCategories.toSet()));

      for (final cat in expectedCategories) {
        final inCat = templatesByCategory(cat);
        expect(
          inCat,
          isNotEmpty,
          reason: '分类 ${cat.id} (${cat.labelZh}) 下没有模板',
        );
      }
    });

    test('所有模板顶点严格落在 [0, 1]、面积为正且无退化多边形', () {
      const tol = 1e-9;
      for (final tpl in builtinComicTemplates) {
        for (var i = 0; i < tpl.panels.length; i++) {
          final panel = tpl.panels[i];
          final pts = panel.points;
          expect(
            pts.length,
            greaterThanOrEqualTo(3),
            reason: '${tpl.id} panel[$i] 顶点数少于 3',
          );

          for (var j = 0; j < pts.length; j++) {
            final pt = pts[j];
            expect(
              pt.dx,
              inInclusiveRange(-tol, 1.0 + tol),
              reason: '${tpl.id} panel[$i].points[$j].dx=${pt.dx} 超出 [0,1]',
            );
            expect(
              pt.dy,
              inInclusiveRange(-tol, 1.0 + tol),
              reason: '${tpl.id} panel[$i].points[$j].dy=${pt.dy} 超出 [0,1]',
            );
          }

          final area = signedArea(pts);
          expect(
            area.abs(),
            greaterThan(1e-4),
            reason: '${tpl.id} panel[$i] 面积退化: $area',
          );

          // 映射到标准页面尺寸后检查非自交/非退化
          final scaledW = tpl.isSpread ? 2560.0 - 64.0 : 896.0 - 64.0;
          const scaledH = 1280.0 - 64.0;
          final scaled = pts
              .map((p) => Offset(32.0 + p.dx * scaledW, 32.0 + p.dy * scaledH))
              .toList();
          expect(
            isUsablePolygon(scaled),
            isTrue,
            reason: '${tpl.id} panel[$i] 映射后为退化/自交多边形',
          );
        }
      }
    });

    test('全部 168 套模板均可无异常套用到页面并产出有效分镜格', () {
      for (final tpl in builtinComicTemplates) {
        final layout = tpl.isSpread
            ? ComicLayoutType.spreadPortrait
            : ComicLayoutType.portrait;
        final page = createBlankComicPage(layout: layout);
        final applied = applyTemplateToPage(page, tpl);
        expect(
          applied.panels.length,
          tpl.panels.length,
          reason: '套用模板 ${tpl.id} 后画框数不匹配',
        );
        for (final p in applied.panels) {
          expect(
            isUsablePolygon(p.points),
            isTrue,
            reason: '模板 ${tpl.id} 套用后产生退化画框',
          );
        }
      }
    });
  });

  group('applyTemplateToPage (镜像、沟槽内缩、跨页与阅读排序)', () {
    test('mirrorForRtl 水平镜像对称翻转画框坐标', () {
      // 选用非对称模板（如左窄右宽或阶梯式）
      final asymmetric = builtinComicTemplates.firstWhere((t) {
        if (t.isSpread) return false;
        final firstBox = panelBounds(t.panels.first.points);
        return (firstBox.left + firstBox.right - 1.0).abs() > 0.1;
      });
      final basePage = createBlankComicPage(
        readingDirection: ComicReadingDirection.ltr,
      );
      final content = comicContentBounds(basePage, 0);
      final normal = applyTemplateToPage(
        basePage,
        asymmetric,
        gutterOverride: 0,
        mirrorForRtl: false,
      );
      final mirrored = applyTemplateToPage(
        basePage,
        asymmetric,
        gutterOverride: 0,
        mirrorForRtl: true,
      );

      expect(mirrored.panels.length, normal.panels.length);

      // 镜像后的所有包围盒中心 X 应与原集合关于 content.center.dx 对称
      final normalCenters = normal.panels
          .map((p) => panelBounds(p.points).center.dx)
          .toList()
        ..sort();
      final mirroredReflected = mirrored.panels
          .map((p) => content.left + content.right - panelBounds(p.points).center.dx)
          .toList()
        ..sort();

      for (var i = 0; i < normalCenters.length; i++) {
        expect(mirroredReflected[i], closeTo(normalCenters[i], 1e-3));
      }
    });

    test('gutter 内缩使相邻分镜产生沟槽并缩小面积', () {
      final gridFour = findComicTemplateById('grid-four')!;
      final basePage = createBlankComicPage();
      final noGutter = applyTemplateToPage(
        basePage,
        gridFour,
        gutterOverride: 0,
      );
      final withGutter = applyTemplateToPage(
        basePage,
        gridFour,
        gutterOverride: 20,
      );

      final area0 = noGutter.panels.fold<double>(
        0,
        (s, p) => s + signedArea(p.points).abs(),
      );
      final area20 = withGutter.panels.fold<double>(
        0,
        (s, p) => s + signedArea(p.points).abs(),
      );
      expect(area20, lessThan(area0));

      // 相邻左右两格之间应存在约 20px 沟槽
      final topPanels = withGutter.panels
          .where((p) => panelBounds(p.points).top < basePage.height / 2)
          .toList()
        ..sort(
          (a, b) => panelBounds(a.points).left.compareTo(
            panelBounds(b.points).left,
          ),
        );
      expect(topPanels.length, 2);
      final gapX =
          panelBounds(topPanels[1].points).left -
          panelBounds(topPanels[0].points).right;
      expect(gapX, closeTo(20.0, 1.5));
    });

    test('阅读方向排序：RTL 从右到左、LTR 从左到右', () {
      final gridFour = findComicTemplateById('grid-four')!;
      final rtlPage = applyTemplateToPage(
        createBlankComicPage(readingDirection: ComicReadingDirection.rtl),
        gridFour,
      );
      final ltrPage = applyTemplateToPage(
        createBlankComicPage(readingDirection: ComicReadingDirection.ltr),
        gridFour,
      );

      // RTL 第 1 格应在右上（center.dx > 半宽），第 2 格在左上
      expect(
        panelBounds(rtlPage.panels[0].points).center.dx,
        greaterThan(panelBounds(rtlPage.panels[1].points).center.dx),
      );
      // LTR 第 1 格应在左上（center.dx < 半宽），第 2 格在右上
      expect(
        panelBounds(ltrPage.panels[0].points).center.dx,
        lessThan(panelBounds(ltrPage.panels[1].points).center.dx),
      );
    });

    test('跨页模板在 spreadPortrait 下自动落到 section = -1 并横跨整页', () {
      final spreadTpl = builtinComicTemplates.firstWhere((t) => t.isSpread);
      final spreadPage = createBlankComicPage(
        layout: ComicLayoutType.spreadPortrait,
      );
      final applied = applyTemplateToPage(spreadPage, spreadTpl);

      expect(applied.panels, isNotEmpty);
      expect(
        applied.panels.every((p) => p.section == -1),
        isTrue,
        reason: '跨页全幅模板画框应位于 section == -1',
      );
      final maxRight = applied.panels
          .map((p) => panelBounds(p.points).right)
          .reduce(math.max);
      // 跨页宽 2560，画框应覆盖到右半页 (> 1280)
      expect(maxRight, greaterThan(spreadPage.width / 2));
    });
  });

  group('几何切割、点约束与拖动吸附', () {
    final rect = rectPolygon(100, 100, 400, 600); // 400x600 = 240,000

    test('splitPolygon 横切/竖切/斜切：gutter=0 面积守恒，gutter>0 正确分离', () {
      final cases = <(String, Offset, Offset)>[
        ('horizontal', const Offset(100, 400), const Offset(500, 400)),
        ('vertical', const Offset(300, 100), const Offset(300, 700)),
        ('diagonal', const Offset(100, 250), const Offset(500, 550)),
      ];
      final origArea = signedArea(rect).abs();

      for (final (name, start, end) in cases) {
        final halvesZero = splitPolygon(rect, start, end, gutter: 0);
        expect(halvesZero, isNotNull, reason: '$name gutter=0 切割失败');
        expect(halvesZero!.length, 2);
        final sumArea =
            signedArea(halvesZero[0]).abs() + signedArea(halvesZero[1]).abs();
        expect(
          sumArea,
          closeTo(origArea, 1e-2),
          reason: '$name gutter=0 面积未守恒',
        );

        const g = 14.0;
        final halvesGutter = splitPolygon(rect, start, end, gutter: g);
        expect(halvesGutter, isNotNull, reason: '$name gutter=$g 切割失败');
        expect(halvesGutter!.length, 2);
        final gArea =
            signedArea(halvesGutter[0]).abs() +
            signedArea(halvesGutter[1]).abs();
        expect(gArea, lessThan(origArea), reason: '$name gutter=$g 应扣除沟槽面积');

        // 沿切线中点法向两侧检查均被沟槽隔开，且两半不相交
        final cutLen = (end - start).distance;
        final expectedRemoved = cutLen * g;
        expect(
          origArea - gArea,
          closeTo(expectedRemoved, expectedRemoved * 0.15),
          reason: '$name 沟槽扣除面积偏差过大',
        );
      }
    });

    test('splitComicPanel 正确生成两格新分镜、分配新 ID 与顺序', () {
      final panel = ComicPanel(
        id: 'orig-panel',
        layerId: 'layer-panels',
        order: 1.0,
        points: rect,
      );
      final result = splitComicPanel(
        panel,
        const [Offset(100, 400), Offset(500, 400)],
        gutter: 16.0,
        nextOrder: 2.0,
      );
      expect(result, isNotNull);
      expect(result!.length, 2);
      expect(result[0].id, isNot('orig-panel'));
      expect(result[1].id, isNot('orig-panel'));
      expect(result[0].id, isNot(result[1].id));
      expect(result[0].order, 1.0);
      expect(result[1].order, closeTo(1.5, 1e-6));
      expect(isUsablePolygon(result[0].points), isTrue);
      expect(isUsablePolygon(result[1].points), isTrue);
    });

    test('clampPointToPolygon：框内点保持不变，框外点拉回框内', () {
      const trapezoid = [
        Offset(100, 100),
        Offset(400, 150),
        Offset(450, 500),
        Offset(80, 480),
      ];
      const inside = Offset(250, 300);
      expect(isPointInPolygon(trapezoid, inside), isTrue);
      expect(clampPointToPolygon(trapezoid, inside), equals(inside));

      for (final outside in const [
        Offset(0, 0),
        Offset(600, 300),
        Offset(250, 700),
        Offset(250, 20),
      ]) {
        expect(isPointInPolygon(trapezoid, outside), isFalse);
        final clamped = clampPointToPolygon(trapezoid, outside);
        expect(
          isPointInPolygon(trapezoid, clamped, includeBoundary: true),
          isTrue,
          reason: '外部点 $outside 拉回结果 $clamped 未落在多边形内',
        );
      }
    });

    test('snapPanelDrag 对齐邻近画框边缘并生成参考线，Shift 锁定主轴', () {
      final moving = rectPolygon(100, 100, 200, 200);
      final refPoly = rectPolygon(350, 100, 200, 200);
      const pageBounds = Rect.fromLTWH(0, 0, 896, 1280);

      // 将 moving 右边 (300) 向右拖动 +46 → 346，距 refPoly 左边 350 仅差 4px (< threshold 10)
      final snapped = snapPanelDrag(
        points: moving,
        kind: 'move',
        delta: const Offset(46, 2),
        referencePolygons: [refPoly],
        bounds: pageBounds,
        threshold: 10,
      );
      expect(snapped.delta.dx, closeTo(50.0, 1e-6));
      expect(snapped.guides, isNotEmpty);

      // Shift 轴锁定：dx=80, dy=15 应锁定 Y 轴 (dy == 0)
      final locked = snapPanelDrag(
        points: moving,
        kind: 'move',
        delta: const Offset(80, 15),
        referencePolygons: const [],
        bounds: pageBounds,
        threshold: 0,
        shift: true,
      );
      expect(locked.delta.dy, closeTo(0.0, 1e-6));
      expect(locked.delta.dx, closeTo(80.0, 1e-6));
    });
  });

  group('recommendPanelResolution (多模型 + 极端比例分辨率推荐)', () {
    const models = [
      ImageModels.animeDiffusionV3,
      ImageModels.animeDiffusionV4Full,
      ImageModels.animeDiffusionV45Full,
      ImageModels.animeDiffusionV5Full,
      ImageModels.animeDiffusionV5FullMedium,
    ];

    const panelRects = [
      Rect.fromLTWH(0, 0, 400, 400), // 1:1
      Rect.fromLTWH(0, 0, 400, 600), // 2:3 竖格
      Rect.fromLTWH(0, 0, 600, 400), // 3:2 横格
      Rect.fromLTWH(0, 0, 800, 200), // 4:1 超宽条
      Rect.fromLTWH(0, 0, 200, 800), // 1:4 超高条
      Rect.fromLTWH(0, 0, 832, 1216), // NAI 标准竖图比例
      Rect.fromLTWH(0, 0, 1216, 832), // NAI 标准横图比例
      Rect.fromLTWH(0, 0, 100, 900), // 极端 1:9
      Rect.fromLTWH(0, 0, 900, 100), // 极端 9:1
      Rect.fromLTWH(0, 0, 0, 0), // 防御性零尺寸
    ];

    test('所有模型与比例输出均为 64 倍数、>= 512 且 Opus Free <= 1048576', () {
      for (final model in models) {
        for (final rect in panelRects) {
          final rec = recommendPanelResolution(
            rect,
            model: model,
            preferOpusFree: true,
            isOpus: true,
            steps: 28,
          );
          expect(rec.options, isNotEmpty);
          expect(rec.primary.tier, ComicResolutionTier.opusFree);
          expect(rec.primary.width % 64, 0);
          expect(rec.primary.height % 64, 0);
          expect(rec.primary.width, greaterThanOrEqualTo(512));
          expect(rec.primary.height, greaterThanOrEqualTo(512));
          expect(rec.primary.pixelCount, lessThanOrEqualTo(1048576));
          expect(rec.primary.isOpusFreeEligible, isTrue);
          expect(
            rec.primary.estimatedAnlas,
            isNot(AnlasCalculator.invalidCost),
            reason: 'model=$model rect=$rect 返回无效报价',
          );

          // 检查所有候选档位都合法且为 64 倍数
          for (final opt in rec.options) {
            expect(opt.width % 64, 0);
            expect(opt.height % 64, 0);
            expect(opt.width, greaterThanOrEqualTo(512));
            expect(opt.height, greaterThanOrEqualTo(512));
            expect(opt.estimatedAnlas, isNot(AnlasCalculator.invalidCost));
          }
        }
      }
    });

    test('横竖比例对数误差完全对称', () {
      final portrait = recommendPanelResolution(
        const Rect.fromLTWH(0, 0, 300, 500),
        model: ImageModels.animeDiffusionV5Full,
      );
      final landscape = recommendPanelResolution(
        const Rect.fromLTWH(0, 0, 500, 300),
        model: ImageModels.animeDiffusionV5Full,
      );
      expect(portrait.primary.width, landscape.primary.height);
      expect(portrait.primary.height, landscape.primary.width);
      expect(portrait.primary.aspectError, closeTo(landscape.primary.aspectError, 1e-9));
    });
  });
}
