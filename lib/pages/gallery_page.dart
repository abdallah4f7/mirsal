import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';

import '../l10n.dart';
import '../widgets/common.dart';
import '../widgets/media_send.dart';

/// The phone's own photos and videos, inside Mirsal: newest first, tap to pick,
/// and a handle at the side that says which day you're at while you drag it.
/// Gives back the picked ones, ready to go like the system picker's.
class GalleryPage extends StatefulWidget {
  const GalleryPage({super.key, this.most = mostAttached});

  final int most;

  @override
  State<GalleryPage> createState() => _GalleryPageState();
}

class _GalleryPageState extends State<GalleryPage> {
  static const _cols = 4;
  static const _page = 120;

  bool? _allowed;
  AssetPathEntity? _all;
  int _total = 0;
  final Map<int, List<AssetEntity>> _pages = {};
  final Set<int> _loading = {};
  final List<AssetEntity> _picked = [];
  final _scroll = ScrollController();
  final Map<String, Future<dynamic>> _thumbs = {};
  bool _dragging = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _open();
    _scroll.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    final state = await PhotoManager.requestPermissionExtend();
    if (!state.hasAccess) {
      if (mounted) setState(() => _allowed = false);
      return;
    }
    final paths = await PhotoManager.getAssetPathList(type: RequestType.common, onlyAll: true);
    final all = paths.isEmpty ? null : paths.first;
    final total = all == null ? 0 : await all.assetCountAsync;
    if (!mounted) return;
    setState(() {
      _allowed = true;
      _all = all;
      _total = total;
    });
  }

  AssetEntity? _at(int index) {
    final page = index ~/ _page;
    final list = _pages[page];
    if (list == null) {
      _load(page);
      return null;
    }
    final i = index % _page;
    return i < list.length ? list[i] : null;
  }

  Future<void> _load(int page) async {
    final all = _all;
    if (all == null || _loading.contains(page)) return;
    _loading.add(page);
    try {
      final list = await all.getAssetListPaged(page: page, size: _page);
      if (mounted) setState(() => _pages[page] = list);
    } finally {
      _loading.remove(page);
    }
  }

  void _toggle(AssetEntity a) {
    setState(() {
      if (!_picked.remove(a) && _picked.length < widget.most) _picked.add(a);
    });
  }

  /// Photos come out as JPEG no bigger than 1920, like the system picker gave.
  Future<void> _done() async {
    setState(() => _busy = true);
    try {
      final dir = await getTemporaryDirectory();
      final out = <XFile>[];
      for (final a in _picked) {
        if (a.type == AssetType.video) {
          final f = await a.originFile;
          if (f != null) out.add(XFile(f.path, mimeType: a.mimeType ?? 'video/mp4'));
        } else {
          final bytes = await a.thumbnailDataWithSize(const ThumbnailSize(1920, 1920), quality: 80);
          if (bytes == null) continue;
          final f = File('${dir.path}/pick_${a.id.replaceAll(RegExp(r'[^\w]'), '_')}.jpg');
          await f.writeAsBytes(bytes);
          out.add(XFile(f.path, mimeType: 'image/jpeg'));
        }
      }
      if (mounted) Navigator.pop(context, out);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showError(context, e);
      }
    }
  }

  /// The day of the photos at the top of the screen now.
  DateTime? _dayAtTop(double tile) {
    if (!_scroll.hasClients || _total == 0) return null;
    final index = ((_scroll.offset / tile).floor() * _cols).clamp(0, _total - 1);
    return _at(index)?.createDateTime;
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.t('gallery')),
        actions: [
          if (_picked.isNotEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: FilledButton(
                onPressed: _busy ? null : _done,
                child: _busy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(l.t('addN').replaceAll('{n}', '${_picked.length}')),
              ),
            ),
        ],
      ),
      body: switch (_allowed) {
        null => const Center(child: CircularProgressIndicator()),
        false => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.photo_library_outlined, size: 56, color: scheme.primary),
                const SizedBox(height: 12),
                Text(l.t('photosDenied'), textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () async {
                    await PhotoManager.openSetting();
                    _open();
                  },
                  child: Text(l.t('openSettings')),
                ),
              ],
            ),
          ),
        ),
        true => LayoutBuilder(
          builder: (context, box) {
            final tile = box.maxWidth / _cols;
            final rows = (_total / _cols).ceil();
            final height = rows * tile;
            final travel = (height - box.maxHeight).clamp(1.0, double.infinity);
            final fraction = _scroll.hasClients ? (_scroll.offset / travel).clamp(0.0, 1.0) : 0.0;
            final handleTop = fraction * (box.maxHeight - 48);
            final day = _dragging ? _dayAtTop(tile) : null;
            void dragTo(double y) {
              final f = (y / (box.maxHeight - 48)).clamp(0.0, 1.0);
              _scroll.jumpTo(f * travel);
            }

            return Stack(
              children: [
                GridView.builder(
                  controller: _scroll,
                  itemCount: _total,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: _cols,
                    mainAxisSpacing: 2,
                    crossAxisSpacing: 2,
                  ),
                  itemBuilder: (context, i) {
                    final a = _at(i);
                    if (a == null) return ColoredBox(color: scheme.surfaceContainerHighest);
                    final n = _picked.indexOf(a);
                    return GestureDetector(
                      onTap: () => _toggle(a),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          FutureBuilder(
                            future: _thumbs[a.id] ??= a.thumbnailDataWithSize(
                              const ThumbnailSize.square(240),
                              quality: 85,
                            ),
                            builder: (context, snap) => snap.data == null
                                ? ColoredBox(color: scheme.surfaceContainerHighest)
                                : Image.memory(snap.data!, fit: BoxFit.cover, gaplessPlayback: true),
                          ),
                          if (a.type == AssetType.video)
                            PositionedDirectional(
                              start: 4,
                              bottom: 4,
                              child: Text(
                                formatDuration(a.videoDuration),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  shadows: [Shadow(blurRadius: 3)],
                                ),
                              ),
                            ),
                          if (n >= 0) ColoredBox(color: scheme.primary.withValues(alpha: .25)),
                          PositionedDirectional(
                            top: 5,
                            end: 5,
                            child: Container(
                              width: 24,
                              height: 24,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: n >= 0 ? scheme.primary : Colors.black26,
                                border: Border.all(color: Colors.white, width: 2),
                              ),
                              child: n >= 0
                                  ? Text(
                                      '${n + 1}',
                                      style: TextStyle(
                                        color: scheme.onPrimary,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    )
                                  : null,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                // The handle: drag it to move fast, and it says the day.
                if (height > box.maxHeight * 1.5)
                  PositionedDirectional(
                    end: 0,
                    top: handleTop,
                    child: GestureDetector(
                      onVerticalDragStart: (_) => setState(() => _dragging = true),
                      onVerticalDragUpdate: (d) => dragTo(handleTop + d.delta.dy),
                      onVerticalDragEnd: (_) => setState(() => _dragging = false),
                      onVerticalDragCancel: () => setState(() => _dragging = false),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (day != null)
                            Container(
                              margin: const EdgeInsetsDirectional.only(end: 8),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                color: scheme.inverseSurface,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                formatDate(context, day),
                                style: TextStyle(color: scheme.onInverseSurface, fontWeight: FontWeight.w600),
                              ),
                            ),
                          Container(
                            width: 30,
                            height: 48,
                            decoration: BoxDecoration(
                              color: scheme.primaryContainer,
                              borderRadius: const BorderRadiusDirectional.horizontal(start: Radius.circular(24)),
                              boxShadow: const [BoxShadow(blurRadius: 4, color: Colors.black26)],
                            ),
                            child: Icon(Icons.unfold_more, color: scheme.onPrimaryContainer, size: 20),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      },
    );
  }
}
