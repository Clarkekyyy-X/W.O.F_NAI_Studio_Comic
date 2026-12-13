import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:path/path.dart' as p;

import '../../../core/nai_agent/agent_tool.dart';
import '../../../data/models/comic/comic_models.dart';
import '../../../data/services/comic/comic_font_repository.dart';
import '../../../data/services/comic/comic_sticker_repository.dart';
import 'nai_agent_comic_binding.dart';

/// `comic_assets` 全套资产发现与库管理实现（168+ 模板、20+ 字体、16+ 文字样式预设、21 气泡预设、157+ 贴纸）。
class NaiAgentComicAssetActions {
  NaiAgentComicAssetActions(this._host);

  final NaiAgentComicBinding _host;

  List<T> _paginate<T>(List<T> items, int offset, int limit) {
    if (offset >= items.length) return const [];
    return items.sublist(offset, math.min(items.length, offset + limit));
  }

  Map<String, dynamic> _serializeTemplateSummary(ComicTemplate tpl) {
    final ws = _host.wsState;
    return {
      'id': tpl.id,
      'name_zh': tpl.nameZh,
      'name_en': tpl.nameEn,
      'effective_name': ws.effectiveTemplateName(tpl),
      'category': tpl.category.id,
      'effective_category': ws.effectiveTemplateCategoryId(tpl),
      'panel_count': tpl.panels.length,
      'is_spread': tpl.isSpread,
      'has_overlay': tpl.hasOverlayLayer,
      'custom': tpl.custom,
      'favorite': ws.isTemplateFavorite(tpl.id),
      'hidden': ws.isTemplateHidden(tpl.id),
      'aspect_ratio': tpl.aspectRatio,
      'gutter': tpl.gutter,
      'tags': tpl.tags,
      'description_zh': tpl.descriptionZh,
    };
  }

  Map<String, dynamic> _serializeFont(ComicFontOption f) => {
    'id': f.id,
    'family': f.family,
    'display_name_zh': f.displayNameZh,
    'display_name_en': f.displayNameEn,
    'group': f.group.id,
    'recommended_scale_x': f.recommendedScaleX,
    'supports_vertical': f.supportsVertical,
    'is_google_font': f.isGoogleFont,
    'is_custom': f.isCustom,
    'sample_text': f.sampleText,
  };

  Map<String, dynamic> _serializeSticker(
    ComicStickerEntry item,
    Set<String> favIds,
  ) => {
    'id': item.id,
    'pack': item.pack,
    'category': item.category,
    'category_zh': item.categoryZh,
    'name_zh': item.nameZh,
    'name_en': item.nameEn,
    'name_ja': item.nameJa,
    'tags': item.tags,
    'format': item.format,
    'width': item.width,
    'height': item.height,
    'default_blend_mode': item.defaultBlendMode,
    'tintable': item.tintable,
    'tileable': item.tileable,
    'is_mature': item.isMature,
    'is_builtin': item.isBuiltin,
    'has_svg': item.svgAssetPath != null || item.isSvg,
    'favorite': favIds.contains(item.id),
  };

