import 'dart:async';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app_preferences.dart';
import '../services/chat_service.dart';
import '../services/local_db.dart';
import '../services/push_service.dart';
import '../widgets/avatar.dart';
import '../widgets/glass.dart';
import 'chat_screen.dart';
import 'new_chat_screen.dart';
import 'settings_screen.dart';
import 'starred_screen.dart';

/// App shell: bottom tab bar with labels (Chats / Starred / Settings).
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  SupabaseClient get _client => Supabase.instance.client;
  String get _me => _client.auth.currentUser!.id;

  int _tab = 0;
  Timer? _pingTimer;
  Timer? _deliverDebounce;
  Timer? _bannerTimer;
  RealtimeChannel? _channel;
  OverlayEntry? _banner;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    PushService.registerForUser();
    _touch();
    _markDelivered();
    ChatService.flushOutbox();
    _pingTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      _touch();
      ChatService.flushOutbox();
    });
    _channel = _client
        .channel('banner-messages')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'messages',
          callback: (payload) => _onIncoming(payload.newRecord),
        )
        .subscribe();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pingTimer?.cancel();
    _deliverDebounce?.cancel();
    _bannerTimer?.cancel();
    _banner?.remove();
    if (_channel != null) _client.removeChannel(_channel!);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _touch();
      _markDelivered();
      ChatService.flushOutbox();
    }
  }

  Future<void> _touch() async {
    try {
      await _client.from('profiles').update({
        'last_seen_at': KayfyPreferences.instance.showLastSeen
            ? DateTime.now().toUtc().toIso8601String()
            : null,
      }).eq('id', _me);
    } catch (_) {}
  }

  Future<void> _markDelivered() async {
    try {
      await _client
          .from('conversation_members')
          .update({'last_delivered_at': DateTime.now().toUtc().toIso8601String()})
          .eq('user_id', _me);
    } catch (_) {}
  }

  void _onIncoming(Map<String, dynamic> rec) {
    if (rec['sender_id'] == _me) return;
    _deliverDebounce?.cancel();
    _deliverDebounce = Timer(const Duration(seconds: 1), _markDelivered);
    _showBanner(rec);
  }

  Future<void> _showBanner(Map<String, dynamic> rec) async {
    final convId = rec['conversation_id'] as String;
    if (ActiveChat.id == convId || !KayfyPreferences.instance.banners) return;
    try {
      final mem = await _client
          .from('conversation_members')
          .select('muted')
          .eq('conversation_id', convId)
          .eq('user_id', _me)
          .maybeSingle();
      if (mem?['muted'] == true) return;
      final info = await ChatService.conversationInfo(convId);
      final sender = await _client
          .from('profiles')
          .select('display_name, username')
          .eq('id', rec['sender_id'] as String)
          .maybeSingle();
      final sName = ((sender?['display_name'] as String?)?.trim().isNotEmpty ?? false)
          ? (sender!['display_name'] as String).trim()
          : '@${sender?['username'] ?? ''}';
      final isGroup = info?['kind'] == 'group';
      final title = isGroup ? '$sName • ${info?['title'] ?? ''}' : (info?['title'] ?? sName);
      final body = ChatService.previewOf(rec);
      if (!mounted) return;
      _banner?.remove();
      _bannerTimer?.cancel();
      final entry = OverlayEntry(
        builder: (ctx) => Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Material(
                color: KColors.card(ctx),
                elevation: 8,
                borderRadius: BorderRadius.circular(16),
                child: ListTile(
                  onTap: () {
                    _hideBanner();
                    _open(convId);
                  },
                  leading: KAvatar(
                      url: info?['avatar'], name: info?['title'] ?? sName, radius: 20, group: isGroup),
                  title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(body, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
            ),
          ),
        ),
      );
      _banner = entry;
      Overlay.of(context).insert(entry);
      _bannerTimer = Timer(const Duration(seconds: 4), _hideBanner);
    } catch (_) {}
  }

  void _hideBanner() {
    _banner?.remove();
    _banner = null;
  }

  Future<void> _open(String convId) async {
    final info = await ChatService.conversationInfo(convId);
    if (info == null || !mounted) return;
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ChatScreen(
        conversationId: convId,
        title: info['title'] ?? '',
        peerId: info['peer_id'],
        avatarUrl: info['avatar'],
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: const [ChatsPage(), StarredScreen(), SettingsScreen()],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          NavigationDestination(
            icon: const Icon(CupertinoIcons.chat_bubble_2),
            selectedIcon: const Icon(CupertinoIcons.chat_bubble_2_fill),
            label: tr('المحادثات', 'Chats'),
          ),
          NavigationDestination(
            icon: const Icon(CupertinoIcons.star),
            selectedIcon: const Icon(CupertinoIcons.star_fill),
            label: tr('المميزة', 'Starred'),
          ),
          NavigationDestination(
            icon: const Icon(CupertinoIcons.settings),
            selectedIcon: const Icon(CupertinoIcons.settings_solid),
            label: tr('الإعدادات', 'Settings'),
          ),
        ],
      ),
    );
  }
}

class ChatsPage extends StatefulWidget {
  const ChatsPage({super.key});

  @override
  State<ChatsPage> createState() => _ChatsPageState();
}

class _ChatsPageState extends State<ChatsPage> {
  SupabaseClient get _client => Supabase.instance.client;
  String get _userId => _client.auth.currentUser!.id;

  List<Map<String, dynamic>>? _data;
  bool _failed = false;
  RealtimeChannel? _channel;
  Timer? _debounce;
  String _filter = 'all';
  String _query = '';

