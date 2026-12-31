import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';

import '../l10n.dart';
import '../widgets/common.dart';
import '../widgets/media_send.dart';

/// Photos come out as JPEG no bigger than 1920, like the system picker gave;
/// videos as they are.
Future<List<XFile>> filesOf(List<AssetEntity> picked) async {
  final dir = await getTemporaryDirectory();
  final out = <XFile>[];
  for (final a in picked) {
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
  return out;
}

/// What the attach panel ended with: photos and videos picked, or one of its
/// buttons ('camera', 'gallery', 'recordVideo', 'file', 'poll').
typedef AttachPick = ({List<XFile> files, String? action});

/// The attach panel under the chat: the camera first, then the newest photos
/// and videos (tap to pick, numbered), and the other choices in a bar below.
Future<AttachPick?> showAttachSheet(BuildContext context, {required int most, required bool poll}) =>
    showModalBottomSheet<AttachPick>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _AttachSheet(most: most, poll: poll),
    );

class _AttachSheet extends StatefulWidget {
  const _AttachSheet({required this.most, required this.poll});

  final int most;
  final bool poll;

  @override
  State<_AttachSheet> createState() => _AttachSheetState();
}

class _AttachSheetState extends State<_AttachSheet> {
  final List<AssetEntity> _picked = [];
  bool _busy = false;

  Future<void> _add() async {
    setState(() => _busy = true);
    try {
      final files = await filesOf(_picked);
      if (mounted) Navigator.pop<AttachPick>(context, (files: files, action: null));
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showError(context, e);
      }
    }
  }

  void _choose(String action) => Navigator.pop<AttachPick>(context, (files: const [], action: action));

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final scheme = Theme.of(context).colorScheme;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: .55,
      minChildSize: .3,
      maxChildSize: 1,
      builder: (context, scroll) => Stack(
        children: [
          GalleryGrid(
            controller: scroll,
            cols: 3,
            picked: _picked,
            most: widget.most,
            onChanged: () => setState(() {}),
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 96),
            first: InkWell(
              onTap: () => _choose('camera'),
              child: ColoredBox(
                color: scheme.surfaceContainerHighest,
                child: Icon(Icons.photo_camera_outlined, size: 40, color: scheme.onSurfaceVariant),
              ),
            ),
          ),
          PositionedDirectional(
            start: 16,
            end: 16,
            bottom: 16,
            child: _picked.isNotEmpty
                ? FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                    onPressed: _busy ? null : _add,
                    icon: _busy
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.add_photo_alternate_outlined),
                    label: Text(l.t('addN').replaceAll('{n}', '${_picked.length}')),
                  )
                : Material(
                    elevation: 6,
                    color: scheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(28),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          _BarButton(
                            icon: Icons.photo_library_outlined,
                            label: l.t('gallery'),
                            onTap: () => _choose('gallery'),
                          ),
                          _BarButton(
                            icon: Icons.videocam_outlined,
                            label: l.t('recordVideo'),
                            onTap: () => _choose('recordVideo'),
                          ),
                          if (widget.poll)
                            _BarButton(icon: Icons.poll_outlined, label: l.t('poll'), onTap: () => _choose('poll')),
                          _BarButton(icon: Icons.attach_file, label: l.t('file'), onTap: () => _choose('file')),
                        ],
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _BarButton extends StatelessWidget {
  const _BarButton({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(20),
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 26),
          const SizedBox(height: 4),
          Text(label, style: const TextStyle(fontSize: 12), maxLines: 1),
        ],
      ),
    ),
  );
}

/// All the phone's photos and videos, full screen, with the date handle.
class GalleryPage extends StatefulWidget {
  const GalleryPage({super.key, this.most = mostAttached});

  final int most;

  @override
  State<GalleryPage> createState() => _GalleryPageState();
}

class _GalleryPageState extends State<GalleryPage> {
  final List<AssetEntity> _picked = [];
  final _scroll = ScrollController();
  bool _busy = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _done() async {
    setState(() => _busy = true);
    try {
      final out = await filesOf(_picked);
      if (mounted) Navigator.pop(context, out);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showError(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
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
      body: GalleryGrid(
        controller: _scroll,
        cols: 4,
        picked: _picked,
        most: widget.most,
        onChanged: () => setState(() {}),
      ),
    );
  }
}

/// The photos and videos themselves, newest first, in a grid that loads as it
/// scrolls. [first] is an extra tile before them (the camera, in the panel).
/// A handle at the side says which day you're at while you drag it.
class GalleryGrid extends StatefulWidget {
  const GalleryGrid({
    super.key,
    required this.controller,
    required this.cols,
    required this.picked,
    required this.most,
    required this.onChanged,
    this.first,
    this.padding = EdgeInsets.zero,
  });