  Future<Map<String, dynamic>> execute(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    await _host.ensureReady(token);
    final action = _host.requireAction(params);
    switch (action) {
      // ---- 只读查询 (9) ----
      case 'templates':
        return _listTemplates(params);
      case 'template_detail':
        return _templateDetail(params);
      case 'template_categories':
        return _templateCategories(params);
      case 'fonts':
        return _listFonts(params, token);
      case 'text_presets':
        return _listTextPresets(params, token);
      case 'bubble_presets':
        return _listBubblePresets(params);
      case 'stickers':
        return _listStickers(params, token);
      case 'sticker_packs':
        return _listStickerPacks(params, token);
      case 'external_sources':
        return _listExternalSources(params, token);

      // ---- 模板库编辑与删除 ----
      case 'save_page_as_template':
        return _savePageAsTemplate(params, token);
      case 'overwrite_template':
        return _overwriteTemplate(params, token);
      case 'rename_template':
        return _renameTemplate(params, token);
      case 'delete_template':
        return _deleteTemplate(params, token);
      case 'toggle_template_favorite':
        return _toggleTemplateFavorite(params, token);
      case 'toggle_template_hidden':
        return _toggleTemplateHidden(params, token);
      case 'assign_template_category':
        return _assignTemplateCategory(params, token);
      case 'reorder_template':
        return _reorderTemplate(params, token);
      case 'create_template_category':
        return _createTemplateCategory(params, token);
      case 'rename_template_category':
        return _renameTemplateCategory(params, token);
      case 'delete_template_category':
        return _deleteTemplateCategory(params, token);
      case 'export_templates':
        return _exportTemplates(params, token);
      case 'import_templates':
        return _importTemplates(params, token);
      case 'reset_template_overrides':
        _host.assertAllowedKeys(params, {'action'});
        await _host.wsNotifier.resetTemplateCatalogOverrides();
        _host.checkAlive(token);
        return naiAgentTextResult({'ok': true});

      // ---- 字体与文字样式预设管理 ----
      case 'refresh_fonts':
        _host.assertAllowedKeys(params, {'action'});
        await _host.fontNotifier.ensureLoaded();
        await _host.fontNotifier.refreshCustomFonts();
        _host.checkAlive(token);
        return naiAgentTextResult({
          'ok': true,
          'custom_count': _host.fontState.customFonts.length,
          'custom_folder_path': _host.fontState.customFolderPath,
        });
      case 'import_font':
        return _importFont(params, token);
      case 'delete_custom_font':
        return _deleteCustomFont(params, token);
      case 'save_text_preset':
        return _saveTextPreset(params, token);
      case 'delete_text_preset':
        return _deleteTextPreset(params, token);

      // ---- 贴纸库管理 ----
      case 'refresh_stickers':
        _host.assertAllowedKeys(params, {'action'});
        await _host.stickerNotifier.ensureLoaded();
        await _host.stickerNotifier.refreshCustomStickers();
        _host.checkAlive(token);
        return naiAgentTextResult({
          'ok': true,
          'custom_count': _host.stickerState.customItems.length,
          'custom_folder_path': _host.stickerState.customFolderPath,
        });
      case 'import_sticker':
        return _importSticker(params, token);
      case 'delete_custom_sticker':
        return _deleteCustomSticker(params, token);
      case 'toggle_sticker_favorite':
        return _toggleStickerFavorite(params, token);
      case 'set_show_mature':
        _host.assertAllowedKeys(params, {'action', 'show_mature'});
        await _host.stickerNotifier.ensureLoaded();
        final show = _host.optionalBool(params, 'show_mature');
        if (show == null) {
          throw const NaiAgentToolError(
            'invalid_comic_args',
            'Missing required boolean field: show_mature',
          );
        }
        await _host.stickerNotifier.setShowMatureEffects(show);
        _host.checkAlive(token);
        return naiAgentTextResult({
          'ok': true,
          'show_mature_effects': _host.stickerState.showMatureEffects,
        });
      default:
        throw NaiAgentToolError(
          'invalid_comic_args',
          'Unsupported comic_assets action: $action',
        );
    }
  }

  Map<String, dynamic> _listTemplates(Map<String, dynamic> params) {
    _host.assertAllowedKeys(params, {
      'action',
      'category',
      'query',
      'favorites_only',
      'include_hidden',
      'is_spread',
      'has_overlay',
      'offset',
      'limit',
    });
    final ws = _host.wsState;
    final category = _host.optionalString(params, 'category') ?? 'all';
    final includeHidden = _host.optionalBool(params, 'include_hidden') ?? false;
    final favoritesOnly = _host.optionalBool(params, 'favorites_only') ?? false;
    final isSpread = _host.optionalBool(params, 'is_spread');
    final hasOverlay = _host.optionalBool(params, 'has_overlay');
    final query = _host.optionalString(params, 'query', maxLength: 200)
        ?.trim()
        .toLowerCase();
    final offset = _host.optionalInt(params, 'offset', min: 0) ?? 0;
    final limit = _host.optionalInt(params, 'limit', min: 1, max: 200) ?? 50;

    var list = ws.templatesForCategory(
      favoritesOnly ? 'favorites' : category,
      includeHidden: includeHidden,
    );
    if (favoritesOnly && category != 'all' && category != 'favorites') {
      list = list
          .where((t) => ws.effectiveTemplateCategoryId(t) == category)
          .toList();
    }
    if (isSpread != null) {
      list = list.where((t) => t.isSpread == isSpread).toList();
    }
    if (hasOverlay != null) {
      list = list.where((t) => t.hasOverlayLayer == hasOverlay).toList();
    }
    if (query != null && query.isNotEmpty) {
      final tokens = query.split(RegExp(r'\s+')).where((t) => t.isNotEmpty);
      list = list.where((tpl) {
        final hay = [
          tpl.id,
          tpl.nameZh,
          tpl.nameEn,
          ws.effectiveTemplateName(tpl),
          tpl.category.id,
          tpl.category.labelZh,
          tpl.descriptionZh,
          ...tpl.tags,
        ].join(' ').toLowerCase();
        return tokens.every(hay.contains);
      }).toList();
    }
    final page = _paginate(list, offset, limit);
    return naiAgentTextResult({
      'ok': true,
      'total': list.length,
      'offset': offset,
      'limit': limit,
      'items': [for (final t in page) _serializeTemplateSummary(t)],
    });
  }

