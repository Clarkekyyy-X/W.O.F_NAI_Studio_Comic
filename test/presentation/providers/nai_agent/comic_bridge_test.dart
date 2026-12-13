import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/krita/bridge_draft_guard.dart';
import 'package:nai_launcher/core/krita/krita_bridge_server.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/core/nai_agent/external_access.dart';
import 'package:nai_launcher/core/nai_agent/studio_tools.dart';
import 'package:nai_launcher/core/nai_agent/tool_catalog.dart';
import 'package:nai_launcher/core/nai_agent/vision_access.dart';
import 'package:nai_launcher/data/services/comic/comic_export_service.dart';
import 'package:nai_launcher/data/services/comic/comic_font_repository.dart';
import 'package:nai_launcher/data/services/comic/comic_project_repository.dart';
import 'package:nai_launcher/data/services/comic/comic_sticker_repository.dart';
import 'package:nai_launcher/data/services/comic/comic_template_repository.dart';
import 'package:nai_launcher/data/services/nai_agent/agent_workspace_store.dart';
import 'package:nai_launcher/presentation/providers/comic/comic_font_provider.dart';
import 'package:nai_launcher/presentation/providers/comic/comic_sticker_provider.dart';
import 'package:nai_launcher/presentation/providers/comic/comic_workspace_provider.dart';
import 'package:nai_launcher/presentation/providers/font_provider.dart'
    show FontConfig, systemFontListProvider;
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_comic_binding.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_external_bridge.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_skills_provider.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_studio_provider.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_window_controller.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_workspace_controller.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_workspace_provider.dart';
import 'package:path/path.dart' as p;
import '../../../helpers/agent_test_node.dart';

Future<Uint8List> _makeSolidPng(
  int width,
  int height,
  ui.Color color,
) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(
    recorder,
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
  );
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = color,
  );
  final pic = recorder.endRecording();
  final img = await pic.toImage(width, height);
  pic.dispose();
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  return data!.buffer.asUint8List();
}

Future<({int width, int height, Set<int> uniqueColors})> _inspectPngPixels(
  Uint8List pngBytes,
) async {
  final codec = await ui.instantiateImageCodec(pngBytes);
  final frame = await codec.getNextFrame();
  codec.dispose();
  final img = frame.image;
  final raw = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
  final w = img.width;
  final h = img.height;
  img.dispose();
  final bytes = raw!.buffer.asUint8List();
  final colors = <int>{};
  final stride = ((w * h) ~/ 4096).clamp(1, 64);
  for (var i = 0; i < w * h; i += stride) {
    final off = i * 4;
    final argb =
        (bytes[off + 3] << 24) |
        (bytes[off] << 16) |
        (bytes[off + 1] << 8) |
        bytes[off + 2];
    colors.add(argb);
  }
  return (width: w, height: h, uniqueColors: colors);
}

class _ComicBridgeHarness {
  late Directory tempRoot;
  late Directory workspaceDir;
  late Directory comicProjectsDir;
  late Directory comicTemplatesDir;
  late Directory comicFontsDir;
  late Directory comicStickersDir;
  late ProviderContainer container;
  late NaiAgentComicBinding binding;
  final Map<String, Uint8List> memoryImages = {};

  Future<void> setUp() async {
    tempRoot = await Directory.systemTemp.createTemp('comic-bridge-test-');
    workspaceDir = await Directory(p.join(tempRoot.path, 'workspace')).create();
    comicProjectsDir = await Directory(
      p.join(tempRoot.path, 'comic_projects'),
    ).create();
    comicTemplatesDir = await Directory(
      p.join(tempRoot.path, 'comic_templates'),
    ).create();
    comicFontsDir = await Directory(
      p.join(tempRoot.path, 'comic_fonts'),
    ).create();
    comicStickersDir = await Directory(
      p.join(tempRoot.path, 'comic_stickers'),
    ).create();

    final projectRepo = ComicProjectRepository(
      rootPathResolver: () async => comicProjectsDir.path,
    );
    final templateRepo = ComicTemplateRepository(
      rootPathResolver: () async => comicTemplatesDir.path,
    );
    final fontRepo = ComicFontRepository(
      resolveUserAssetPath: (_) async => comicFontsDir.path,
    );
    final stickerRepo = ComicStickerRepository(
      resolveUserAssetPath: (_) async => comicStickersDir.path,
    );
    final exportService = ComicExportService(
      projectRepository: projectRepo,
      userStickerRootResolver: () async => comicStickersDir.path,
    );

    final bindingProvider = Provider<NaiAgentComicBinding>((ref) {
      return NaiAgentComicBinding(
        ref,
        workspaceDir,
        (params, token) async {
          final id = params['image_id'] as String?;
          final rel = params['path'] as String?;
          if (id != null && memoryImages.containsKey(id)) {
            return NaiAgentImage(id: id, bytes: memoryImages[id]!);
          }
          if (rel != null) {
            final target = File(p.join(workspaceDir.path, rel));
            if (await target.exists()) {
              return NaiAgentImage(id: rel, bytes: await target.readAsBytes());
            }
          }
          throw const NaiAgentToolError(
            'image_missing',
            'Test image not found',
          );
        },
        () => true,
        allowsImages: true,
      );
    });

    container = ProviderContainer(
      overrides: [
        comicProjectRepositoryProvider.overrideWithValue(projectRepo),
        comicTemplateRepositoryProvider.overrideWithValue(templateRepo),
        comicFontRepositoryProvider.overrideWithValue(fontRepo),
        comicStickerRepositoryProvider.overrideWithValue(stickerRepo),
        comicExportServiceProvider.overrideWithValue(exportService),
        systemFontListProvider.overrideWith((_) async => const <FontConfig>[]),
      ],
    );
    binding = container.read(bindingProvider);
  }

