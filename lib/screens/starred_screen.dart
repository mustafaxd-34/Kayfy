import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app_preferences.dart';
import '../services/chat_service.dart';
import '../widgets/glass.dart';
import 'chat_screen.dart';

class StarredScreen extends StatefulWidget {
  const StarredScreen({super.key});

  @override
  State<StarredScreen> createState() => _StarredScreenState();
}

class _StarredScreenState extends State<StarredScreen> {
  SupabaseClient get _client => Supabase.instance.client;
  late Future<List<Map<String, dynamic>>> _future = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    final rows = await _client
        .from('starred_messages')
        .select('message_id, created_at, messages(id, content, message_type, created_at, conversation_id, sender_id, deleted_at)')
        .eq('user_id', _client.auth.currentUser!.id)
        .order('created_at', ascending: false);
    final msgs = <Map<String, dynamic>>[];
    for (final r in rows) {
      final m = r['messages'];
      if (m is Map<String, dynamic> && m['deleted_at'] == null) msgs.add(m);
    }
    final ids = msgs.map((m) => m['sender_id'] as String).toSet().toList();
    final names = <String, String>{};
    if (ids.isNotEmpty) {
      final ps = await _client.from('profiles').select('id, display_name, username').inFilter('id', ids);
      for (final p in ps) {
        final n = (p['display_name'] as String?)?.trim() ?? '';
        names[p['id'] as String] = n.isNotEmpty ? n : '@${p['username'] ?? ''}';
      }
    }
    return msgs.map((m) => {...m, 'sender_name': names[m['sender_id']] ?? ''}).toList();
  }

  Future<void> _unstar(String id) async {
    try {
      await _client.from('starred_messages').delete().eq('message_id', id).eq('user_id', _client.auth.currentUser!.id);
    } catch (_) {}
    if (mounted) setState(() => _future = _load());
  }

  Future<void> _open(Map<String, dynamic> m) async {
    final info = await ChatService.conversationInfo(m['conversation_id'] as String);
    if (info == null || !mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ChatScreen(
        conversationId: m['conversation_id'] as String,
        title: info['title'] ?? '',
        peerId: info['peer_id'],
        avatarUrl: info['avatar'],
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: Text(tr('الرسائل المميزة', 'Starred messages'),
              style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700)),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async => setState(() => _future = _load()),
            child: FutureBuilder<List<Map<String, dynamic>>>(
              future: _future,
              builder: (context, snap) {
                if (snap.hasError) {
                  return ListView(children: [
                    const SizedBox(height: 100),
                    Center(child: Text(tr('تعذر التحميل', 'Could not load'))),
                  ]);
                }
                if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                final items = snap.data!;
                if (items.isEmpty) {
                  return ListView(children: [
                    const SizedBox(height: 100),
                    Icon(Icons.star_border, size: 64, color: KColors.sub(context)),
                    const SizedBox(height: 12),
                    Center(child: Text(tr('اضغط مطولًا على أي رسالة لتمييزها بنجمة', 'Long-press any message to star it'))),
                  ]);
                }
                return ListView.separated(
                  physics: const AlwaysScrollableScrollPhysics(),
                  itemCount: items.length,
                  separatorBuilder: (_, __) => Divider(indent: 16, color: KColors.sep(context)),
                  itemBuilder: (context, i) {
                    final m = items[i];
                    final t = DateTime.parse(m['created_at'] as String).toLocal();
                    return ListTile(
                      onTap: () => _open(m),
                      title: Text(m['sender_name'] as String,
                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                      subtitle: Text(ChatService.previewOf(m), maxLines: 3, overflow: TextOverflow.ellipsis),
                      trailing: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Text('${t.day}/${t.month}', style: TextStyle(fontSize: 12, color: KColors.sub(context))),
                        InkWell(
                          onTap: () => _unstar(m['id'] as String),
                          child: const Padding(
                              padding: EdgeInsets.all(4),
                              child: Icon(Icons.star, size: 20, color: Color(0xFFF5B301))),
                        ),
                      ]),
                    );
                  },
                );
              },
            ),
          ),
        ),
      ]),
    );
  }
}