  Map<String, dynamic> _templateDetail(Map<String, dynamic> params) {
    _host.assertAllowedKeys(params, {'action', 'template_id'});
    final id = _host.requireString(params, 'template_id');
    final tpl = _host.wsState.allTemplates
        .where((t) => t.id == id)
        .firstOrNull;
    if (tpl == null) {
      throw NaiAgentToolError('template_missing', 'Template not found: $id');
    }
    return naiAgentTextResult({
      'ok': true,
      'template': {
        ..._serializeTemplateSummary(tpl),
        'panels': [for (final p in tpl.panels) p.toJson()],
      },
    });
  }

  Map<String, dynamic> _templateCategories(Map<String, dynamic> params) {
    _host.assertAllowedKeys(params, {'action', 'include_hidden'});
    final ws = _host.wsState;
    final includeHidden = _host.optionalBool(params, 'include_hidden') ?? false;
    return naiAgentTextResult({
      'ok': true,
      'categories': [
        for (final cat in ws.resolvedCategories)
          {
            'id': cat.id,
            'label_zh': cat.labelZh,
            'label_en': cat.labelEn,
            'is_custom': cat.isCustomCategory,
            'order': cat.order,
            'count': ws
                .templatesForCategory(cat.id, includeHidden: includeHidden)
                .length,
          },
      ],
    });
  }