  Future<Map<String, dynamic>> call(
    String tool,
    Map<String, dynamic> args,
  ) async {
    final handler = binding.tools[tool];
    expect(handler, isNotNull, reason: 'Tool $tool should be registered');
    return handler!(args, NaiAgentCancellation());
  }

  Future<void> tearDown() async {
    container.dispose();
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('tool catalog and external permissions include all 9 comic_* tools', () {
    const comicTools = [
      'comic_state',
      'comic_project',
      'comic_layer',
      'comic_panel',
      'comic_element',
      'comic_color',
      'comic_assets',
      'comic_export',
      'comic_batch',
    ];
    for (final name in comicTools) {
      expect(naiAgentToolNames, contains(name));
    }
    expect(naiAgentToolNames, hasLength(38));

    expect(
      externalToolAccess('comic_state', {'action': 'summary'}),
      ExternalToolAccess.read,
    );
    expect(
      externalToolAccess('comic_panel', {'action': 'recommend_resolution'}),
      ExternalToolAccess.read,
    );
    expect(
      externalToolAccess('comic_export', {'action': 'preview_page'}),
      ExternalToolAccess.read,
    );
    expect(
      externalToolAccess('comic_export', {'action': 'export_page_png'}),
      ExternalToolAccess.edit,
    );
    expect(
      externalToolAccess('comic_project', {'action': 'set_page_position'}),
      ExternalToolAccess.edit,
    );
    expect(
      externalToolAccess('comic_project', {'action': 'delete_project'}),
      ExternalToolAccess.danger,
    );
    expect(
      externalToolAccess('comic_panel', {'action': 'delete_panel'}),
      ExternalToolAccess.danger,
    );
    expect(
      externalToolAccess('comic_panel', {'action': 'remove_vibe'}),
      ExternalToolAccess.danger,
    );
    expect(
      externalToolAccess('comic_element', {'action': 'delete_element'}),
      ExternalToolAccess.danger,
    );
  });

  group('Comic Bridge full workflow', () {
    late _ComicBridgeHarness h;

    setUp(() async {
      h = _ComicBridgeHarness();
      await h.setUp();
    });

    tearDown(() async {
      await h.tearDown();
    });

    test(
      'cold start, project & page lifecycle, overview, undo/redo, and zip roundtrip',
      () async {
        // Cold start without opening ComicWorkspacePage
        final summary = await h.call('comic_state', {'action': 'summary'});
        expect(summary['details']['initialized'], isTrue);
        expect(summary['details']['project_id'], isNotEmpty);

        // Create dedicated project
        final created = await h.call('comic_project', {
          'action': 'create',
          'title': '测试漫画工程',
          'layout': 'portrait',
          'template_id': 'hero-top',
          'reading_direction': 'rtl',
          'background_color': '#FAF6EE',
        });
        final projectId = created['details']['project']['id'] as String;
        expect(created['details']['project']['title'], '测试漫画工程');

        // Verify persisted on disk immediately
        final projectJsonFile = File(
          p.join(h.comicProjectsDir.path, projectId, 'project.json'),
        );
        expect(await projectJsonFile.exists(), isTrue);

        // Add page 2 from template, update page, duplicate, reorder, set position
        final page2Res = await h.call('comic_project', {
          'action': 'add_page',
          'template_id': 'yonkoma-classic',
          'title': '第二页',
        });
        final page2Id = page2Res['details']['page']['id'] as String;
        expect(page2Res['details']['page_count'], 2);

        await h.call('comic_project', {
          'action': 'update_page',
          'page_id': page2Id,
          'width': 960,
          'height': 1344,
          'background_color': '#F0F4FF',
          'reading_direction': 'ltr',
        });

        await h.call('comic_project', {
          'action': 'set_page_position',
          'page_id': page2Id,
          'x': 1200,
          'y': 150,
        });
        final overview = await h.call('comic_state', {
          'action': 'read_overview',
        });
        expect(overview['details']['slots'], hasLength(2));
        expect(overview['details']['slots'][1]['is_custom_positioned'], isTrue);

        await h.call('comic_project', {
          'action': 'reset_overview_positions',
        });

        final dupRes = await h.call('comic_project', {
          'action': 'duplicate_page',
          'page_id': page2Id,
        });
        final dupPageId = dupRes['details']['page']['id'] as String;
        expect(dupRes['details']['page_count'], 3);

        await h.call('comic_project', {
          'action': 'reorder_page',
          'page_id': dupPageId,
          'insert_index': 0,
        });

        // Undo & redo
        final undoRes = await h.call('comic_state', {
          'action': 'undo',
          'steps': 1,
        });
        expect(undoRes['details']['undone_steps'], 1);
        expect(undoRes['details']['can_redo'], isTrue);

        final redoRes = await h.call('comic_state', {
          'action': 'redo',
          'steps': 1,
        });
        expect(redoRes['details']['redone_steps'], 1);

        // Export editable .wofcomic.zip and re-import as copy
        final zipRes = await h.call('comic_export', {
          'action': 'export_project_zip',
          'file_name': 'backup_comic',
        });
        final zipPath = zipRes['details']['path'] as String;
        expect(zipPath, endsWith('.wofcomic.zip'));

        final imported = await h.call('comic_project', {
          'action': 'import_zip',
          'path': zipPath,
        });
        final importedId = imported['details']['project']['id'] as String;
        expect(importedId, isNot(projectId));
        expect(imported['details']['project']['page_count'], 3);

        // Delete page & delete projects
        await h.call('comic_project', {
          'action': 'delete_page',
          'page_id': dupPageId,
        });
        await h.call('comic_project', {
          'action': 'delete_project',
          'project_id': importedId,
        });
        await h.call('comic_project', {
          'action': 'delete_project',
          'project_id': projectId,
        });
      },
    );

    test(
      'layers, strokes, panels, images, genConfig, refs, elements, bubbles, stickers, colors, pixel sampling & HD export',
      () async {
        // Prepare test images
        final redPng = await _makeSolidPng(
          256,
          256,
          const ui.Color(0xFFE53935),
        );
        final bluePng = await _makeSolidPng(
          256,
          256,
          const ui.Color(0xFF1E88E5),
        );
        final wsImgFile = File(p.join(h.workspaceDir.path, 'panel_art.png'));
        await wsImgFile.writeAsBytes(redPng, flush: true);
        h.memoryImages['mem_blue'] = bluePng;

        await h.call('comic_project', {
          'action': 'create',
          'title': '全功能渲染验证',
          'template_id': 'blank',
          'background_color': '#FFFDF5',
        });

        // 1. Layer + stroke + locked guard
        final layerRes = await h.call('comic_layer', {
          'action': 'create',
          'name': '草稿线层',
          'kind': 'drawing',
          'opacity': 0.9,
        });
        final drawLayerId = layerRes['details']['layer']['id'] as String;
        final strokeRes = await h.call('comic_layer', {
          'action': 'add_stroke',
          'layer_id': drawLayerId,
          'points': [
            {'x': 50, 'y': 50},
            {'x': 150, 'y': 150},
          ],
          'color': '#111111',
          'stroke_width': 6,
        });
        final strokeId = strokeRes['details']['stroke']['id'] as String;
        await h.call('comic_layer', {
          'action': 'update_stroke',
          'stroke_id': strokeId,
          'color': '#222222',
        });

        // Lock layer and verify write blocked with layer_locked
        await h.call('comic_layer', {
          'action': 'update',
          'layer_id': drawLayerId,
          'locked': true,
        });
        await expectLater(
          h.call('comic_layer', {
            'action': 'add_stroke',
            'layer_id': drawLayerId,
            'points': [
              {'x': 10, 'y': 10},
            ],
          }),
          throwsA(
            isA<NaiAgentToolError>().having(
              (e) => e.code,
              'code',
              'layer_locked',
            ),
          ),
        );
        await h.call('comic_layer', {
          'action': 'update',
          'layer_id': drawLayerId,
          'locked': false,
        });

        // 2. Panels: add_rect, add_polygon, invalid polygon guard, split, image bind, genConfig, refs
        final rectPanelRes = await h.call('comic_panel', {
          'action': 'add_rect',
          'x': 60,
          'y': 60,
          'width': 760,
          'height': 520,
          'border_width': 5,
          'border_color': '#111111',
        });
        final panel1Id = rectPanelRes['details']['panel']['id'] as String;

        // Invalid polygon (self-intersecting hourglass) rejected
        await expectLater(
          h.call('comic_panel', {
            'action': 'add_polygon',
            'points': [
              {'x': 0, 'y': 0},
              {'x': 200, 'y': 200},
              {'x': 200, 'y': 0},
              {'x': 0, 'y': 200},
            ],
          }),
          throwsA(
            isA<NaiAgentToolError>().having(
              (e) => e.code,
              'code',
              'invalid_geometry',
            ),
          ),
        );

        // Diagonal trapezoid polygon panel
        final polyPanelRes = await h.call('comic_panel', {
          'action': 'add_polygon',
          'points': [
            {'x': 60, 'y': 620},
            {'x': 820, 'y': 600},
            {'x': 820, 'y': 1180},
            {'x': 60, 'y': 1200},
          ],
          'name': '斜切特写格',
        });
        final panel2Id = polyPanelRes['details']['panel']['id'] as String;

        // Bind workspace image & memory image_id + history switching
        await h.call('comic_panel', {
          'action': 'set_image',
          'panel_id': panel1Id,
          'path': 'panel_art.png',
          'fit': 'cover',
        });
        await h.call('comic_panel', {
          'action': 'set_image',
          'panel_id': panel2Id,
          'image_id': 'mem_blue',
          'fit': 'contain',
        });
        await h.call('comic_panel', {
          'action': 'transform_image',
          'panel_id': panel1Id,
          'image_scale': 3.5,
          'image_rotation_deg': 5,
        });

        // Recommend resolution (pure read) + update_gen_config + refs
        final recRes = await h.call('comic_panel', {
          'action': 'recommend_resolution',
          'panel_id': panel1Id,
        });
        expect(recRes['details']['primary']['width'], greaterThanOrEqualTo(512));

        final genRes = await h.call('comic_panel', {
          'action': 'update_gen_config',
          'panel_id': panel1Id,
          'gen_config': {
            'prompt': '1girl, manga ink style, dramatic lighting',
            'negative_prompt': 'lowres',
            'width': recRes['details']['primary']['width'],
            'height': recRes['details']['primary']['height'],
            'steps': 28,
            'cfg_scale': 5.5,
            'batch_count': 2,
            'global_ai_choice': false,
            'characters': [
              {
                'name': '女主',
                'gender': 'female',
                'prompt': '1girl, silver hair, smiling',
                'x': 0.3,
                'y': 0.5,
              },
            ],
          },
        });
        expect(
          genRes['details']['panel']['gen_config']['characters'],
          hasLength(1),
        );

        await h.call('comic_panel', {
          'action': 'set_ref_image',
          'panel_id': panel1Id,
          'ref_slot': 'source',
          'image_id': 'mem_blue',
        });
        await h.call('comic_panel', {
          'action': 'add_vibe',
          'panel_id': panel1Id,
          'image_id': 'mem_blue',
          'strength': 0.65,
        });
        final prRes = await h.call('comic_panel', {
          'action': 'add_precise_ref',
          'panel_id': panel1Id,
          'image_id': 'mem_blue',
          'ref_type': 'characterAndStyle',
        });
        final prId = prRes['details']['ref_id'] as String;
        await h.call('comic_panel', {
          'action': 'remove_precise_ref',
          'panel_id': panel1Id,
          'ref_id': prId,
        });
        await h.call('comic_panel', {
          'action': 'remove_vibe',
          'panel_id': panel1Id,
          'ref_index': 0,
        });

        // 3. Assets discovery: fonts (20 files / 16 bundled families), 21 bubbles, 157 stickers (97 SVG), 168+ templates
        final fontsRes = await h.call('comic_assets', {'action': 'fonts'});
        expect(fontsRes['details']['bundled_count'], greaterThanOrEqualTo(16));
        final presetsRes = await h.call('comic_assets', {
          'action': 'text_presets',
        });
        expect(presetsRes['details']['total'], greaterThanOrEqualTo(16));
        final bubblesRes = await h.call('comic_assets', {
          'action': 'bubble_presets',
        });
        expect(bubblesRes['details']['total'], 21);
        final stickersRes = await h.call('comic_assets', {
          'action': 'stickers',
          'limit': 200,
        });
        expect(stickersRes['details']['total'], 157);
        expect(stickersRes['details']['svg_count'], 97);
        final tplsRes = await h.call('comic_assets', {
          'action': 'templates',
          'limit': 200,
        });
        expect(tplsRes['details']['total'], greaterThanOrEqualTo(168));

        final firstPresetId = presetsRes['details']['items'][0]['id'] as String;
        final firstStickerId =
            stickersRes['details']['items'][0]['id'] as String;

        // 4. Elements: speech bubble (tail + bezier curve split), SFX text, builtin sticker with tint
        final bubbleRes = await h.call('comic_element', {
          'action': 'add_bubble',
          'bubble_preset': 'shout',
          'text': '这就是漫画工作台桥接！',
          'text_preset_id': firstPresetId,
          'font_size': 34,
          'writing_mode': 'vertical-rl',
          'center_x': 440,
          'center_y': 300,
          'width': 320,
          'height': 240,
          'fill_color': '#FFFFFF',
          'stroke_color': '#111111',
          'stroke_width': 3,
        });
        final bubbleId = bubbleRes['details']['element']['id'] as String;

        await h.call('comic_element', {
          'action': 'update_bubble_tail',
          'element_id': bubbleId,
          'tail_tip': {'x': 12, 'y': 95},
        });
        await h.call('comic_element', {
          'action': 'split_bubble_curve',
          'element_id': bubbleId,
          'contour_index': 0,
          'node_index': 0,
        });
        await h.call('comic_element', {
          'action': 'set_bubble_node',
          'element_id': bubbleId,
          'contour_index': 0,
          'node_index': 1,
          'handle': 'anchor',
          'x': 45,
          'y': 15,
        });

        final sfxRes = await h.call('comic_element', {
          'action': 'add_text',
          'text': 'ドンッ!!',
          'x': 120,
          'y': 700,
          'width': 260,
          'height': 140,
          'font_size': 52,
          'bold': true,
          'slant_deg': -12,
          'text_color': '#E5484D',
          'text_stroke_color': '#FFFFFF',
          'text_stroke_width': 4,
          'glow_enabled': true,
          'glow_color': '#FFF59D',
          'jitter_amount': 3,
        });
        final sfxId = sfxRes['details']['element']['id'] as String;

        final stickerRes = await h.call('comic_element', {
          'action': 'add_sticker',
          'sticker_id': firstStickerId,
          'center_x': 680,
          'center_y': 850,
          'rotation_deg': 15,
          'opacity': 0.9,
          'tint_color': '#FF6B9D',
          'blend_mode': 'multiply',
        });
        final stickerElId = stickerRes['details']['element']['id'] as String;

        // 5. Color tools: palette, apply, batch_recolor, and eyedropper pixel sampling
        final palette = await h.call('comic_color', {'action': 'palette'});
        expect(palette['details']['manga_palette'], hasLength(8));

        await h.call('comic_color', {
          'action': 'apply',
          'target_type': 'page_background',
          'color': '#102030',
        });
        await h.call('comic_color', {
          'action': 'apply',
          'target_type': 'sticker_tint',
          'target_id': stickerElId,
          'color': null,
        });
        await h.call('comic_color', {
          'action': 'batch_recolor',
          'target_type': 'panel_border',
          'color': '#00FF00',
          'stroke_width': 4,
        });

        // Eyedropper sample at (5,5) -> page background #102030, and inside red panel (200,120) -> #E53935
        final sampleRes = await h.call('comic_color', {
          'action': 'sample_pixel',
          'points': [
            {'x': 5, 'y': 5},
            {'x': 200, 'y': 120},
          ],
        });
        final samples = sampleRes['details']['samples'] as List;
        expect(samples[0]['hex'], '#102030');
        expect(samples[1]['r'], greaterThan(200));
        expect(samples[1]['b'], lessThan(80));

        // 6. Offscreen export: preview_page (with vision image block) + HD PNG + all ZIP
        final previewRes = await h.call('comic_export', {
          'action': 'preview_page',
          'scale': 0.5,
          'include_image': true,
        });
        expect(previewRes['details']['image_included'], isTrue);
        expect(previewRes['content'], hasLength(2));
        expect(previewRes['content'][1]['type'], 'image');

        final pngExport = await h.call('comic_export', {
          'action': 'export_page_png',
          'scale': 1.0,
          'file_name': 'rendered_page',
        });
        final exportedFileInfo =
            (pngExport['details']['files'] as List).first as Map;
        final exportedFile = File(exportedFileInfo['absolute_path'] as String);
        expect(await exportedFile.exists(), isTrue);
        final exportedBytes = await exportedFile.readAsBytes();
        expect(exportedBytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
        final stats = await _inspectPngPixels(exportedBytes);
        expect(stats.width, 896);
        expect(stats.height, 1280);
        // Must contain multiple distinct colors (bg + red panel + blue panel + bubble + SFX + border)
        expect(stats.uniqueColors.length, greaterThanOrEqualTo(5));

        final zipAllRes = await h.call('comic_export', {
          'action': 'export_all_zip',
          'scale': 0.5,
        });
        final zipAllFile = File(zipAllRes['details']['absolute_path'] as String);
        expect(await zipAllFile.exists(), isTrue);
        final archive = ZipDecoder().decodeBytes(
          await zipAllFile.readAsBytes(),
        );
        expect(archive.findFile('001.png'), isNotNull);

        // Cleanup element & stroke checks
        await h.call('comic_element', {
          'action': 'delete_element',
          'element_id': sfxId,
        });
        await h.call('comic_layer', {
          'action': 'delete_stroke',
          'stroke_id': strokeId,
        });
      },
    );

    test(
      'comic_batch supports \$ref chaining, preview_after, and blocks destructive actions pre-flight',
      () async {
        // Destructive action inside batch must fail BEFORE step 0 runs
        await h.call('comic_project', {
          'action': 'create',
          'title': '批量事务测试',
          'template_id': 'blank',
        });
        final initialPanelCount =
            h.container.read(comicWorkspaceProvider).activePage!.panels.length;

        await expectLater(
          h.call('comic_batch', {
            'action': 'execute',
            'steps': [
              {
                'tool': 'comic_panel',
                'arguments': {
                  'action': 'add_rect',
                  'x': 40,
                  'y': 40,
                  'width': 300,
                  'height': 300,
                },
              },
              {
                'tool': 'comic_panel',
                'arguments': {'action': 'delete_panel', 'panel_id': 'fake'},
              },
            ],
          }),
          throwsA(
            isA<NaiAgentToolError>().having(
              (e) => e.code,
              'code',
              'invalid_comic_args',
            ),
          ),
        );
        // Step 0 must NOT have executed
        expect(
          h.container.read(comicWorkspaceProvider).activePage!.panels.length,
          initialPanelCount,
        );

        // Dynamic $ref: action must also be blocked pre-flight before step 0 runs
        await expectLater(
          h.call('comic_batch', {
            'action': 'execute',
            'steps': [
              {
                'as': 'seed',
                'tool': 'comic_element',
                'arguments': {'action': 'add_text', 'text': 'delete_panel'},
              },
              {
                'tool': 'comic_panel',
                'arguments': {
                  'action': r'$ref:seed.element.text',
                  'panel_id': 'fake',
                },
              },
            ],
          }),
          throwsA(
            isA<NaiAgentToolError>().having(
              (e) => e.code,
              'code',
              'invalid_comic_args',
            ),
          ),
        );
        expect(
          h.container.read(comicWorkspaceProvider).activePage!.elements,
          isEmpty,
        );

        // Valid multi-step batch with $ref chaining and preview_after
        final batchRes = await h.call('comic_batch', {
          'action': 'execute',
          'preview_after': true,
          'preview_scale': 0.25,
          'steps': [
            {
              'as': 'tpl',
              'tool': 'comic_project',
              'arguments': {
                'action': 'apply_template',
                'template_id': 'hero-top',
              },
            },
            {
              'as': 'p0',
              'tool': 'comic_panel',
              'arguments': {
                'action': 'update_gen_config',
                'panel_id': r'$ref:tpl.page.panels[0].id',
                'gen_config': {'prompt': '1girl, rooftop sunset'},
              },
            },
            {
              'as': 'b1',
              'tool': 'comic_element',
              'arguments': {
                'action': 'add_bubble',
                'bubble_preset': 'speech',
                'text': '批量原子编排成功！',
              },
            },
            {
              'tool': 'comic_color',
              'arguments': {
                'action': 'apply',
                'target_type': 'bubble_stroke',
                'target_id': r'$ref:b1.element.id',
                'color': '#E5484D',
              },
            },
          ],
        });
        expect(batchRes['details']['completed_steps'], 4);
        expect(batchRes['details']['image_included'], isTrue);
        expect(batchRes['content'], hasLength(2));

        // Dragging guard returns busy when ephemeralPage is active
        h.container.read(comicWorkspaceProvider.notifier).beginPageDrag();
        await expectLater(
          h.call('comic_element', {
            'action': 'add_text',
            'text': 'blocked while dragging',
          }),
          throwsA(
            isA<NaiAgentToolError>().having((e) => e.code, 'code', 'busy'),
          ),
        );
        h.container.read(comicWorkspaceProvider.notifier).cancelPageDrag();
      },
    );

    test(
      'regression checks: crop_mask bounds & null reset, explicit unlocked layer_id when dialogue locked, and set_bubble_node target_x/target_y',
      () async {
        await h.call('comic_project', {
          'action': 'create',
          'title': '回归验收工程',
          'template_id': 'blank',
        });

        final stickersRes = await h.call('comic_assets', {
          'action': 'stickers',
          'limit': 5,
        });
        final firstStickerId =
            stickersRes['details']['items'][0]['id'] as String;

        // 1. Lock default 'dialogue' layer, create unlocked custom layer, verify explicit layer_id works for bubble/text/sticker
        await h.call('comic_layer', {
          'action': 'update',
          'layer_id': 'dialogue',
          'locked': true,
        });
        final customLayerRes = await h.call('comic_layer', {
          'action': 'create',
          'name': '自定义开放层',
        });
        final customLayerId = customLayerRes['details']['layer']['id'] as String;

        // Without explicit layer_id, adding a bubble hits the locked default dialogue layer
        await expectLater(
          h.call('comic_element', {
            'action': 'add_bubble',
            'text': '默认层已锁定',
          }),
          throwsA(
            isA<NaiAgentToolError>().having(
              (e) => e.code,
              'code',
              'layer_locked',
            ),
          ),
        );

        final bRes = await h.call('comic_element', {
          'action': 'add_bubble',
          'layer_id': customLayerId,
          'text': '自定义层气泡',
        });
        final tRes = await h.call('comic_element', {
          'action': 'add_text',
          'layer_id': customLayerId,
          'text': '自定义层文字',
        });
        final sRes = await h.call('comic_element', {
          'action': 'add_sticker',
          'layer_id': customLayerId,
          'sticker_id': firstStickerId,
        });

        final bEl = bRes['details']['element'] as Map<String, dynamic>;
        final tEl = tRes['details']['element'] as Map<String, dynamic>;
        final sEl = sRes['details']['element'] as Map<String, dynamic>;
        expect(bEl['layer_id'], customLayerId);
        expect(tEl['layer_id'], customLayerId);
        expect(sEl['layer_id'], customLayerId);
        expect(
          (tEl['order'] as num).toDouble(),
          greaterThan((bEl['order'] as num).toDouble()),
        );
        expect(
          (sEl['order'] as num).toDouble(),
          greaterThan((tEl['order'] as num).toDouble()),
        );

        // 2. crop_mask valid 0..1 update, out-of-range rejection, and null reset to fullMask
        final stickerElId = sEl['id'] as String;
        final validMask = [
          {'x': 0.1, 'y': 0.1},
          {'x': 0.9, 'y': 0.1},
          {'x': 0.9, 'y': 0.9},
          {'x': 0.1, 'y': 0.9},
        ];
        final croppedRes = await h.call('comic_element', {
          'action': 'update',
          'element_id': stickerElId,
          'crop_mask': validMask,
        });
        expect(croppedRes['details']['element']['crop_mask'], hasLength(4));
        expect(
          (croppedRes['details']['element']['crop_mask'][0]['x'] as num)
              .toDouble(),
          closeTo(0.1, 1e-6),
        );

        await expectLater(
          h.call('comic_element', {
            'action': 'update',
            'element_id': stickerElId,
            'crop_mask': [
              {'x': -0.1, 'y': 0.0},
              {'x': 1.2, 'y': 0.0},
              {'x': 0.5, 'y': 1.0},
            ],
          }),
          throwsA(
            isA<NaiAgentToolError>().having(
              (e) => e.code,
              'code',
              'invalid_comic_args',
            ),
          ),
        );

        final resetMaskRes = await h.call('comic_element', {
          'action': 'update',
          'element_id': stickerElId,
          'crop_mask': null,
        });
        final resetMask =
            resetMaskRes['details']['element']['crop_mask'] as List;
        expect(resetMask, hasLength(4));
        expect((resetMask[0]['x'] as num).toDouble(), closeTo(0.0, 1e-6));
        expect((resetMask[0]['y'] as num).toDouble(), closeTo(0.0, 1e-6));
        expect((resetMask[2]['x'] as num).toDouble(), closeTo(1.0, 1e-6));
        expect((resetMask[2]['y'] as num).toDouble(), closeTo(1.0, 1e-6));

        // 3. set_bubble_node accepts target_x / target_y aliases
        final bubbleElId = bEl['id'] as String;
        final nodeRes = await h.call('comic_element', {
          'action': 'set_bubble_node',
          'element_id': bubbleElId,
          'contour_index': 0,
          'node_index': 0,
          'handle': 'anchor',
          'target_x': 33,
          'target_y': 44,
        });
        final contours =
            nodeRes['details']['element']['bubble']['custom_contours'] as List;
        final node0 = (contours.first as List).first as Map<String, dynamic>;
        expect((node0['x'] as num).toDouble(), closeTo(33.0, 1e-6));
        expect((node0['y'] as num).toDouble(), closeTo(44.0, 1e-6));
      },
    );

    test(
      'end-to-end stdio MCP over real KritaBridgeServer WebSocket drives comic_* tools and renders PNG',
      () async {
        final root = await Directory.systemTemp.createTemp('comic-mcp-e2e-');
        final store = AgentWorkspaceStore(Directory(p.join(root.path, 'data')));
        final controller = NaiAgentWorkspaceController(
          store: store,
          initialWorkspaceName: 'ComicE2E',
          initialChatName: 'Chat',
          startClient: (a, b, c, d, e) async =>
              throw StateError('External sessions must never start Pi'),
        );
        controller.ready = controller.initialize(restoreHistory: false);
        await controller.ready;
        await store.patchSettings({
          'studioMcpEnabled': true,
          'permissionMode': 'auto',
        });

        final comicProjectsDir = await Directory(
          p.join(root.path, 'comic_projects'),
        ).create();
        final comicTemplatesDir = await Directory(
          p.join(root.path, 'comic_templates'),
        ).create();
        final comicFontsDir = await Directory(
          p.join(root.path, 'comic_fonts'),
        ).create();
        final comicStickersDir = await Directory(
          p.join(root.path, 'comic_stickers'),
        ).create();

        final projectRepo = ComicProjectRepository(
          rootPathResolver: () async => comicProjectsDir.path,
        );
        final templateRepo = ComicTemplateRepository(
          rootPathResolver: () async => comicTemplatesDir.path,
        );
        final fontRepo = ComicFontRepository(
          resolveUserAssetPath: (_) async => comicFontsDir.path,
        );
        final stickerRepo = ComicStickerRepository(
          resolveUserAssetPath: (_) async => comicStickersDir.path,
        );
        final exportService = ComicExportService(
          projectRepository: projectRepo,
          userStickerRootResolver: () async => comicStickersDir.path,
        );

        final server = KritaBridgeServer(
          discoveryDirectory: Directory(p.join(root.path, 'bridge')),
        )..agentToolsEnabled = true;
        await server.start(preferredPort: 0);

        late ProviderContainer e2eContainer;
        e2eContainer = ProviderContainer(
          overrides: [
            comicProjectRepositoryProvider.overrideWithValue(projectRepo),
            comicTemplateRepositoryProvider.overrideWithValue(templateRepo),
            comicFontRepositoryProvider.overrideWithValue(fontRepo),
            comicStickerRepositoryProvider.overrideWithValue(stickerRepo),
            comicExportServiceProvider.overrideWithValue(exportService),
            systemFontListProvider.overrideWith(
              (_) async => const <FontConfig>[],
            ),
            naiAgentControllerProvider.overrideWith((ref) => controller),
            naiAgentWindowControllerProvider.overrideWith(
              (ref) => NaiAgentWindowController(
                host: null,
                readSettings: store.readSettings,
                saveExpanded: (expanded) async {},
              ),
            ),
            naiAgentSkillsProvider.overrideWith(
              (ref, id) async => const NaiAgentSkillInventory([], 0, {}),
            ),
            naiAgentStudioFactoryProvider.overrideWith((ref) {
              return (
                workspace,
                data,
                allowsImages, {
                visionAccess = const NaiAgentVisionAccess(),
                owner,
              }) {
                late final NaiAgentStudioTools studio;
                final comic = NaiAgentComicBinding(
                  ref,
                  workspace,
                  (params, token) => studio.loadImage(params, token),
                  () => true,
                  allowsImages: allowsImages,
                );
                studio = NaiAgentStudioTools(
                  workspaceDirectory: workspace,
                  allowsImages: allowsImages,
                  visionAccess: visionAccess,
                  readDraft: () => BridgeDraftSnapshot(fields: const {}),
                  readSummary: (_) => const {},
                  isGenerating: () => false,
                  backupDraft: (_) async => '',
                  writeDraft: (_) => const [],
                  readImage: (_) => null,
                  domainTools: comic.tools,
                );
                return studio;
              };
            }),
          ],
        );

        final gateway = e2eContainer.read(
          Provider((ref) => NaiAgentExternalBridge(ref, server)),
        );
        final reqSub = server.requests.listen((req) {
          unawaited(server.inClientScope(req, () => gateway.handle(req)));
        });
        final discSub = server.disconnections.listen(gateway.disconnected);

        final process = await Process.start(agentTestNode, [
          File('tool/nai_agent/external-mcp.mjs').absolute.path,
          '--client',
          'ComicE2EClient',
          '--discovery',
          server.discoveryFile.path,
        ]);
        final lines = StreamIterator(
          process.stdout
              .transform(utf8.decoder)
              .transform(const LineSplitter()),
        );
        final stderrFuture = process.stderr.transform(utf8.decoder).join();

        Future<Map<String, dynamic>> rpc(
          int id,
          String method, [
          Map<String, dynamic> args = const {},
        ]) async {
          process.stdin.writeln(
            jsonEncode({
              'jsonrpc': '2.0',
              'id': id,
              'method': method,
              'params': args,
            }),
          );
          if (!await lines.moveNext().timeout(const Duration(seconds: 20))) {
            throw StateError('MCP closed: ${await stderrFuture}');
          }
          return jsonDecode(lines.current) as Map<String, dynamic>;
        }

        try {
          await rpc(1, 'initialize');
          final listRes = await rpc(2, 'tools/list');
          final toolNames = (listRes['result']['tools'] as List)
              .map((t) => (t as Map)['name'] as String)
              .toList();
          expect(toolNames, hasLength(36));
          expect(toolNames, containsAll(['comic_project', 'comic_export']));

          final createRes = await rpc(3, 'tools/call', {
            'name': 'comic_project',
            'arguments': {
              'action': 'create',
              'title': 'MCP 实机链路测试',
              'template_id': 'hero-top',
              'background_color': '#F5EFE0',
            },
          });
          expect(createRes['result']['isError'], isNot(true));

          final batchRes = await rpc(4, 'tools/call', {
            'name': 'comic_batch',
            'arguments': {
              'action': 'execute',
              'steps': [
                {
                  'as': 'b1',
                  'tool': 'comic_element',
                  'arguments': {
                    'action': 'add_bubble',
                    'bubble_preset': 'speech',
                    'text': 'MCP 端到端成功！',
                    'center_x': 448,
                    'center_y': 300,
                  },
                },
                {
                  'tool': 'comic_color',
                  'arguments': {
                    'action': 'apply',
                    'target_type': 'bubble_fill',
                    'target_id': r'$ref:b1.element.id',
                    'color': '#FFF3CD',
                  },
                },
              ],
            },
          });
          expect(batchRes['result']['isError'], isNot(true));

          final expRes = await rpc(5, 'tools/call', {
            'name': 'comic_export',
            'arguments': {
              'action': 'export_page_png',
              'scale': 0.5,
              'file_name': 'mcp_e2e_page',
            },
          });
          expect(expRes['result']['isError'], isNot(true));
          final expText =
              (expRes['result']['content'] as List).first['text'] as String;
          final expPayload = jsonDecode(expText) as Map<String, dynamic>;
          final outFile = File(
            (expPayload['files'] as List).first['absolute_path'] as String,
          );
          expect(await outFile.exists(), isTrue);
          final stats = await _inspectPngPixels(await outFile.readAsBytes());
          expect(stats.width, 448);
          expect(stats.height, 640);
          expect(stats.uniqueColors.length, greaterThanOrEqualTo(3));
        } finally {
          await process.stdin.close();
          process.kill();
          await process.exitCode.timeout(
            const Duration(seconds: 5),
            onTimeout: () => -1,
          );
          await lines.cancel();
          await reqSub.cancel();
          await discSub.cancel();
          gateway.close();
          await server.dispose();
          await controller.close();
          e2eContainer.dispose();
          if (await root.exists()) {
            try {
              await root.delete(recursive: true);
            } catch (_) {
              await Future<void>.delayed(const Duration(milliseconds: 150));
              if (await root.exists()) {
                await root.delete(recursive: true);
              }
            }
          }
        }
      },
    );
  });
}
