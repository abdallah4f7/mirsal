import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../l10n.dart';

bool isVideoFile(XFile x) =>
    (x.mimeType ?? '').startsWith('video/') ||
    RegExp(r'\.(mp4|mov|m4v|webm|mkv|3gp|avi)$', caseSensitive: false).hasMatch(x.name);

/// Most photos and videos waiting to go at once.
const mostAttached = 30;

/// Photos and videos picked to go with the next message, in a row over the typing
/// box: take one out with its ✕, add more with +. They go when Send is pressed,
/// with what's typed as their words.
class AttachTray extends StatelessWidget {
  const AttachTray({super.key, required this.files, required this.onRemove, required this.onAdd});

  final List<XFile> files;
  final void Function(int) onRemove;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l = L.of(context);
    return SizedBox(
      height: 92,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(10, 12, 10, 2),
        itemCount: files.length + (files.length < mostAttached ? 1 : 0),
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          if (i == files.length) {
            return Tooltip(
              message: l.t('gallery'),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: onAdd,
                child: Container(
                  width: 74,
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(Icons.add_photo_alternate_outlined, size: 30, color: scheme.primary),
                ),
              ),
            );
          }
          return SizedBox(
            key: ValueKey(files[i].path),
            width: 74,
            child: Stack(
              clipBehavior: Clip.none,
              fit: StackFit.expand,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: MediaThumb(key: ValueKey(files[i].path), file: files[i]),
                ),
                PositionedDirectional(
                  top: -6,
                  end: -6,
                  child: Material(
                    color: scheme.inverseSurface,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => onRemove(i),
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: Icon(Icons.close_rounded, size: 16, color: scheme.onInverseSurface),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class MediaThumb extends StatefulWidget {
  const MediaThumb({super.key, required this.file});

  final XFile file;

  @override
  State<MediaThumb> createState() => _MediaThumbState();
}

class _MediaThumbState extends State<MediaThumb> {
  // Read once, not on every keystroke in the typing box.
  late final _bytes = isVideoFile(widget.file) ? null : widget.file.readAsBytes();

  @override
  Widget build(BuildContext context) {
    if (_bytes == null) {
      return Container(
        color: Colors.black87,
        alignment: Alignment.center,
        child: const Icon(Icons.play_circle_outline, color: Colors.white, size: 32),
      );
    }
    return FutureBuilder(
      future: _bytes,
      builder: (context, snap) => snap.hasData
          ? Image.memory(snap.data!, fit: BoxFit.cover, cacheWidth: 220)
          : ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHighest),
    );
  }
}