  final ScrollController controller;
  final int cols;
  final List<AssetEntity> picked;
  final int most;
  final VoidCallback onChanged;
  final Widget? first;
  final EdgeInsets padding;

  @override
  State<GalleryGrid> createState() => _GalleryGridState();
}

class _GalleryGridState extends State<GalleryGrid> {
  static const _page = 120;

  bool? _allowed;
  AssetPathEntity? _all;
  int _total = 0;
  final Map<int, List<AssetEntity>> _pages = {};
  final Set<int> _loading = {};
  final Map<String, Future<dynamic>> _thumbs = {};
  bool _dragging = false;

  ScrollController get _scroll => widget.controller;
  int get _extra => widget.first == null ? 0 : 1;

  @override
  void initState() {
    super.initState();
    _open();
    _scroll.addListener(_moved);
  }

  @override
  void dispose() {
    _scroll.removeListener(_moved);
    super.dispose();
  }

  void _moved() {
    if (mounted) setState(() {});
  }

  Future<void> _open() async {
    final state = await PhotoManager.requestPermissionExtend();
    if (!state.hasAccess) {
      if (mounted) setState(() => _allowed = false);
      return;
    }
    // Newest first, whatever the phone's own order.
    final paths = await PhotoManager.getAssetPathList(
      type: RequestType.common,
      onlyAll: true,
      filterOption: FilterOptionGroup(orders: [const OrderOption(type: OrderOptionType.createDate, asc: false)]),
    );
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
    if (!widget.picked.remove(a) && widget.picked.length < widget.most) widget.picked.add(a);
    widget.onChanged();
  }

  DateTime? _dayAt(double tile) {
    if (!_scroll.hasClients || _total == 0) return null;
    final index = ((_scroll.offset / tile).floor() * widget.cols - _extra).clamp(0, _total - 1);
    return _at(index)?.createDateTime;
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final scheme = Theme.of(context).colorScheme;
    switch (_allowed) {
      case null:
        return ListView(
          controller: _scroll,
          children: const [SizedBox(height: 160, child: Center(child: CircularProgressIndicator()))],
        );
      case false:
        return ListView(
          controller: _scroll,
          padding: const EdgeInsets.all(24),
          children: [
            Icon(Icons.photo_library_outlined, size: 56, color: scheme.primary),
            const SizedBox(height: 12),
            Text(l.t('photosDenied'), textAlign: TextAlign.center),
            const SizedBox(height: 16),
            Center(
              child: FilledButton(
                onPressed: () async {
                  await PhotoManager.openSetting();
                  _open();
                },
                child: Text(l.t('openSettings')),
              ),
            ),
          ],
        );
      case true:
        break;
    }
    return LayoutBuilder(
      builder: (context, box) {
        final tile = (box.maxWidth - widget.padding.horizontal) / widget.cols;
        final rows = ((_total + _extra) / widget.cols).ceil();
        final height = rows * tile + widget.padding.vertical;
        final travel = (height - box.maxHeight).clamp(1.0, double.infinity);
        final offset = _scroll.hasClients ? _scroll.offset : 0.0;
        final fraction = (offset / travel).clamp(0.0, 1.0);
        final handleTop = fraction * (box.maxHeight - 48 - widget.padding.bottom);
        final day = _dragging ? _dayAt(tile) : null;
        void dragTo(double y) {
          final f = (y / (box.maxHeight - 48 - widget.padding.bottom)).clamp(0.0, 1.0);
          _scroll.jumpTo(f * travel);
        }

        return Stack(
          children: [
            GridView.builder(
              controller: _scroll,
              padding: widget.padding,
              itemCount: _total + _extra,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: widget.cols,
                mainAxisSpacing: 2,
                crossAxisSpacing: 2,
              ),
              itemBuilder: (context, i) {
                if (i < _extra) return widget.first!;
                final a = _at(i - _extra);
                if (a == null) return ColoredBox(color: scheme.surfaceContainerHighest);
                final n = widget.picked.indexOf(a);
                return GestureDetector(
                  onTap: () => _toggle(a),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      FutureBuilder(
                        future: _thumbs[a.id] ??= a.thumbnailDataWithSize(const ThumbnailSize.square(240), quality: 85),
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
                                  style: TextStyle(color: scheme.onPrimary, fontSize: 12, fontWeight: FontWeight.w700),
                                )
                              : null,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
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
    );
  }
}
