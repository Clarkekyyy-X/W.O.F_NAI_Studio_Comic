import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/comic/comic_templates.dart';
import 'package:nai_launcher/data/models/comic/comic_models.dart';
import 'package:nai_launcher/data/services/comic/comic_font_repository.dart';
import 'package:nai_launcher/data/services/comic/comic_project_repository.dart';
import 'package:nai_launcher/data/services/comic/comic_template_repository.dart';
import 'package:nai_launcher/presentation/providers/comic/comic_workspace_provider.dart';
import 'package:path/path.dart' as p;

void main() {
  group('多图层叠层模板 (16 套 multiLayerOverlay)', () {
    test('全部 16 套 multiLayerOverlay 模板套用时自动创建独立 overlay 叠层并保留 layerName 与透明度', () {
      final overlayTemplates = templatesByCategory(
        ComicTemplateCategory.multiLayerOverlay,
      );
      expect(overlayTemplates.length, 16);

      for (final tpl in overlayTemplates) {
        expect(tpl.hasOverlayLayer, isTrue, reason: '${tpl.id} 应标记 hasOverlayLayer');

        final namedOverlayPanels = tpl.panels
            .where((p) => p.layerName != null && p.layerName!.trim().isNotEmpty)
            .toList();
        expect(
          namedOverlayPanels,
          isNotEmpty,
          reason: '${tpl.id} 应至少包含 1 个带 layerName 的叠层格',
        );

        final blank = createBlankComicPage(
          layout: tpl.isSpread
              ? ComicLayoutType.spreadPortrait
              : ComicLayoutType.portrait,
        );
        final applied = applyTemplateToPage(
          blank,
          tpl,
          section: tpl.isSpread ? -1 : 0,
        );

        final overlayLayers = applied.layers
            .where((l) => l.kind == ComicLayerKind.overlay)
            .toList();
        expect(
          overlayLayers,
          isNotEmpty,
          reason: '${tpl.id} 套用后应自动创建 overlay 叠层',
        );

        for (final spec in namedOverlayPanels) {
          final matchedLayer = applied.layers
              .where((l) => l.name == spec.layerName!.trim())
              .firstOrNull;
          expect(
            matchedLayer,
            isNotNull,
            reason: '${tpl.id} 未创建指定叠层名 ${spec.layerName}',
          );
          expect(matchedLayer!.kind, ComicLayerKind.overlay);
          expect(
            matchedLayer.opacity,
            closeTo(spec.defaultOpacity, 1e-6),
            reason: '${tpl.id} 叠层 ${spec.layerName} 透明度未保留',
          );
          expect(
            applied.panels.any((p) => p.layerId == matchedLayer.id),
            isTrue,
            reason: '${tpl.id} 叠层 ${spec.layerName} 下应存在分镜格',
          );
        }
      }
    });
  });

  group('三大模板套用方式 & 模板管理中心全链路', () {
    late Directory tempRoot;
    late ComicTemplateRepository templateRepo;
    late ProviderContainer container;
    late ComicWorkspaceNotifier notifier;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('wof_comic_v2_core_');
      final projectRepo = ComicProjectRepository(
        rootPathResolver: () async => p.join(tempRoot.path, 'comic_projects'),
      );
      templateRepo = ComicTemplateRepository(
        rootPathResolver: () async => p.join(tempRoot.path, 'comic_templates'),
      );
      container = ProviderContainer(
        overrides: [
          comicProjectRepositoryProvider.overrideWithValue(projectRepo),
          comicTemplateRepositoryProvider.overrideWithValue(templateRepo),
        ],
      );
      notifier = container.read(comicWorkspaceProvider.notifier);
      await notifier.initialize();
    });

    tearDown(() async {
      container.dispose();
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test(
      'replacePageWithTemplate：4 格满图有参数替换为 2 格模板 → 前 2 格按序继承，溢出 2 格自动转为 overlay 叠格零丢图，undo/redo 完好',
      () async {
        final fourGrid = findComicTemplateById('grid-four')!;
        final twoSplit = builtinComicTemplates.firstWhere(
          (t) => !t.isSpread && t.panels.length == 2,
        );

        final page4 = notifier.addPageFromTemplate(fourGrid)!;
        expect(page4.panels.length, 4);

        final projectId = container.read(comicWorkspaceProvider).project!.id;
        // 为全部 4 格注入独一无二的图片与独立提示词配置
        for (var i = 0; i < 4; i++) {
          final panel = page4.panels[i];
          notifier.updatePanelGenConfig(
            panel.id,
            (cfg) => cfg.copyWith(
              imageParams: cfg.imageParams.copyWith(
                prompt: 'panel_prompt_${i + 1}',
                negativePrompt: 'panel_uc_${i + 1}',
              ),
              lastGeneratedSeed: 1000 + i,
            ),
            projectId: projectId,
            pageId: page4.id,
          );
          await notifier.commitPanelGeneratedImage(
            projectId: projectId,
            pageId: page4.id,
            panelId: panel.id,
            imagePath: 'assets/p_${i + 1}.png',
            naturalWidth: 832,
            naturalHeight: 1216,
            seed: 1000 + i,
          );
        }

        final result = notifier.replacePageWithTemplate(page4.id, twoSplit)!;
        expect(result.pageId, page4.id);
        expect(result.migratedCount, 2);
        expect(result.overflowOverlayCount, 2);
        expect(result.newPanelCount, 2);

        final replaced = container
            .read(comicWorkspaceProvider)
            .project!
            .pages
            .firstWhere((p) => p.id == page4.id);
        expect(replaced.panels.length, 4);

        final normalPanels = replaced.panels
            .where((p) => p.type == ComicPanelType.normal)
            .toList();
        final overflowPanels = replaced.panels
            .where((p) => p.type == ComicPanelType.overlay)
            .toList();
        expect(normalPanels.length, 2);
        expect(overflowPanels.length, 2);

        // 4 格原图与独立 genConfig 全部 100% 保留零丢失
        final allImages = replaced.panels.map((p) => p.imagePath).toSet();
        final allPrompts = replaced.panels
            .map((p) => p.genConfig.imageParams.prompt)
            .toSet();
        expect(allImages, {
          'assets/p_1.png',
          'assets/p_2.png',
          'assets/p_3.png',
          'assets/p_4.png',
        });
        expect(allPrompts, {
          'panel_prompt_1',
          'panel_prompt_2',
          'panel_prompt_3',
          'panel_prompt_4',
        });
        expect(normalPanels[0].imagePath, 'assets/p_1.png');
        expect(normalPanels[1].imagePath, 'assets/p_2.png');
        expect(overflowPanels[0].imagePath, 'assets/p_3.png');
        expect(overflowPanels[1].imagePath, 'assets/p_4.png');

        // Undo 完整回到替换前 4 个 normal 格；Redo 再次变为 2 normal + 2 overlay
        notifier.undo();
        final undone = container
            .read(comicWorkspaceProvider)
            .project!
            .pages
            .firstWhere((p) => p.id == page4.id);
        expect(
          undone.panels.where((p) => p.type == ComicPanelType.normal).length,
          4,
        );
        expect(
          undone.panels.where((p) => p.type == ComicPanelType.overlay).length,
          0,
        );

        notifier.redo();
        final redone = container
            .read(comicWorkspaceProvider)
            .project!
            .pages
            .firstWhere((p) => p.id == page4.id);
        expect(
          redone.panels.where((p) => p.type == ComicPanelType.normal).length,
          2,
        );
        expect(
          redone.panels.where((p) => p.type == ComicPanelType.overlay).length,
          2,
        );
      },
    );

    test('addTemplateAsOverlayLayer 不改动原页分镜与图层，新增独立 overlay 叠层并支持 undo/redo', () {
      final beforePage = container.read(comicWorkspaceProvider).activePage!;
      final originalPanelIds = beforePage.panels.map((p) => p.id).toList();
      final originalLayerIds = beforePage.layers.map((l) => l.id).toList();

      final tpl = findComicTemplateById('grid-four')!;
      final addedLayer = notifier.addTemplateAsOverlayLayer(beforePage.id, tpl);
      expect(addedLayer, isNotNull);
      expect(addedLayer!.kind, ComicLayerKind.overlay);

      final afterPage = container.read(comicWorkspaceProvider).activePage!;
      // 原有图层与分镜全部零损保留
      for (final id in originalLayerIds) {
        expect(afterPage.layers.any((l) => l.id == id), isTrue);
      }
      for (final id in originalPanelIds) {
        expect(afterPage.panels.any((p) => p.id == id), isTrue);
      }
      final newPanels = afterPage.panels
          .where((p) => p.layerId == addedLayer.id)
          .toList();
      expect(newPanels.length, tpl.panels.length);
      expect(newPanels.every((p) => p.type == ComicPanelType.overlay), isTrue);
      expect(container.read(comicWorkspaceProvider).activeLayerId, addedLayer.id);

      notifier.undo();
      final undone = container.read(comicWorkspaceProvider).activePage!;
      expect(undone.layers.any((l) => l.id == addedLayer.id), isFalse);
      expect(undone.panels.length, originalPanelIds.length);

      notifier.redo();
      final redone = container.read(comicWorkspaceProvider).activePage!;
      expect(redone.layers.any((l) => l.id == addedLayer.id), isTrue);
      expect(redone.panels.length, originalPanelIds.length + tpl.panels.length);
    });

    test(
      'ComicTemplateRepository overrides.json 读写、自定义分类 CRUD、跨分类批量移动/重排、单模板与整包导入导出与一键恢复默认',
      () async {
        // 1. 新建自定义分类组 + 重命名
        final customCat = await notifier.createCustomTemplateCategory('常用战斗分镜');
        expect(customCat, isNotNull);
        await notifier.renameCustomTemplateCategory(customCat!.id, '精选高燃分镜');
        expect(
          container
              .read(comicWorkspaceProvider)
              .resolvedCategories
              .any((c) => c.id == customCat.id && c.labelZh == '精选高燃分镜'),
          isTrue,
        );

        // 2. 批量把默认模板移入自定义分类、重排、收藏、隐藏、重命名
        await notifier.moveTemplatesToCategory([
          'hero-top',
          'grid-four',
        ], customCat.id);
        var inCustom = notifier.templatesForCategory(customCat.id);
        expect(inCustom.map((t) => t.id).toList(), containsAll(['hero-top', 'grid-four']));

        final firstBefore = inCustom.first.id;
        await notifier.reorderTemplatesInCategory(customCat.id, 0, 1);
        inCustom = notifier.templatesForCategory(customCat.id);
        expect(inCustom[1].id, firstBefore);

        await notifier.toggleTemplateFavorite('hero-top');
        expect(
          container.read(comicWorkspaceProvider).isTemplateFavorite('hero-top'),
          isTrue,
        );
        await notifier.toggleTemplateHidden('grid-four');
        expect(
          notifier.templatesForCategory(customCat.id).any((t) => t.id == 'grid-four'),
          isFalse,
        );
        expect(
          notifier
              .templatesForCategory(customCat.id, includeHidden: true)
              .any((t) => t.id == 'grid-four'),
          isTrue,
        );
        await notifier.renameTemplate('hero-top', '我的主打大图');
        expect(
          container
              .read(comicWorkspaceProvider)
              .effectiveTemplateName(findComicTemplateById('hero-top')!),
          '我的主打大图',
        );

        // 校验 overrides.json 已真实原子落盘并可完整反序列化
        final diskOverrides = await templateRepo.loadOverrides();
        expect(diskOverrides.customCategories.length, 1);
        expect(diskOverrides.categoryOverrides['hero-top'], customCat.id);
        expect(diskOverrides.favoriteIds.contains('hero-top'), isTrue);
        expect(diskOverrides.hiddenIds.contains('grid-four'), isTrue);
        expect(diskOverrides.nameOverrides['hero-top'], '我的主打大图');

        // 3. 单模板与整包 .json 导出/导入
        final bundleJson = templateRepo.exportTemplateBundleJson([
          findComicTemplateById('hero-top')!,
          findComicTemplateById('grid-four')!,
        ]);
        final importedBundle = await templateRepo.importTemplateBundleJson(
          bundleJson,
        );
        expect(importedBundle.length, 2);
        expect(importedBundle.every((t) => t.custom), isTrue);

        final singleJson = templateRepo.exportTemplateToJson(
          findComicTemplateById('hero-top')!,
        );
        final importedSingle = await templateRepo.importTemplateBundleJson(
          singleJson,
        );
        expect(importedSingle.length, 1);

        // 4. 删除自定义分类 → 所属模板安全回退默认分类
        await notifier.deleteCustomTemplateCategory(customCat.id);
        expect(
          container
              .read(comicWorkspaceProvider)
              .effectiveTemplateCategoryId(findComicTemplateById('hero-top')!),
          findComicTemplateById('hero-top')!.category.id,
        );

        // 5. 一键恢复默认配置
        await notifier.resetTemplateCatalogOverrides();
        expect(
          container.read(comicWorkspaceProvider).templateOverrides.isEmpty,
          isTrue,
        );
        expect((await templateRepo.loadOverrides()).isEmpty, isTrue);
      },
    );
  });

  group('ComicElement 高级漫画文字属性序列化往返与旧 JSON 兼容', () {
    test('全部新增排字属性完整往返，且旧 JSON 缺失新字段时使用安全默认值', () {
      const elem = ComicElement(
        id: 'el_adv_text',
        kind: ComicElementKind.text,
        layerId: 'dialogue',
        x: 120,
        y: 220,
        width: 240,
        height: 360,
        text: 'はぁ…っ!! 99',
        fontFamily: 'Shippori Mincho',
        fontSize: 30.0,
        fontWeightValue: 700,
        italic: true,
        slantDeg: -8.5,
        writingMode: ComicWritingMode.verticalRl,
        letterSpacing: 1.5,
        lineHeight: 1.35,
        scaleX: 0.82,
        textColorValue: 0xFF1E1A22,
        textStrokeColorValue: 0xFFFFFFFF,
        textStrokeWidth: 4.0,
        glowEnabled: true,
        glowColorValue: 0xFFFFC0CB,
        glowBlurRadius: 12.0,
        glowOffsetX: 2.0,
        glowOffsetY: -1.5,
        textBgColorValue: 0xAA000000,
        jitterAmount: 4.5,
        tateChuYoko: true,
      );

      expect(elem.bold, isTrue);
      final json = elem.toJson();
      final restored = ComicElement.fromJson(json);
      expect(restored, elem);
      expect(restored.fontWeightValue, 700);
      expect(restored.italic, isTrue);
      expect(restored.slantDeg, closeTo(-8.5, 1e-6));
      expect(restored.letterSpacing, closeTo(1.5, 1e-6));
      expect(restored.scaleX, closeTo(0.82, 1e-6));
      expect(restored.glowEnabled, isTrue);
      expect(restored.glowColorValue, 0xFFFFC0CB);
      expect(restored.glowBlurRadius, closeTo(12.0, 1e-6));
      expect(restored.glowOffsetX, closeTo(2.0, 1e-6));
      expect(restored.glowOffsetY, closeTo(-1.5, 1e-6));
      expect(restored.textBgColorValue, 0xAA000000);
      expect(restored.jitterAmount, closeTo(4.5, 1e-6));
      expect(restored.tateChuYoko, isTrue);

      // 旧版本 JSON（仅含 legacy bold=true，不含任何 v2.0 新字段）向后兼容
      final legacyJson = <String, dynamic>{
        'id': 'legacy_el',
        'kind': 'text',
        'layerId': 'dialogue',
        'x': 10,
        'y': 20,
        'width': 200,
        'height': 100,
        'text': '旧工程文本',
        'bold': true,
      };
      final fromLegacy = ComicElement.fromJson(legacyJson);
      expect(fromLegacy.fontWeightValue, 700);
      expect(fromLegacy.bold, isTrue);
      expect(fromLegacy.italic, isFalse);
      expect(fromLegacy.slantDeg, 0.0);
      expect(fromLegacy.letterSpacing, 0.0);
      expect(fromLegacy.scaleX, 1.0);
      expect(fromLegacy.glowEnabled, isFalse);
      expect(fromLegacy.textBgColorValue, isNull);
      expect(fromLegacy.jitterAmount, 0.0);
      expect(fromLegacy.tateChuYoko, isTrue);
    });
  });

  group('内置漫画字库资产与 16 套文字样式预设完整性', () {
    test('assets/comic_fonts/fonts_manifest.json 16 族 20 个字体文件 100% 物理存在', () async {
      final manifestFile = File('assets/comic_fonts/fonts_manifest.json');
      expect(await manifestFile.exists(), isTrue);

      final decoded =
          jsonDecode(await manifestFile.readAsString()) as Map<String, dynamic>;
      expect(decoded['total_families'], 16);
      expect(decoded['total_files'], 20);

      final rawFonts = (decoded['fonts'] as List).cast<Map<String, dynamic>>();
      expect(rawFonts.length, 16);

      var totalPhysicalFiles = 0;
      final seenFamilies = <String>{};
      for (final raw in rawFonts) {
        final option = ComicFontOption.fromManifestJson(raw);
        expect(option.family, isNotEmpty);
        expect(seenFamilies.add(option.family), isTrue);

        final files = (raw['files'] as List).cast<Map<String, dynamic>>();
        expect(files, isNotEmpty);
        for (final f in files) {
          final relAsset = f['asset'] as String;
          final fontFile = File(p.join('assets', 'comic_fonts', relAsset));
          expect(
            await fontFile.exists(),
            isTrue,
            reason: '缺失字体文件: ${fontFile.path}',
          );
          expect(
            await fontFile.length(),
            greaterThan(10 * 1024),
            reason: '字体文件异常过小: ${fontFile.path}',
          );
          totalPhysicalFiles++;
        }
      }
      expect(totalPhysicalFiles, 20);
      expect(await File('assets/comic_fonts/LICENSES.txt').exists(), isTrue);
    });

    test('assets/comic_fonts/text_style_presets.json 16 套样式预设可 100% 反序列化并往返', () async {
      final presetsFile = File('assets/comic_fonts/text_style_presets.json');
      expect(await presetsFile.exists(), isTrue);

      final decoded =
          jsonDecode(await presetsFile.readAsString()) as Map<String, dynamic>;
      final rawPresets =
          (decoded['presets'] as List).cast<Map<String, dynamic>>();
      expect(rawPresets.length, 16);

      final seenIds = <String>{};
      for (final raw in rawPresets) {
        final preset = ComicTextStylePreset.fromJson(
          raw,
          isBuiltinOverride: true,
        );
        expect(preset.id, isNotEmpty);
        expect(seenIds.add(preset.id), isTrue, reason: '重复样式 ID: ${preset.id}');
        expect(preset.name, isNotEmpty);
        expect(preset.fontFamily, isNotEmpty);
        expect(preset.fontSize, greaterThan(0));
        expect(preset.scaleX, inInclusiveRange(0.5, 1.6));
        expect(preset.isBuiltin, isTrue);

        // 校验 toJson → fromJson 完整往返
        final roundtrip = ComicTextStylePreset.fromJson(preset.toJson());
        expect(roundtrip.id, preset.id);
        expect(roundtrip.fontFamily, preset.fontFamily);
        expect(roundtrip.fontWeightValue, preset.fontWeightValue);
        expect(roundtrip.scaleX, closeTo(preset.scaleX, 1e-6));
        expect(roundtrip.jitterAmount, closeTo(preset.jitterAmount, 1e-6));
      }
    });
  });
}