  Future<Map<String, dynamic>> _listFonts(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'font_group',
      'query',
      'include_system_fonts',
      'offset',
      'limit',
    });
    await _host.fontNotifier.ensureLoaded();
    _host.checkAlive(token);
    final st = _host.fontState;
    final groupRaw = _host.optionalString(params, 'font_group');
    final includeSystem =
        _host.optionalBool(params, 'include_system_fonts') ??
        (groupRaw == 'system');
    final query = _host.optionalString(params, 'query', maxLength: 200);
    final offset = _host.optionalInt(params, 'offset', min: 0) ?? 0;
    final limit = _host.optionalInt(params, 'limit', min: 1, max: 200) ?? 50;

    ComicFontGroup? groupFilter;
    if (groupRaw != null) {
      groupFilter = ComicFontGroup.values
          .where((g) => g.id == groupRaw || g.name == groupRaw)
          .firstOrNull;
      if (groupFilter == null) {
        throw NaiAgentToolError(
          'invalid_comic_args',
          'Invalid font_group: $groupRaw',
        );
      }
    }

    final list = st.allFonts.where((f) {
      if (!includeSystem && f.group == ComicFontGroup.system) return false;
      if (groupFilter != null && f.group != groupFilter) return false;
      if (query != null && query.trim().isNotEmpty && !f.matchesQuery(query)) {
        return false;
      }
      return true;
    }).toList();

    final page = _paginate(list, offset, limit);
    return naiAgentTextResult({
      'ok': true,
      'total': list.length,
      'offset': offset,
      'limit': limit,
      'bundled_count': st.bundledComicFonts.length,
      'group_counts': {
        for (final entry in st.groupCounts.entries) entry.key.id: entry.value,
      },
      'custom_folder_path': st.customFolderPath,
      'items': [for (final f in page) _serializeFont(f)],
    });
  }

  Future<Map<String, dynamic>> _listTextPresets(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {'action', 'category', 'query'});
    await _host.fontNotifier.ensureLoaded();
    _host.checkAlive(token);
    final category = _host.optionalString(params, 'category');
    final query = _host
        .optionalString(params, 'query', maxLength: 200)
        ?.trim()
        .toLowerCase();
    var list = _host.fontState.allPresets;
    if (category != null) {
      list = list.where((p) => p.category == category).toList();
    }
    if (query != null && query.isNotEmpty) {
      list = list.where((p) {
        final hay = [
          p.id,
          p.name,
          p.nameEn,
          p.nameJa,
          p.category,
          p.descriptionZh,
          p.fontFamily,
        ].join(' ').toLowerCase();
        return hay.contains(query);
      }).toList();
    }
    return naiAgentTextResult({
      'ok': true,
      'total': list.length,
      'items': [for (final p in list) p.toJson()],
    });
  }

  Map<String, dynamic> _listBubblePresets(Map<String, dynamic> params) {
    _host.assertAllowedKeys(params, {'action'});
    return naiAgentTextResult({
      'ok': true,
      'total': ComicSpeechBubblePreset.values.length,
      'items': [
        for (final p in ComicSpeechBubblePreset.values)
          {
            'id': p.id,
            'name_zh': p.nameZh,
            'name_en': p.nameEn,
            'aspect_ratio': p.aspectRatio,
            'text_box': {
              'left': p.textBox.left,
              'top': p.textBox.top,
              'width': p.textBox.width,
              'height': p.textBox.height,
            },
            'has_speed_lines': p.hasSpeedLines,
            'is_dashed': p.isDashed,
          },
      ],
    });
  }

  Future<Map<String, dynamic>> _listStickers(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'pack',
      'category',
      'query',
      'favorites_only',
      'recent_only',
      'include_mature',
      'tintable_only',
      'tileable_only',
      'offset',
      'limit',
    });
    await _host.stickerNotifier.ensureLoaded();
    _host.checkAlive(token);
    final st = _host.stickerState;
    final pack = _host.optionalString(params, 'pack');
    final category = _host.optionalString(params, 'category');
    final query = _host.optionalString(params, 'query', maxLength: 200);
    final favOnly = _host.optionalBool(params, 'favorites_only') ?? false;
    final recentOnly = _host.optionalBool(params, 'recent_only') ?? false;
    final includeMature =
        _host.optionalBool(params, 'include_mature') ?? st.showMatureEffects;
    final tintableOnly = _host.optionalBool(params, 'tintable_only') ?? false;
    final tileableOnly = _host.optionalBool(params, 'tileable_only') ?? false;
    final offset = _host.optionalInt(params, 'offset', min: 0) ?? 0;
    final limit = _host.optionalInt(params, 'limit', min: 1, max: 200) ?? 50;

    Iterable<ComicStickerEntry> pool = recentOnly
        ? st.recentItems
        : (favOnly ? st.favoriteItems : st.allItems);
    pool = pool.where((item) {
      if (!includeMature && item.isMature) return false;
      if (pack != null && item.pack != pack) return false;
      if (category != null && item.category != category) return false;
      if (tintableOnly && !item.tintable) return false;
      if (tileableOnly && !item.tileable) return false;
      if (query != null && query.trim().isNotEmpty && !item.matchesQuery(query)) {
        return false;
      }
      return true;
    });
    final list = pool.toList();
    final page = _paginate(list, offset, limit);
    final svgCount = list.where((i) => i.svgAssetPath != null || i.isSvg).length;
    return naiAgentTextResult({
      'ok': true,
      'total': list.length,
      'svg_count': svgCount,
      'offset': offset,
      'limit': limit,
      'show_mature_effects': st.showMatureEffects,
      'custom_folder_path': st.customFolderPath,
      'items': [for (final i in page) _serializeSticker(i, st.favoriteIds)],
    });
  }

  Future<Map<String, dynamic>> _listStickerPacks(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {'action', 'include_mature'});
    await _host.stickerNotifier.ensureLoaded();
    _host.checkAlive(token);
    final st = _host.stickerState;
    final includeMature =
        _host.optionalBool(params, 'include_mature') ?? st.showMatureEffects;
    final packs = st.packs
        .where((pack) => includeMature || !pack.isMature)
        .toList();
    return naiAgentTextResult({
      'ok': true,
      'show_mature_effects': st.showMatureEffects,
      'custom_folder_path': st.customFolderPath,
      'total_builtin': st.builtinItems.length,
      'total_custom': st.customItems.length,
      'packs': [
        for (final pack in packs)
          {
            'id': pack.id,
            'name_zh': pack.nameZh,
            'name_en': pack.nameEn,
            'name_ja': pack.nameJa,
            'is_mature': pack.isMature,
            'order': pack.order,
            'count': pack.count,
          },
      ],
    });
  }

  Future<Map<String, dynamic>> _listExternalSources(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {'action'});
    await _host.stickerNotifier.ensureLoaded();
    _host.checkAlive(token);
    return naiAgentTextResult({
      'ok': true,
      'categories': [
        for (final cat in _host.stickerState.externalCategories)
          {
            'id': cat.id,
            'name_zh': cat.nameZh,
            'name_en': cat.nameEn,
            'sources': [
              for (final s in cat.sources)
                {
                  'id': s.id,
                  'name': s.name,
                  'url': s.url,
                  'formats': s.formats,
                  'license': s.license,
                  'redistributable': s.redistributable,
                  'tags': s.tags,
                  'description_zh': s.descriptionZh,
                },
            ],
          },
      ],
    });
  }

  Future<Map<String, dynamic>> _savePageAsTemplate(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {'action', 'page_id', 'name', 'tags'});
    _host.ensureNotDragging();
    _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final name = _host.requireString(params, 'name', maxLength: 120);
    final tags = (params['tags'] is List)
        ? (params['tags'] as List).whereType<String>().toList()
        : const <String>[];
    final saved = await _host.wsNotifier.saveActivePageAsCustomTemplate(
      name,
      tags: tags,
    );
    _host.checkAlive(token);
    if (saved == null) {
      throw const NaiAgentToolError(
        'invalid_geometry',
        'Active page has no visible panels to save as a template',
      );
    }
    return naiAgentTextResult({
      'ok': true,
      'template': _serializeTemplateSummary(saved),
    });
  }

  Future<Map<String, dynamic>> _overwriteTemplate(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {'action', 'page_id', 'template_id'});
    _host.ensureNotDragging();
    _host.resolveTargetPage(
      _host.optionalString(params, 'page_id'),
      activateForEdit: true,
    );
    final id = _host.requireString(params, 'template_id');
    if (!_host.wsState.customTemplates.any((t) => t.id == id)) {
      throw NaiAgentToolError(
        'template_missing',
        'Custom template not found: $id',
      );
    }
    final updated = await _host.wsNotifier
        .overwriteCustomTemplateFromActivePage(id);
    _host.checkAlive(token);
    if (updated == null) {
      throw const NaiAgentToolError(
        'invalid_geometry',
        'Active page has no visible panels to overwrite template',
      );
    }
    return naiAgentTextResult({
      'ok': true,
      'template': _serializeTemplateSummary(updated),
    });
  }

  Future<Map<String, dynamic>> _renameTemplate(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {'action', 'template_id', 'name'});
    final id = _host.requireString(params, 'template_id');
    final name = _host.requireString(params, 'name', maxLength: 120);
    if (!_host.wsState.allTemplates.any((t) => t.id == id)) {
      throw NaiAgentToolError('template_missing', 'Template not found: $id');
    }
    await _host.wsNotifier.renameTemplate(id, name);
    _host.checkAlive(token);
    final tpl = _host.wsState.allTemplates.firstWhere((t) => t.id == id);
    return naiAgentTextResult({
      'ok': true,
      'template': _serializeTemplateSummary(tpl),
    });
  }

  Future<Map<String, dynamic>> _deleteTemplate(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {'action', 'template_id'});
    final id = _host.requireString(params, 'template_id');
    if (!_host.wsState.customTemplates.any((t) => t.id == id)) {
      throw NaiAgentToolError(
        'template_missing',
        'Custom template not found (built-in templates cannot be deleted): $id',
      );
    }
    await _host.wsNotifier.deleteCustomTemplate(id);
    _host.checkAlive(token);
    return naiAgentTextResult({'ok': true, 'deleted_template_id': id});
  }

  Future<Map<String, dynamic>> _toggleTemplateFavorite(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {'action', 'template_id'});
    final id = _host.requireString(params, 'template_id');
    if (!_host.wsState.allTemplates.any((t) => t.id == id)) {
      throw NaiAgentToolError('template_missing', 'Template not found: $id');
    }
    await _host.wsNotifier.toggleTemplateFavorite(id);
    _host.checkAlive(token);
    return naiAgentTextResult({
      'ok': true,
      'template_id': id,
      'favorite': _host.wsState.isTemplateFavorite(id),
    });
  }

  Future<Map<String, dynamic>> _toggleTemplateHidden(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {'action', 'template_id'});
    final id = _host.requireString(params, 'template_id');
    if (!_host.wsState.allTemplates.any((t) => t.id == id)) {
      throw NaiAgentToolError('template_missing', 'Template not found: $id');
    }
    await _host.wsNotifier.toggleTemplateHidden(id);
    _host.checkAlive(token);
    return naiAgentTextResult({
      'ok': true,
      'template_id': id,
      'hidden': _host.wsState.isTemplateHidden(id),
    });
  }

  Future<Map<String, dynamic>> _assignTemplateCategory(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'template_id',
      'template_ids',
      'category_id',
    });
    final catId = _host.requireString(params, 'category_id');
    if (!_host.wsState.resolvedCategories.any((c) => c.id == catId)) {
      throw NaiAgentToolError(
        'template_missing',
        'Template category not found: $catId',
      );
    }
    final ids = <String>[];
    final single = _host.optionalString(params, 'template_id');
    if (single != null) ids.add(single);
    final multi = params['template_ids'];
    if (multi is List) {
      for (final item in multi) {
        if (item is String && item.isNotEmpty) ids.add(item);
      }
    }
    if (ids.isEmpty || ids.length > 200) {
      throw const NaiAgentToolError(
        'invalid_comic_args',
        'Provide template_id or template_ids (1..200)',
      );
    }
    await _host.wsNotifier.moveTemplatesToCategory(ids, catId);
    _host.checkAlive(token);
    return naiAgentTextResult({
      'ok': true,
      'category_id': catId,
      'template_ids': ids,
    });
  }

  Future<Map<String, dynamic>> _reorderTemplate(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'category_id',
      'old_index',
      'new_index',
    });
    final catId = _host.requireString(params, 'category_id');
    final oldIdx = _host.optionalInt(params, 'old_index', min: 0);
    final newIdx = _host.optionalInt(params, 'new_index', min: 0);
    if (oldIdx == null || newIdx == null) {
      throw const NaiAgentToolError(
        'invalid_comic_args',
        'old_index and new_index are required',
      );
    }
    await _host.wsNotifier.reorderTemplatesInCategory(catId, oldIdx, newIdx);
    _host.checkAlive(token);
    return naiAgentTextResult({
      'ok': true,
      'category_id': catId,
      'old_index': oldIdx,
      'new_index': newIdx,
    });
  }

  Future<Map<String, dynamic>> _createTemplateCategory(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {'action', 'name'});
    final name = _host.requireString(params, 'name', maxLength: 120);
    final created = await _host.wsNotifier.createCustomTemplateCategory(name);
    _host.checkAlive(token);
    if (created == null) {
      throw const NaiAgentToolError(
        'invalid_comic_args',
        'Category name cannot be empty',
      );
    }
    return naiAgentTextResult({
      'ok': true,
      'category': {
        'id': created.id,
        'name': created.name,
        'order': created.order,
      },
    });
  }

  Future<Map<String, dynamic>> _renameTemplateCategory(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {'action', 'category_id', 'name'});
    final id = _host.requireString(params, 'category_id');
    final name = _host.requireString(params, 'name', maxLength: 120);
    if (!_host.wsState.templateOverrides.customCategories.any(
      (c) => c.id == id,
    )) {
      throw NaiAgentToolError(
        'template_missing',
        'Custom template category not found: $id',
      );
    }
    await _host.wsNotifier.renameCustomTemplateCategory(id, name);
    _host.checkAlive(token);
    return naiAgentTextResult({'ok': true, 'category_id': id, 'name': name});
  }

  Future<Map<String, dynamic>> _deleteTemplateCategory(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {'action', 'category_id'});
    final id = _host.requireString(params, 'category_id');
    if (!_host.wsState.templateOverrides.customCategories.any(
      (c) => c.id == id,
    )) {
      throw NaiAgentToolError(
        'template_missing',
        'Custom template category not found: $id',
      );
    }
    await _host.wsNotifier.deleteCustomTemplateCategory(id);
    _host.checkAlive(token);
    return naiAgentTextResult({'ok': true, 'deleted_category_id': id});
  }

  Future<Map<String, dynamic>> _exportTemplates(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {'action', 'template_ids', 'name'});
    final rawIds = params['template_ids'];
    if (rawIds is! List || rawIds.isEmpty || rawIds.length > 200) {
      throw const NaiAgentToolError(
        'invalid_comic_args',
        'template_ids must be a non-empty array of at most 200 template IDs',
      );
    }
    final ids = rawIds.whereType<String>().where((s) => s.isNotEmpty).toList();
    final jsonStr = _host.wsNotifier.exportTemplatesBundle(ids);
    final fileName = _host.sanitizeExportName(
      _host.optionalString(params, 'name', maxLength: 120) ??
          'comic_templates.json',
      'comic_templates.json',
      '.json',
    );
    final rel = await _host.files.export(
      fileName,
      utf8.encode(jsonStr),
      () => _host.checkAlive(token),
    );
    final root = await _host.workspace.resolveSymbolicLinks();
    return naiAgentTextResult({
      'ok': true,
      'template_count': ids.length,
      'path': rel.replaceAll('\\', '/'),
      'absolute_path': p.join(root, rel),
    });
  }

  Future<Map<String, dynamic>> _importTemplates(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {'action', 'raw_json', 'path'});
    var rawJson = _host.optionalString(params, 'raw_json');
    final relPath = _host.optionalString(params, 'path');
    if (rawJson == null && relPath == null) {
      throw const NaiAgentToolError(
        'invalid_comic_args',
        'Provide raw_json or workspace-relative path for import_templates',
      );
    }
    if (rawJson == null && relPath != null) {
      final bytes = await _host.files.read(relPath);
      _host.checkAlive(token);
      rawJson = utf8.decode(bytes);
    }
    final imported = await _host.wsNotifier.importTemplatesBundle(rawJson!);
    _host.checkAlive(token);
    return naiAgentTextResult({
      'ok': true,
      'imported_count': imported.length,
      'templates': [for (final t in imported) _serializeTemplateSummary(t)],
    });
  }

  Future<Map<String, dynamic>> _importFont(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {'action', 'path'});
    final relPath = _host.requireString(params, 'path');
    final bytes = await _host.files.read(relPath);
    _host.checkAlive(token);
    final ext = p.extension(relPath).toLowerCase();
    if (!ComicFontRepository.supportedExtensions.contains(ext)) {
      throw NaiAgentToolError(
        'font_missing',
        'Font must be .ttf or .otf (got "$ext")',
      );
    }
    await _host.fontNotifier.ensureLoaded();
    final tmpDir = await Directory.systemTemp.createTemp('comic-font-import-');
    try {
      final tmpFile = File(p.join(tmpDir.path, p.basename(relPath)));
      await tmpFile.writeAsBytes(bytes, flush: true);
      final imported = await _host.fontNotifier.importFontFile(tmpFile.path);
      _host.checkAlive(token);
      if (imported == null) {
        throw const NaiAgentToolError(
          'font_missing',
          'Failed to import custom font file',
        );
      }
      return naiAgentTextResult({'ok': true, 'font': _serializeFont(imported)});
    } finally {
      if (await tmpDir.exists()) {
        await tmpDir.delete(recursive: true);
      }
    }
  }

  Future<Map<String, dynamic>> _deleteCustomFont(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {'action', 'font_id'});
    final fontId = _host.requireString(params, 'font_id');
    await _host.fontNotifier.ensureLoaded();
    _host.checkAlive(token);
    final target = _host.fontState.customFonts
        .where((f) => f.id == fontId)
        .firstOrNull;
    if (target == null) {
      throw NaiAgentToolError(
        'font_missing',
        'Custom font not found: $fontId',
      );
    }
    final ok = await _host.fontNotifier.deleteCustomFont(target);
    _host.checkAlive(token);
    if (!ok) {
      throw NaiAgentToolError(
        'font_missing',
        'Failed to delete custom font: $fontId',
      );
    }
    return naiAgentTextResult({'ok': true, 'deleted_font_id': fontId});
  }

  Future<Map<String, dynamic>> _saveTextPreset(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {'action', 'preset'});
    final raw = params['preset'];
    if (raw is! Map) {
      throw const NaiAgentToolError(
        'invalid_comic_args',
        'preset must be an object',
      );
    }
    await _host.fontNotifier.ensureLoaded();
    _host.checkAlive(token);
    final parsed = ComicTextStylePreset.fromJson(
      Map<String, dynamic>.from(raw),
      isBuiltinOverride: false,
    );
    final saved = await _host.fontNotifier.saveCustomPreset(parsed);
    _host.checkAlive(token);
    return naiAgentTextResult({'ok': true, 'preset': saved.toJson()});
  }

  Future<Map<String, dynamic>> _deleteTextPreset(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {'action', 'preset_id'});
    final presetId = _host.requireString(params, 'preset_id');
    await _host.fontNotifier.ensureLoaded();
    _host.checkAlive(token);
    final ok = await _host.fontNotifier.deleteCustomPreset(presetId);
    _host.checkAlive(token);
    if (!ok) {
      throw NaiAgentToolError(
        'preset_missing',
        'Custom text preset not found (built-in presets cannot be deleted): $presetId',
      );
    }
    return naiAgentTextResult({'ok': true, 'deleted_preset_id': presetId});
  }

  Future<Map<String, dynamic>> _importSticker(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {
      'action',
      'path',
      'image_id',
      'category_folder',
      'name',
    });
    final relPath = _host.optionalString(params, 'path');
    final imageId = _host.optionalString(params, 'image_id');
    if ((relPath == null) == (imageId == null)) {
      throw const NaiAgentToolError(
        'invalid_comic_args',
        'Provide either path or image_id for import_sticker',
      );
    }
    await _host.stickerNotifier.ensureLoaded();
    _host.checkAlive(token);
    final folder = _host.optionalString(params, 'category_folder');
    final tmpDir = await Directory.systemTemp.createTemp(
      'comic-sticker-import-',
    );
    try {
      String fileName;
      List<int> bytes;
      if (relPath != null) {
        final ext = p.extension(relPath).toLowerCase();
        if (!ComicStickerRepository.supportedExtensions.contains(ext)) {
          throw NaiAgentToolError(
            'sticker_missing',
            'Sticker must be .png, .webp, or .svg (got "$ext")',
          );
        }
        bytes = await _host.files.read(relPath);
        fileName = p.basename(relPath);
      } else {
        final img = await _host.loadImage({'image_id': imageId}, token);
        bytes = img.bytes;
        final ext = _host.detectImageExtension(img.bytes);
        final stem = _host.optionalString(params, 'name', maxLength: 80) ??
            'sticker_${DateTime.now().millisecondsSinceEpoch}';
        fileName = _host.sanitizeExportName(stem, 'sticker.$ext', '.$ext');
      }
      _host.checkAlive(token);
      final tmpFile = File(p.join(tmpDir.path, fileName));
      await tmpFile.writeAsBytes(bytes, flush: true);
      final imported = await _host.stickerNotifier.importStickerFile(
        tmpFile.path,
        categoryFolder: folder,
      );
      _host.checkAlive(token);
      if (imported == null) {
        throw const NaiAgentToolError(
          'sticker_missing',
          'Failed to import custom sticker file',
        );
      }
      return naiAgentTextResult({
        'ok': true,
        'sticker': _serializeSticker(imported, _host.stickerState.favoriteIds),
      });
    } finally {
      if (await tmpDir.exists()) {
        await tmpDir.delete(recursive: true);
      }
    }
  }

  Future<Map<String, dynamic>> _deleteCustomSticker(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {'action', 'sticker_id'});
    final id = _host.requireString(params, 'sticker_id');
    await _host.stickerNotifier.ensureLoaded();
    _host.checkAlive(token);
    final target = _host.stickerState.customItems
        .where((s) => s.id == id)
        .firstOrNull;
    if (target == null) {
      throw NaiAgentToolError(
        'sticker_missing',
        'Custom sticker not found (built-in stickers cannot be deleted): $id',
      );
    }
    final ok = await _host.stickerNotifier.deleteCustomSticker(target);
    _host.checkAlive(token);
    if (!ok) {
      throw NaiAgentToolError(
        'sticker_missing',
        'Failed to delete custom sticker: $id',
      );
    }
    return naiAgentTextResult({'ok': true, 'deleted_sticker_id': id});
  }

  Future<Map<String, dynamic>> _toggleStickerFavorite(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    _host.assertAllowedKeys(params, {'action', 'sticker_id'});
    final id = _host.requireString(params, 'sticker_id');
    await _host.stickerNotifier.ensureLoaded();
    _host.checkAlive(token);
    if (_host.stickerState.findById(id) == null) {
      throw NaiAgentToolError('sticker_missing', 'Sticker not found: $id');
    }
    await _host.stickerNotifier.toggleFavorite(id);
    _host.checkAlive(token);
    return naiAgentTextResult({
      'ok': true,
      'sticker_id': id,
      'favorite': _host.stickerState.isFavorite(id),
    });
  }
}
