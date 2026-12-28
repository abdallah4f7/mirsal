import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n.dart';
import '../models.dart';
import '../services/api.dart';
import '../services/emojis.dart';
import '../widgets/common.dart';

/// Search the words in one chat. A picked result goes back to the chat, which
/// scrolls to it.
class ChatSearchPage extends StatefulWidget {
  const ChatSearchPage({super.key, required this.conversationId, required this.people});

  final String conversationId;
  final Map<String, Profile> people;

  @override
  State<ChatSearchPage> createState() => _ChatSearchPageState();
}

class _ChatSearchPageState extends State<ChatSearchPage> {
  final _q = TextEditingController();
  Timer? _wait;
  List<Message>? _found;
  String _searched = '';
  int _asked = 0;

  @override
  void dispose() {
    _wait?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _changed(String text) {
    _wait?.cancel();
    _wait = Timer(const Duration(milliseconds: 350), () => _search(text.trim()));
  }

  Future<void> _search(String text) async {
    if (text.isEmpty) {
      setState(() {
        _found = null;
        _searched = '';
      });
      return;
    }
    final ask = ++_asked;
    try {
      final found = await Api.searchMessages(widget.conversationId, text);
      if (!mounted || ask != _asked) return; // a newer search is on its way
      setState(() {
        _found = found;
        _searched = text;
      });
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final scheme = Theme.of(context).colorScheme;
    final found = _found;
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _q,
          autofocus: true,
          onChanged: _changed,
          textInputAction: TextInputAction.search,
          onSubmitted: (t) => _search(t.trim()),
          decoration: InputDecoration(hintText: l.t('searchHint'), border: InputBorder.none, filled: false),
        ),
      ),
      body: found == null
          ? const SizedBox.shrink()
          : found.isEmpty
          ? Center(
              child: Text(l.t('noResults'), style: TextStyle(color: scheme.onSurfaceVariant)),
            )
          : ListView.separated(
              itemCount: found.length,
              separatorBuilder: (_, _) => const Divider(height: 1, indent: 16, endIndent: 16),
              itemBuilder: (context, i) {
                final m = found[i];
                final who = m.senderId == myId ? l.t('you') : (widget.people[m.senderId]?.displayName ?? '');
                return ListTile(
                  title: Row(
                    children: [
                      Expanded(
                        child: Text(
                          who,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      Text(formatDate(context, m.createdAt, short: true), style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                  subtitle: _Highlighted(text: CustomEmojis.plain(m.content ?? ''), word: _searched),
                  onTap: () => Navigator.pop(context, m),
                );
              },
            ),
    );
  }
}

/// The message's words, with what was searched for in bold color.
class _Highlighted extends StatelessWidget {
  const _Highlighted({required this.text, required this.word});

  final String text;
  final String word;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    final lower = text.toLowerCase();
    final w = word.toLowerCase();
    final spans = <TextSpan>[];
    var at = 0;
    while (w.isNotEmpty) {
      final i = lower.indexOf(w, at);
      if (i < 0) break;
      spans
        ..add(TextSpan(text: text.substring(at, i)))
        ..add(
          TextSpan(
            text: text.substring(i, i + w.length),
            style: TextStyle(color: color, fontWeight: FontWeight.w700),
          ),
        );
      at = i + w.length;
    }
    spans.add(TextSpan(text: text.substring(at)));
    return Text.rich(TextSpan(children: spans), maxLines: 3, overflow: TextOverflow.ellipsis);
  }
}
