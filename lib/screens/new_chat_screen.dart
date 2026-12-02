import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'chat_screen.dart';

class NewChatScreen extends StatefulWidget {
  const NewChatScreen({super.key});

  @override
  State<NewChatScreen> createState() => _NewChatScreenState();
}

class _NewChatScreenState extends State<NewChatScreen> {
  final _search = TextEditingController();
  List<Map<String, dynamic>> _results = [];
  bool _loading = false;
  String? _error;
  SupabaseClient get _client => Supabase.instance.client;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _findUsers(String value) async {
    final query = value.trim().replaceAll('%', '').replaceAll(',', '');
    if (query.isEmpty) {
      setState(() { _results = []; _error = null; });
      return;
    }
    setState(() { _loading = true; _error = null; });
    try {
      final response = await _client.from('profiles')
          .select('id, username, display_name, avatar_url')
          .neq('id', _client.auth.currentUser!.id)
          .or('username.ilike.%$query%,display_name.ilike.%$query%')
          .limit(30);
      if (mounted) setState(() => _results = List<Map<String, dynamic>>.from(response));
    } catch (e) {
      if (mounted) setState(() => _error = 'حصلت مشكلة أثناء البحث. حاول مرة أخرى.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _startChat(Map<String, dynamic> person) async {
    setState(() => _loading = true);
    try {
      final me = _client.auth.currentUser!.id;
      final existing = await _client.from('conversation_members')
          .select('conversation_id')
          .eq('user_id', me);
      for (final row in existing) {
        final id = row['conversation_id'] as String;
        final conversation = await _client.from('conversations')
            .select('id, kind, title')
            .eq('id', id).maybeSingle();
        if (conversation == null || conversation['kind'] != 'direct') continue;
        final members = await _client.from('conversation_members')
            .select('user_id').eq('conversation_id', id);
        final ids = members.map((m) => m['user_id'] as String).toSet();
        if (ids.length == 2 && ids.contains(person['id'])) {
          if (!mounted) return;
          Navigator.of(context).pushReplacement(MaterialPageRoute(
            builder: (_) => ChatScreen(
              conversationId: id,
              title: (person['display_name'] as String?)?.trim().isNotEmpty == true
                  ? person['display_name'] as String : '@${person['username']}',
            ),
          ));
          return;
        }
      }
      final conversation = await _client.from('conversations').insert({
        'kind': 'direct',
        'created_by': me,
      }).select('id').single();
      final conversationId = conversation['id'] as String;
      await _client.from('conversation_members').insert([
        {'conversation_id': conversationId, 'user_id': me, 'role': 'owner'},
        {'conversation_id': conversationId, 'user_id': person['id'], 'role': 'member'},
      ]);
      if (!mounted) return;
      final name = (person['display_name'] as String?)?.trim() ?? '';
      Navigator.of(context).pushReplacement(MaterialPageRoute(
        builder: (_) => ChatScreen(
          conversationId: conversationId,
          title: name.isNotEmpty ? name : '@${person['username']}',
        ),
      ));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('لم نتمكن من بدء المحادثة. تأكد أن المستخدم موجود وحاول مجددًا.')),
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('محادثة جديدة')),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            controller: _search,
            onChanged: _findUsers,
            decoration: InputDecoration(
              hintText: 'ابحث بالاسم أو اسم المستخدم',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _search.text.isEmpty ? null : IconButton(
                onPressed: () { _search.clear(); _findUsers(''); },
                icon: const Icon(Icons.close),
              ),
            ),
          ),
        ),
        if (_loading) const LinearProgressIndicator(),
        if (_error != null) Padding(padding: const EdgeInsets.all(16), child: Text(_error!)),
        Expanded(
          child: _results.isEmpty
              ? const Center(child: Text('اكتب اسمًا أو اسم مستخدم للبحث'))
              : ListView.separated(
                  itemCount: _results.length,
                  separatorBuilder: (_, __) => const Divider(height: 1, indent: 72),
                  itemBuilder: (context, index) {
                    final person = _results[index];
                    final name = (person['display_name'] as String?)?.trim() ?? '';
                    final username = person['username'] as String? ?? '';
                    return ListTile(
                      leading: const CircleAvatar(child: Icon(Icons.person_outline)),
                      title: Text(name.isNotEmpty ? name : '@$username'),
                      subtitle: Text('@$username'),
                      trailing: const Icon(Icons.chat_bubble_outline),
                      onTap: _loading ? null : () => _startChat(person),
                    );
                  },
                ),
        ),
      ],
    ),
  );
}
