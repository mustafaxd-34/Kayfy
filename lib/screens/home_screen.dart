import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app_preferences.dart';
import '../widgets/avatar.dart';
import '../widgets/glass.dart';
import 'chat_screen.dart';
import 'new_chat_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  SupabaseClient get _client => Supabase.instance.client;
  String get _userId => _client.auth.currentUser!.id;

  late Future<List<Map<String, dynamic>>> _future;
  RealtimeChannel? _channel;
  Timer? _debounce;
  String _filter = 'all';
  String _query = '';

  @override
  void initState() {
    super.initState();
    _future = _load();
    // New messages anywhere refresh the list (RLS limits events to my chats).
    _channel = _client
        .channel('home-messages')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'messages',
          callback: (_) => _scheduleRefresh(),
        )
        .subscribe();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    if (_channel != null) _client.removeChannel(_channel!);
    super.dispose();
  }

  void _scheduleRefresh() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _refresh);
  }

  void _refresh() {
    if (mounted) setState(() => _future = _load());
  }

  Future<List<Map<String, dynamic>>> _load() async {
    final mem = await _client
        .from('conversation_members')
        .select('conversation_id, pinned, muted, archived, last_read_at')
        .eq('user_id', _userId);
    if (mem.isEmpty) return [];
    final byId = {for (final m in mem) m['conversation_id'] as String: m};
    final chats = await _client
        .from('conversations')
        .select('id, kind, title, updated_at')
        .inFilter('id', byId.keys.toList());
    final items = await Future.wait(
        chats.map((c) => _enrich(c, byId[c['id'] as String]!)));
    items.sort((a, b) {
      if (a['pinned'] != b['pinned']) return (a['pinned'] as bool) ? -1 : 1;
      return (b['sort'] as String).compareTo(a['sort'] as String);
    });
    return items;
  }

  Future<Map<String, dynamic>> _enrich(
      Map<String, dynamic> chat, Map<String, dynamic> m) async {
    final peerF = _chatPeer(chat);
    final lastF = _lastMessage(chat['id'] as String);
    final unreadF = _unread(chat['id'] as String, m['last_read_at'] as String);
    final peer = await peerF;
    final last = await lastF;
    final unread = await unreadF;
    return {
      'id': chat['id'],
      'kind': chat['kind'],
      'title': peer['title'],
      'peer_id': peer['peer_id'],
      'avatar': peer['avatar'],
      'last': last,
      'unread': unread,
      'pinned': m['pinned'] == true,
      'muted': m['muted'] == true,
      'archived': m['archived'] == true,
      'sort': (last?['created_at'] ?? chat['updated_at']) as String,
    };
  }

  Future<Map<String, dynamic>?> _lastMessage(String id) async {
    final rows = await _client
        .from('messages')
        .select('content, message_type, sender_id, created_at, deleted_at')
        .eq('conversation_id', id)
        .order('created_at', ascending: false)
        .limit(1);
    return rows.isEmpty ? null : rows.first;
  }

  Future<int> _unread(String id, String since) async {
    final res = await _client
        .from('messages')
        .select('id')
        .eq('conversation_id', id)
        .neq('sender_id', _userId)
        .gt('created_at', since)
        .isFilter('deleted_at', null)
        .count(CountOption.exact);
    return res.count;
  }

  Future<Map<String, String?>> _chatPeer(Map<String, dynamic> chat) async {
    if (chat['title'] != null) {
      return {'title': chat['title'] as String, 'peer_id': null, 'avatar': null};
    }
    final members = await _client
        .from('conversation_members')
        .select('user_id')
        .eq('conversation_id', chat['id'] as String);
    final otherIds = members
        .map((e) => e['user_id'] as String)
        .where((id) => id != _userId)
        .toList();
    if (otherIds.isEmpty) {
      return {'title': tr('محادثة جديدة', 'New chat'), 'peer_id': null, 'avatar': null};
    }
    final profile = await _client
        .from('profiles')
        .select('display_name, username, avatar_url')
        .eq('id', otherIds.first)
        .maybeSingle();
    if (profile == null) {
      return {'title': tr('مستخدم', 'User'), 'peer_id': otherIds.first, 'avatar': null};
    }
    final name = (profile['display_name'] as String?)?.trim() ?? '';
    return {
      'title': name.isNotEmpty ? name : '@${profile['username'] ?? 'user'}',
      'peer_id': otherIds.first,
      'avatar': profile['avatar_url'] as String?,
    };
  }

  Future<void> _openChat(Map<String, dynamic> item) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ChatScreen(
          conversationId: item['id'] as String,
          title: item['title'] as String,
          peerId: item['peer_id'] as String?,
          avatarUrl: item['avatar'] as String?),
    ));
    _refresh();
  }

  Future<void> _newChat() async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const NewChatScreen()));
    _refresh();
  }

  Future<void> _setFlag(String id, String column, bool value) async {
    try {
      await _client
          .from('conversation_members')
          .update({column: value})
          .eq('conversation_id', id)
          .eq('user_id', _userId);
    } catch (_) {}
    _refresh();
  }

  void _chatMenu(Map<String, dynamic> item) {
    final id = item['id'] as String;
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Glass(
            radius: 26,
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(
                leading: Icon(item['pinned'] == true ? Icons.push_pin : Icons.push_pin_outlined),
                title: Text(item['pinned'] == true ? tr('إلغاء التثبيت', 'Unpin') : tr('تثبيت', 'Pin')),
                onTap: () { Navigator.pop(ctx); _setFlag(id, 'pinned', item['pinned'] != true); },
              ),
              ListTile(
                leading: Icon(item['muted'] == true ? Icons.volume_up_outlined : Icons.volume_off_outlined),
                title: Text(item['muted'] == true ? tr('إلغاء الكتم', 'Unmute') : tr('كتم', 'Mute')),
                onTap: () { Navigator.pop(ctx); _setFlag(id, 'muted', item['muted'] != true); },
              ),
              ListTile(
                leading: Icon(item['archived'] == true ? Icons.unarchive_outlined : Icons.archive_outlined),
                title: Text(item['archived'] == true ? tr('إلغاء الأرشفة', 'Unarchive') : tr('أرشفة', 'Archive')),
                onTap: () { Navigator.pop(ctx); _setFlag(id, 'archived', item['archived'] != true); },
              ),
            ]),
          ),
        ),
      ),
    );
  }

  String _preview(Map<String, dynamic>? last) {
    if (last == null) return tr('ابدأ المحادثة', 'Say hi 👋');
    final mine = last['sender_id'] == _userId;
    String body;
    if (last['deleted_at'] != null) {
      body = tr('تم حذف هذه الرسالة', 'This message was deleted');
    } else if (last['message_type'] == 'image') {
      body = tr('📷 صورة', '📷 Photo');
    } else {
      body = (last['content'] as String?) ?? '';
    }
    return mine ? '${tr('أنت: ', 'You: ')}$body' : body;
  }

  String _timeLabel(Map<String, dynamic> item) {
    final d = DateTime.parse(item['sort'] as String).toLocal();
    final now = DateTime.now();
    if (d.year == now.year && d.month == now.month && d.day == now.day) return fmtTime(d);
    return fmtDay(d);
  }

  List<Map<String, dynamic>> _visible(List<Map<String, dynamic>> all) {
    return all.where((c) {
      final archived = c['archived'] == true;
      if (_filter == 'archived') {
        if (!archived) return false;
      } else {
        if (archived) return false;
        if (_filter == 'unread' && (c['unread'] as int) == 0) return false;
        if (_filter == 'groups' && c['kind'] != 'group') return false;
      }
      if (_query.isNotEmpty &&
          !(c['title'] as String).toLowerCase().contains(_query.toLowerCase())) {
        return false;
      }
      return true;
    }).toList();
  }

  Widget _chip(String key, String label) => Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: ChoiceChip(
          label: Text(label),
          selected: _filter == key,
          onSelected: (_) => setState(() => _filter = key),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final seed = scheme.primary;
    return GlassScaffold(
      appBar: glassAppBar(
        context,
        title: const Text('Kayfy', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          IconButton(
            tooltip: KayfyText.settings,
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
            icon: const Icon(Icons.settings_outlined),
          ),
          IconButton(
            tooltip: KayfyText.logout,
            onPressed: () => _client.auth.signOut(),
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _newChat,
        backgroundColor: seed,
        foregroundColor: scheme.onPrimary,
        child: const Icon(Icons.chat_rounded),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
          child: Glass(
            radius: 24,
            child: TextField(
              onChanged: (v) => setState(() => _query = v.trim()),
              decoration: InputDecoration(
                hintText: tr('ابحث في المحادثات', 'Search chats'),
                prefixIcon: const Icon(Icons.search),
                filled: false,
                border: InputBorder.none,
              ),
            ),
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            children: [
              _chip('all', tr('الكل', 'All')),
              _chip('unread', tr('غير مقروءة', 'Unread')),
              _chip('groups', tr('المجموعات', 'Groups')),
              _chip('archived', tr('الأرشيف', 'Archived')),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async => _refresh(),
            child: FutureBuilder<List<Map<String, dynamic>>>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.hasError && !snapshot.hasData) {
                  return ListView(children: [
                    const SizedBox(height: 120),
                    const Icon(Icons.cloud_off, size: 44),
                    const SizedBox(height: 12),
                    Center(child: Text('${tr('تعذر تحميل المحادثات', 'Could not load chats')}: ${snapshot.error}')),
                  ]);
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final chats = _visible(snapshot.data!);
                if (chats.isEmpty) {
                  return ListView(children: [
                    const SizedBox(height: 90),
                    Icon(Icons.forum_outlined, size: 68, color: seed.withValues(alpha: .7)),
                    const SizedBox(height: 18),
                    Center(child: Text(KayfyText.noChats, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
                    const SizedBox(height: 8),
                    Center(child: Text(KayfyText.startChat)),
                  ]);
                }
                return ListView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 90),
                  itemCount: chats.length,
                  itemBuilder: (context, i) => _tile(chats[i], seed),
                );
              },
            ),
          ),
        ),
      ]),
    );
  }

  Widget _tile(Map<String, dynamic> c, Color seed) {
    final onSeed = Theme.of(context).colorScheme.onPrimary;
    final title = c['title'] as String;
    final unread = c['unread'] as int;
    final muted = c['muted'] == true;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Glass(
        radius: 22,
        child: ListTile(
          onTap: () => _openChat(c),
          onLongPress: () => _chatMenu(c),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          leading: KAvatar(
              url: c['avatar'] as String?,
              name: title,
              radius: 25,
              group: c['kind'] == 'group'),
          title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(_preview(c['last'] as Map<String, dynamic>?),
              maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(_timeLabel(c), style: TextStyle(fontSize: 12, color: unread > 0 && !muted ? seed : null)),
              const SizedBox(height: 4),
              Row(mainAxisSize: MainAxisSize.min, children: [
                if (muted) const Icon(Icons.volume_off, size: 15),
                if (c['pinned'] == true) const Icon(Icons.push_pin, size: 15),
                if (unread > 0)
                  Container(
                    margin: const EdgeInsetsDirectional.only(start: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: muted ? Colors.grey : seed,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text('$unread', style: TextStyle(color: muted ? Colors.white : onSeed, fontSize: 12, fontWeight: FontWeight.bold)),
                  ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}
