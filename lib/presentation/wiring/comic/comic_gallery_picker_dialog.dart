import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/utils/nai_resolution_adapter.dart';
import '../../providers/local_gallery_provider.dart';
import '../../ui/gen/gen_parts.dart';
import '../../ui/kit/ui_colors.dart';
import '../../ui/kit/ui_glyph.dart';
import '../../ui/kit/ui_text.dart';

/// 从 WOF 本地画廊挑选的图片字节与尺寸结果。
class ComicPickedGalleryImage {
  const ComicPickedGalleryImage({
    required this.filePath,
    required this.bytes,
    required this.width,
    required this.height,
  });

  final String filePath;
  final Uint8List bytes;
  final int width;
  final int height;
}

/// 漫画工作台专用的 WOF 本地画廊选图弹窗（只读浏览，不改主画廊筛选状态）。
class ComicGalleryPickerDialog extends ConsumerStatefulWidget {
  const ComicGalleryPickerDialog({super.key});

  static Future<ComicPickedGalleryImage?> show(BuildContext context) {
    return showDialog<ComicPickedGalleryImage>(
      context: context,
      builder: (_) => const Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: EdgeInsets.all(24),
        child: ComicGalleryPickerDialog(),
      ),
    );
  }

  @override
  ConsumerState<ComicGalleryPickerDialog> createState() =>
      _ComicGalleryPickerDialogState();
}

class _ComicGalleryPickerDialogState
    extends ConsumerState<ComicGalleryPickerDialog> {
  final _searchCtrl = TextEditingController();
  String _query = '';
  bool _loadingFile = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final state = ref.read(localGalleryNotifierProvider);
      if (!state.isInitialized && !state.isLoading) {
        unawaited(ref.read(localGalleryNotifierProvider.notifier).initialize());
      }
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickPath(String path, int? knownW, int? knownH) async {
    if (_loadingFile) return;
    setState(() => _loadingFile = true);
    try {
      final file = File(path);
      if (!await file.exists()) return;
      final bytes = await file.readAsBytes();
      final dims = NaiResolutionAdapter.readImageSize(bytes);
      final w = dims?.$1 ?? knownW ?? 1024;
      final h = dims?.$2 ?? knownH ?? 1024;
      if (!mounted) return;
      Navigator.of(context).pop(
        ComicPickedGalleryImage(
          filePath: path,
          bytes: bytes,
          width: w,
          height: h,
        ),
      );
    } finally {
      if (mounted) setState(() => _loadingFile = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final gallery = ref.watch(localGalleryNotifierProvider);
    final q = _query.trim().toLowerCase();
    final entries = q.isEmpty
        ? gallery.timeline.entries
        : gallery.timeline.entries
              .where((e) => p.basename(e.path).toLowerCase().contains(q))
              .toList(growable: false);

    return Container(
      width: 820,
      height: 580,
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.line),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.28),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 标题栏
          Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: c.line)),
            ),
            child: Row(
              children: [
                Text(
                  '从 WOF 本地画廊选图',
                  style: UiText.sans(13.5, weight: FontWeight.w700, color: c.ink),
                ),
                const SizedBox(width: 8),
                Text(
                  '${entries.length} 张',
                  style: UiText.sans(12, color: c.muted),
                ),
                const Spacer(),
                SizedBox(
                  width: 220,
                  height: 28,
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _query = v),
                    style: UiText.sans(12, color: c.ink),
                    decoration: InputDecoration(
                      hintText: '按文件名筛选…',
                      hintStyle: UiText.sans(12, color: c.muted),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      filled: true,
                      fillColor: c.control,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(6),
                        borderSide: BorderSide(color: c.line),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(6),
                        borderSide: BorderSide(color: c.line),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(6),
                        borderSide: BorderSide(color: c.accent),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                GenIb(
                  glyph: UiGlyphs.close,
                  size: 28,
                  tooltip: '关闭',
                  onTap: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          // 图片网格
          Expanded(
            child: gallery.isLoading && entries.isEmpty
                ? Center(
                    child: Text(
                      '正在扫描本地画廊…',
                      style: UiText.sans(13, color: c.muted),
                    ),
                  )
                : entries.isEmpty
                ? Center(
                    child: Text(
                      q.isEmpty ? '本地画廊暂无图片' : '未找到匹配的图片',
                      style: UiText.sans(13, color: c.muted),
                    ),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.all(12),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 156,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          childAspectRatio: 0.85,
                        ),
                    itemCount: entries.length,
                    itemBuilder: (context, index) {
                      final item = entries[index];
                      return _GalleryPickTile(
                        path: item.path,
                        width: item.width,
                        height: item.height,
                        onTap: () => _pickPath(item.path, item.width, item.height),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _GalleryPickTile extends StatefulWidget {
  const _GalleryPickTile({
    required this.path,
    required this.width,
    required this.height,
    required this.onTap,
  });

  final String path;
  final int? width;
  final int? height;
  final VoidCallback onTap;

  @override
  State<_GalleryPickTile> createState() => _GalleryPickTileState();
}

class _GalleryPickTileState extends State<_GalleryPickTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: c.control,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: _hover ? c.accent : c.line,
              width: _hover ? 1.5 : 1.0,
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image(
                image: ResizeImage(
                  FileImage(File(widget.path)),
                  width: 300,
                  policy: ResizeImagePolicy.fit,
                ),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Center(
                  child: Icon(
                    Icons.broken_image_outlined,
                    size: 20,
                    color: c.muted,
                  ),
                ),
              ),
              if (widget.width != null && widget.height != null)
                Positioned(
                  left: 4,
                  bottom: 4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.62),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      '${widget.width}×${widget.height}',
                      style: UiText.mono(10, color: Colors.white),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