  @override
  void initState() {
    super.initState();
    // Show what is saved on the device immediately, then refresh from the server.
    LocalDb.loadChats(_userId).then((cached) {
      if (mounted && _data == null && cached.isNotEmpty) setState(() => _data = cached);
    });
    _refresh();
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

  Future<void> _refresh() async {
    try {
      final fresh = await ChatService.loadChats();
      if (mounted) setState(() { _data = fresh; _failed = false; });
    } catch (_) {
      if (mounted && _data == null) setState(() => _failed = true);
    }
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
    Widget tile(IconData icon, String text, String column, bool current) => ListTile(
          leading: Icon(icon),
          title: Text(text),
          onTap: () {
            Navigator.pop(context);
            _setFlag(id, column, !current);
          },
        );
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 8),
          tile(item['pinned'] == true ? Icons.push_pin : Icons.push_pin_outlined,
              item['pinned'] == true ? tr('إلغاء التثبيت', 'Unpin') : tr('تثبيت', 'Pin'),
              'pinned', item['pinned'] == true),
          tile(item['muted'] == true ? Icons.volume_up_outlined : Icons.volume_off_outlined,
              item['muted'] == true ? tr('إلغاء الكتم', 'Unmute') : tr('كتم', 'Mute'),
              'muted', item['muted'] == true),
          tile(item['archived'] == true ? Icons.unarchive_outlined : Icons.archive_outlined,
              item['archived'] == true ? tr('إلغاء الأرشفة', 'Unarchive') : tr('أرشفة', 'Archive'),
              'archived', item['archived'] == true),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  String _preview(Map<String, dynamic>? last) {
    if (last == null) return tr('ابدأ المحادثة', 'Say hi 👋');
    final body = ChatService.previewOf(last);
    return last['sender_id'] == _userId ? '${tr('أنت: ', 'You: ')}$body' : body;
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

  Widget _chip(String key, String label) {
    final accent = Theme.of(context).colorScheme.primary;
    final sel = _filter == key;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: GestureDetector(
        onTap: () => setState(() => _filter = key),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: sel ? accent.withValues(alpha: .18) : KColors.field(context),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(label,
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: sel ? accent : KColors.sub(context))),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return SafeArea(
      bottom: false,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 4),
          child: Row(children: [
            Expanded(
              child: Text(tr('المحادثات', 'Chats'),
                  style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700)),
            ),
            IconButton(
              tooltip: tr('محادثة جديدة', 'New chat'),
              onPressed: _newChat,
              icon: Icon(CupertinoIcons.plus_circle_fill, color: accent, size: 30),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: TextField(
            onChanged: (v) => setState(() => _query = v.trim()),
            decoration: InputDecoration(
              isDense: true,
              hintText: tr('بحث', 'Search'),
              prefixIcon: const Icon(CupertinoIcons.search, size: 20),
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
            ),
          ),
        ),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              _chip('all', tr('الكل', 'All')),
              _chip('unread', tr('غير مقروءة', 'Unread')),
              _chip('groups', tr('المجموعات', 'Groups')),
              _chip('archived', tr('الأرشيف', 'Archived')),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _refresh,
            child: Builder(
              builder: (context) {
                if (_data == null && _failed) {
                  return ListView(children: [
                    const SizedBox(height: 120),
                    const Icon(Icons.cloud_off, size: 44),
                    const SizedBox(height: 12),
                    Center(child: Text(tr('لا يوجد اتصال. اسحب للتحديث.', 'No connection. Pull to refresh.'))),
                  ]);
                }
                if (_data == null) {
                  return const Center(child: CircularProgressIndicator());
                }
                final chats = _visible(_data!);
                if (chats.isEmpty) {
                  return ListView(children: [
                    const SizedBox(height: 90),
                    Icon(CupertinoIcons.chat_bubble_2, size: 68, color: KColors.sub(context)),
                    const SizedBox(height: 18),
                    Center(
                        child: Text(KayfyText.noChats,
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
                    const SizedBox(height: 8),
                    Center(child: Text(KayfyText.startChat)),
                  ]);
                }
                return ListView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  itemCount: chats.length,
                  itemBuilder: (context, i) => _tile(chats[i], accent),
                );
              },
            ),
          ),
        ),
      ]),
    );
  }

  Widget _tile(Map<String, dynamic> c, Color accent) {
    final title = c['title'] as String;
    final unread = c['unread'] as int;
    final muted = c['muted'] == true;
    final sub = KColors.sub(context);
    return InkWell(
      onTap: () => _openChat(c),
      onLongPress: () => _chatMenu(c),
      child: Padding(
        padding: const EdgeInsets.only(left: 16, right: 16),
        child: Row(children: [
          KAvatar(
              url: c['avatar'] as String?,
              name: title,
              radius: 27,
              group: c['kind'] == 'group'),
          const SizedBox(width: 12),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 11),
              decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: KColors.sep(context), width: .5))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                    child: Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600)),
                  ),
                  Text(_timeLabel(c),
                      style: TextStyle(
                          fontSize: 12.5,
                          color: unread > 0 && !muted ? accent : sub)),
                ]),
                const SizedBox(height: 3),
                Row(children: [
                  Expanded(
                    child: Text(_preview(c['last'] as Map<String, dynamic>?),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14.5, color: sub)),
                  ),
                  if (muted) Icon(Icons.volume_off, size: 15, color: sub),
                  if (c['pinned'] == true) Icon(Icons.push_pin, size: 15, color: sub),
                  if (unread > 0)
                    Container(
                      margin: const EdgeInsetsDirectional.only(start: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      constraints: const BoxConstraints(minWidth: 22),
                      decoration: BoxDecoration(
                        color: muted ? sub : accent,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text('$unread',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                    ),
                ]),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
