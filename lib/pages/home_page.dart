import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n.dart';
import '../models.dart';
import '../services/api.dart';
import '../services/games.dart';
import '../services/incoming_share.dart';
import '../services/presence.dart';
import '../services/updater.dart';
import '../widgets/avatar.dart';
import '../widgets/common.dart';
import 'chat_page.dart';
import 'friends_page.dart';
import 'new_chat_page.dart';
import 'profile_page.dart';
import 'reports_page.dart';
import 'settings_page.dart';
import 'status_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  List<Conversation>? _convs;

  /// My pin, mute and archive choices, by chat.
  Map<String, ChatPrefs> _prefs = {};
  bool _showArchived = false;
  Map<String, Profile> _peers = {};
  Profile? _me;
  int _requests = 0;
  int? _openReports; // null: not a moderator
  int _myStatuses = 0;
  List<StatusGroup> _statuses = [];
  Set<String> _seenStatuses = {};

  /// People in my one-to-one chats who are online now.
  Set<String> _online = {};
  Set<String> _away = {};

  /// What people in my one-to-one chats are playing.
  Map<String, Activity> _games = {};
  RealtimeChannel? _channel;
  Timer? _debounce;
  Timer? _statusTimer;

  @override
  void initState() {
    super.initState();
    _load();
    // Other people's statuses reach no table this page can listen to.
    _statusTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      _loadStatuses();
      _loadOnline();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Updater.check(context);
      IncomingShare.check(); // something shared from another app before signing in
      _showModerationNotice();
    });
    _channel = db
        .channel('home:$myId')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'conversations',
          callback: (_) => _reload(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'conversation_members',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'user_id', value: myId),
          callback: (_) => _reload(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'friendships',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'addressee', value: myId),
          callback: (_) => _reload(),
        )
        .subscribe();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _statusTimer?.cancel();
    if (_channel != null) db.removeChannel(_channel!);
    super.dispose();
  }

  void _reload() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _load);
  }

  Future<void> _load() async {
    try {
      final (rows, peers, me, requests, openReports, prefs) = await (
        db.from('conversations').select().order('last_message_at', ascending: false).then((r) => r),
        Api.dmPeers(),
        Api.profile(myId),
        Api.pendingRequestCount(),
        Api.openReportCount(),
        Api.chatPrefs().catchError((Object _) => <String, ChatPrefs>{}),
      ).wait;
      if (!mounted) return;
      setState(() {
        _convs = rows.where((r) => r['is_status'] != true).map(Conversation.fromMap).toList();
        _peers = peers;
        _me = me;
        _requests = requests;
        _openReports = openReports;
        _prefs = prefs;
      });
      // Whatever made the list change may be a new message: it reached this phone.
      Peers.markDelivered();
      _loadOnline();
      await _loadStatuses();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _loadOnline() async {
    final ids = _peers.values.map((p) => p.id);
    final (seen, games) = await (Peers.of(ids), Games.of(ids)).wait;
    if (!mounted) return;
    setState(() {
      _online = {
        for (final e in seen.entries)
          if (e.value.online) e.key,
      };
      _away = {
        for (final e in seen.entries)
          if (e.value.away) e.key,
      };
      _games = games;
    });
  }

  /// Quiet on failure: the chats are what matter, and it tries again soon.
  Future<void> _loadStatuses() async {
    try {
      final (feed, mine) = await (Api.statusFeed(), Api.myStatusCount()).wait;
      final seen = await StatusSeen.load(feed.map((m) => m.id));
      final groups = <StatusGroup>[];
      for (final items in sortStatuses(feed, seen)) {
        final person = await Api.profile(items.first.senderId);
        if (person != null) groups.add(StatusGroup(person, items));
      }
      if (!mounted) return;
      setState(() {
        _statuses = groups;
        _myStatuses = mine;
        _seenStatuses = seen;
      });
    } catch (_) {}
  }

  Future<void> _openMyStatus() async {
    final l = L.of(context);
    try {
      final id = await Api.myStatusConversation();
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ChatPage(
            conversationId: id,
            isGroup: false,
            isStatus: true,
            title: l.t('myStatus'),
            avatarUrl: _me?.avatarUrl,
          ),
        ),
      );
      _loadStatuses();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _openStatus(int index) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => StatusViewerPage(groups: _statuses, start: index, seen: {..._seenStatuses}),
      ),
    );
    _loadStatuses();
  }

  Future<void> _showModerationNotice() async {
    final Map<String, dynamic>? notice;
    try {
      notice = await Api.takeModerationNotice();
    } catch (_) {
      return; // it stays unseen and comes up next time
    }
    if (notice == null || !mounted) return;
    final l = L.of(context);
    final reason = notice['reason'] as String?;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(l.t('messageRemoved')),
        content: Text(reason == null ? l.t('messageRemovedBody') : '${l.t('reasonLabel')}: $reason'),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: Text(l.t('gotIt')))],
      ),
    );
  }

  void _open(Conversation c) {
    final peer = _peers[c.id];
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatPage(
          conversationId: c.id,
          isGroup: c.isGroup,
          title: c.isGroup ? (c.name ?? '') : (peer?.displayName ?? ''),
          avatarUrl: c.isGroup ? c.avatarUrl : peer?.avatarUrl,
          peer: peer,
        ),
      ),
    );
  }

  /// Pinned first (the newest pin on top), then the rest by their last message.
  List<Conversation> _sorted(List<Conversation> all, {required bool archived}) {
    final list = all.where((c) => (_prefs[c.id]?.archived ?? false) == archived).toList();
    final pinned = list.where((c) => _prefs[c.id]?.pinnedAt != null).toList()
      ..sort((a, b) => _prefs[b.id]!.pinnedAt!.compareTo(_prefs[a.id]!.pinnedAt!));
    return [...pinned, ...list.where((c) => _prefs[c.id]?.pinnedAt == null)];
  }

  Future<void> _chatMenu(Conversation c) async {
    final l = L.of(context);
    final p = _prefs[c.id] ?? (pinnedAt: null, muted: false, archived: false);
    final pick = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (s) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: Icon(p.pinnedAt != null ? Icons.push_pin : Icons.push_pin_outlined),
              title: Text(l.t(p.pinnedAt != null ? 'unpinChat' : 'pinChat')),
              onTap: () => Navigator.pop(s, 'pin'),
            ),
            ListTile(
              leading: Icon(p.muted ? Icons.notifications_active_outlined : Icons.notifications_off_outlined),
              title: Text(l.t(p.muted ? 'unmuteChat' : 'muteChat')),
              onTap: () => Navigator.pop(s, 'mute'),
            ),
            ListTile(
              leading: Icon(p.archived ? Icons.unarchive_outlined : Icons.archive_outlined),
              title: Text(l.t(p.archived ? 'unarchiveChat' : 'archiveChat')),
              onTap: () => Navigator.pop(s, 'archive'),
            ),
          ],
        ),
      ),
    );
    if (pick == null) return;
    // Shown at once; the server catches up.
    final ChatPrefs next = switch (pick) {
      'pin' => (pinnedAt: p.pinnedAt == null ? DateTime.now() : null, muted: p.muted, archived: p.archived),
      'mute' => (pinnedAt: p.pinnedAt, muted: !p.muted, archived: p.archived),
      _ => (pinnedAt: p.pinnedAt, muted: p.muted, archived: !p.archived),
    };
    setState(() => _prefs = {..._prefs, c.id: next});
    try {
      await Api.setChatPrefs(
        c.id,
        pin: pick == 'pin' ? next.pinnedAt != null : null,
        mute: pick == 'mute' ? next.muted : null,
        archive: pick == 'archive' ? next.archived : null,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _prefs = {..._prefs, c.id: p});
      showError(context, e);
    }
  }

  Widget _chatTile(Conversation c) {
    final l = L.of(context);
    final peer = _peers[c.id];
    final title = c.isGroup ? (c.name ?? '') : (peer?.displayName ?? '…');
    final p = _prefs[c.id];
    final faint = Theme.of(context).colorScheme.onSurfaceVariant;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: OnlineDot(
        online: !c.isGroup && _online.contains(peer?.id),
        away: _away.contains(peer?.id),
        child: Avatar(
          name: title,
          url: c.isGroup ? c.avatarUrl : peer?.avatarUrl,
          radius: 26,
          group: c.isGroup && c.avatarUrl == null,
        ),
      ),
      title: Text.rich(
        TextSpan(
          text: title,
          children: [
            if (!c.isGroup && _games[peer?.id] != null)
              TextSpan(
                text: '  🎮 ${_games[peer?.id]!.game}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.normal,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        lastMessageLabel(l, c.lastMessageType, c.lastMessageText),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(formatChatDate(context, c.lastMessageAt), style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 4),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (p?.muted ?? false) Icon(Icons.notifications_off_outlined, size: 16, color: faint),
              if (p?.pinnedAt != null) Icon(Icons.push_pin, size: 16, color: faint),
            ],
          ),
        ],
      ),
      onTap: () => _open(c),
      onLongPress: () => _chatMenu(c),
    );
  }

  Widget _statusStrip() => StatusStrip(
    me: _me,
    mineCount: _myStatuses,
    groups: _statuses,
    seen: _seenStatuses,
    onMine: _openMyStatus,
    onOpen: _openStatus,
  );

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final convs = _convs;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.t('appName'), style: const TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          if (_openReports != null)
            IconButton(
              tooltip: l.t('reports'),
              icon: Badge(
                isLabelVisible: _openReports! > 0,
                label: Text('$_openReports'),
                child: const Icon(Icons.flag_outlined),
              ),
              onPressed: () async {
                await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ReportsPage()));
                _load();
              },
            ),
          IconButton(
            tooltip: l.t('addFriends'),
            icon: Badge(
              isLabelVisible: _requests > 0,
              label: Text('$_requests'),
              child: const Icon(Icons.person_add_alt_1_outlined),
            ),
            onPressed: () async {
              await Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => FriendsPage(initialTab: _requests > 0 ? 1 : 2)));
              _load();
            },
          ),
          IconButton(
            tooltip: l.t('settings'),
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsPage())),
          ),
          IconButton(
            tooltip: l.t('profile'),
            icon: Avatar(name: _me?.displayName ?? '', url: _me?.avatarUrl, radius: 16),
            onPressed: () async {
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ProfilePage()));
              _load();
            },
          ),
          const SizedBox(width: 8),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: l.t('newChat'),
        onPressed: () async {
          await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NewChatPage()));
          _load();
        },
        child: const Icon(Icons.chat_rounded),
      ),
      body: convs == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: convs.isEmpty
                  ? ListView(
                      children: [
                        _statusStrip(),
                        const SizedBox(height: 160),
                        Text(l.t('noChats'), textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
                      ],
                    )
                  : Builder(
                      builder: (context) {
                        final archivedCount = convs.where((c) => _prefs[c.id]?.archived ?? false).length;
                        final shown = _sorted(convs, archived: _showArchived);
                        return ListView.builder(
                          itemCount: shown.length + 2,
                          itemBuilder: (_, index) {
                            if (index == 0) {
                              return _showArchived
                                  ? ListTile(
                                      leading: const Icon(Icons.arrow_back),
                                      title: Text(
                                        l.t('archivedChats'),
                                        style: const TextStyle(fontWeight: FontWeight.w600),
                                      ),
                                      onTap: () => setState(() => _showArchived = false),
                                    )
                                  : _statusStrip();
                            }
                            if (index == 1) {
                              if (_showArchived || archivedCount == 0) return const SizedBox.shrink();
                              return ListTile(
                                leading: const SizedBox(width: 52, child: Icon(Icons.archive_outlined)),
                                title: Text(l.t('archivedChats')),
                                trailing: Text('$archivedCount', style: Theme.of(context).textTheme.bodySmall),
                                onTap: () => setState(() => _showArchived = true),
                              );
                            }
                            return _chatTile(shown[index - 2]);
                          },
                        );
                      },
                    ),
            ),
    );
  }
}
