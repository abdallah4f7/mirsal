import 'dart:typed_data';

import 'package:chat/models.dart';
import 'package:chat/widgets/media_send.dart';
import 'package:chat/widgets/message_bubble.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

Widget app(Widget home) => MaterialApp(
  locale: const Locale('ar'),
  supportedLocales: const [Locale('ar'), Locale('en')],
  localizationsDelegates: const [
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  home: home,
);

void main() {
  final msg = Message(
    id: 'm',
    conversationId: 'c',
    senderId: 'them',
    type: 'text',
    content: 'هلا',
    meta: const {},
    createdAt: DateTime.now(),
  );

  Future<List<String>> pump(WidgetTester t, {required bool selecting}) async {
    final taps = <String>[];
    await t.pumpWidget(
      app(
        Scaffold(
          body: ListView(
            children: [
              MessageBubble(
                message: msg,
                mine: false,
                onReply: (_) {},
                onReact: (_) {},
                onEdit: (_) {},
                onDelete: (_) {},
                onSelect: () => taps.add('select'),
                selecting: selecting,
              ),
            ],
          ),
        ),
      ),
    );
    return taps;
  }

  testWidgets('a tap beside a message selects it, a tap on it does not', (t) async {
    final taps = await pump(t, selecting: false);
    await t.tap(find.text('هلا'));
    await t.pump(const Duration(milliseconds: 500));
    expect(taps, isEmpty);
    // The bubble sits on the right in Arabic; the far left of its row is empty.
    final row = t.getRect(find.byType(MessageBubble));
    await t.tapAt(Offset(row.left + 10, row.center.dy));
    await t.pump(const Duration(milliseconds: 500));
    expect(taps, ['select']);
  });

  testWidgets('while selecting, a tap on the message toggles it', (t) async {
    final taps = await pump(t, selecting: true);
    await t.tap(find.text('هلا'));
    await t.pump(const Duration(milliseconds: 500));
    expect(taps, ['select']);
  });

  testWidgets('picked photos wait over the typing box, each with a ✕', (t) async {
    final files = [
      for (final n in ['a.jpg', 'b.mp4', 'c.jpg']) XFile.fromData(Uint8List(0), name: n, path: n),
    ];
    var added = 0;
    await t.pumpWidget(
      app(
        Scaffold(
          body: StatefulBuilder(
            builder: (c, set) =>
                AttachTray(files: files, onRemove: (i) => set(() => files.removeAt(i)), onAdd: () => added++),
          ),
        ),
      ),
    );
    expect(find.byType(MediaThumb), findsNWidgets(3));
    await t.tap(find.byIcon(Icons.close_rounded).first);
    await t.pump();
    expect(files.map((f) => f.name), ['b.mp4', 'c.jpg']);
    expect(find.byType(MediaThumb), findsNWidgets(2));
    await t.tap(find.byIcon(Icons.add_photo_alternate_outlined));
    expect(added, 1);
    expect(isVideoFile(files.first), isTrue);
  });

  test('photos sent together become one album; others stay apart', () {
    var n = 0;
    Message m(String type, {String from = 'me', String? album}) => Message(
      id: '${n++}',
      conversationId: 'c',
      senderId: from,
      type: type,
      content: null,
      mediaUrl: 'u',
      meta: {'album': ?album},
      createdAt: DateTime(2026),
    );
    // Newest first, as the chat list has them.
    final items = albums([
      m('text'),
      m('image', album: 'x'),
      m('video', album: 'x'),
      m('image', album: 'x'),
      m('image', album: 'y'),
      m('image', from: 'them', album: 'y'),
      m('image'),
      m('image'),
    ]);
    expect(items.map((g) => g.length), [1, 3, 1, 1, 1, 1]);
  });
}
