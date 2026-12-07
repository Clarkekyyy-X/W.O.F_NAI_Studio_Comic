import 'package:collection/collection.dart';

import 'comic_enums.dart';

const _catalogEq = DeepCollectionEquality();

/// 用户自定义分镜模板分类（与 10 大内置分类平级展示与管理）。
class ComicCustomCategory {
  const ComicCustomCategory({
    required this.id,
    required this.name,
    this.order = 0,
  });

  final String id;
  final String name;
  final int order;

  ComicCustomCategory copyWith({String? id, String? name, int? order}) {
    return ComicCustomCategory(
      id: id ?? this.id,
      name: name ?? this.name,
      order: order ?? this.order,
    );
  }

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'order': order};

  factory ComicCustomCategory.fromJson(Map<String, dynamic> json) {
    return ComicCustomCategory(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '自定义分类',
      order: (json['order'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ComicCustomCategory &&
          id == other.id &&
          name == other.name &&
          order == other.order);

  @override
  int get hashCode => Object.hash(id, name, order);
}

/// 模板管理中心覆盖配置（持久化于 `user-data/comic_templates/overrides.json`）。
///
/// 对内置 160+ 套默认模板与用户自定义模板**统一生效**：支持跨分类移动、分类内拖拽排序、
/// 收藏、隐藏、重命名以及新建用户自定义分类。
class ComicTemplateOverrides {
  static const String formatId = 'wof-comic-template-overrides';
  static const int schemaVersion = 1;
  static const ComicTemplateOverrides empty = ComicTemplateOverrides();

  const ComicTemplateOverrides({
    this.customCategories = const [],
    this.categoryOverrides = const {},
    this.orderByCategory = const {},
    this.favoriteIds = const {},
    this.hiddenIds = const {},
    this.nameOverrides = const {},
  });

  /// 用户新建的自定义分类列表。
  final List<ComicCustomCategory> customCategories;

  /// `templateId -> categoryId`：覆盖内置或自定义模板的所属分类。
  final Map<String, String> categoryOverrides;

  /// `categoryId -> List<templateId>`：覆盖指定分类内的显示顺序。
  final Map<String, List<String>> orderByCategory;

  /// 收藏模板 ID 集合。
  final Set<String> favoriteIds;

  /// 隐藏模板 ID 集合（右侧常用模板栏不显示，模板管理中心可随时恢复）。
  final Set<String> hiddenIds;

  /// `templateId -> 自定义名称`：重命名内置或自定义模板的展示名称。
  final Map<String, String> nameOverrides;

  bool get isEmpty =>
      customCategories.isEmpty &&
      categoryOverrides.isEmpty &&
      orderByCategory.isEmpty &&
      favoriteIds.isEmpty &&
      hiddenIds.isEmpty &&
      nameOverrides.isEmpty;

  ComicTemplateOverrides copyWith({
    List<ComicCustomCategory>? customCategories,
    Map<String, String>? categoryOverrides,
    Map<String, List<String>>? orderByCategory,
    Set<String>? favoriteIds,
    Set<String>? hiddenIds,
    Map<String, String>? nameOverrides,
  }) {
    return ComicTemplateOverrides(
      customCategories: customCategories ?? this.customCategories,
      categoryOverrides: categoryOverrides ?? this.categoryOverrides,
      orderByCategory: orderByCategory ?? this.orderByCategory,
      favoriteIds: favoriteIds ?? this.favoriteIds,
      hiddenIds: hiddenIds ?? this.hiddenIds,
      nameOverrides: nameOverrides ?? this.nameOverrides,
    );
  }

  Map<String, dynamic> toJson() => {
    'format': formatId,
    'schemaVersion': schemaVersion,
    'customCategories': customCategories.map((c) => c.toJson()).toList(),
    'categoryOverrides': categoryOverrides,
    'orderByCategory': orderByCategory,
    'favoriteIds': favoriteIds.toList(),
    'hiddenIds': hiddenIds.toList(),
    'nameOverrides': nameOverrides,
  };

  factory ComicTemplateOverrides.fromJson(Map<String, dynamic> json) {
    final rawCustomCats = (json['customCategories'] as List? ?? const [])
        .whereType<Map>()
        .map((m) => ComicCustomCategory.fromJson(Map<String, dynamic>.from(m)))
        .where((c) => c.id.isNotEmpty)
        .toList()
      ..sort((a, b) => a.order.compareTo(b.order));

    final rawCatOverrides = <String, String>{};
    if (json['categoryOverrides'] is Map) {
      (json['categoryOverrides'] as Map).forEach((k, v) {
        if (k is String && v is String && k.isNotEmpty && v.isNotEmpty) {
          rawCatOverrides[k] = v;
        }
      });
    }

    final rawOrderByCat = <String, List<String>>{};
    if (json['orderByCategory'] is Map) {
      (json['orderByCategory'] as Map).forEach((k, v) {
        if (k is String && k.isNotEmpty && v is List) {
          rawOrderByCat[k] = v
              .whereType<String>()
              .where((id) => id.isNotEmpty)
              .toList();
        }
      });
    }

    final rawFavs = (json['favoriteIds'] as List? ?? const [])
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toSet();

    final rawHidden = (json['hiddenIds'] as List? ?? const [])
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toSet();

    final rawNames = <String, String>{};
    if (json['nameOverrides'] is Map) {
      (json['nameOverrides'] as Map).forEach((k, v) {
        if (k is String && v is String && k.isNotEmpty && v.trim().isNotEmpty) {
          rawNames[k] = v.trim();
        }
      });
    }

    return ComicTemplateOverrides(
      customCategories: rawCustomCats,
      categoryOverrides: rawCatOverrides,
      orderByCategory: rawOrderByCat,
      favoriteIds: rawFavs,
      hiddenIds: rawHidden,
      nameOverrides: rawNames,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ComicTemplateOverrides &&
          _catalogEq.equals(customCategories, other.customCategories) &&
          _catalogEq.equals(categoryOverrides, other.categoryOverrides) &&
          _catalogEq.equals(orderByCategory, other.orderByCategory) &&
          _catalogEq.equals(favoriteIds, other.favoriteIds) &&
          _catalogEq.equals(hiddenIds, other.hiddenIds) &&
          _catalogEq.equals(nameOverrides, other.nameOverrides));

  @override
  int get hashCode => Object.hash(
    _catalogEq.hash(customCategories),
    _catalogEq.hash(categoryOverrides),
    _catalogEq.hash(orderByCategory),
    _catalogEq.hash(favoriteIds),
    _catalogEq.hash(hiddenIds),
    _catalogEq.hash(nameOverrides),
  );
}

/// 聚合后的模板分类展示描述符（统一内置分类与用户自定义分类，供侧边栏与管理中心直接消费）。
class ComicResolvedTemplateCategory {
  const ComicResolvedTemplateCategory({
    required this.id,
    required this.labelZh,
    required this.labelEn,
    this.isCustomCategory = false,
    this.builtinCategory,
    this.order = 0,
  });

  final String id;
  final String labelZh;
  final String labelEn;

  /// 是否为用户新建的自定义分类（非内置 10+1 分类）。
  final bool isCustomCategory;
  final ComicTemplateCategory? builtinCategory;
  final int order;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ComicResolvedTemplateCategory &&
          id == other.id &&
          labelZh == other.labelZh &&
          labelEn == other.labelEn &&
          isCustomCategory == other.isCustomCategory &&
          builtinCategory == other.builtinCategory &&
          order == other.order);

  @override
  int get hashCode =>
      Object.hash(id, labelZh, labelEn, isCustomCategory, builtinCategory, order);
}

/// 使用模板替换已有页面分镜后的迁移统计结果。
class ComicTemplateReplaceResult {
  const ComicTemplateReplaceResult({
    required this.pageId,
    required this.migratedCount,
    required this.overflowOverlayCount,
    required this.newPanelCount,
  });

  final String pageId;

  /// 按阅读顺序 1:1 迁移至新模板格的旧分镜数。
  final int migratedCount;

  /// 因原页分镜数多于新模板格数，自动保留并转为 `overlay` 叠格的分镜数。
  final int overflowOverlayCount;

  /// 新模板本身创建的分镜总数。
  final int newPanelCount;
}
