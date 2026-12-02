import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'chat_screen.dart';
import '../app_preferences.dart';

class NewChatScreen extends StatefulWidget {
  const NewChatScreen({super.key});

  @override
  State<NewChatScreen> createState() => _NewChatScreenState();
}

class _NewChatScreenState extends State<NewChatScreen> {
  final _search = TextEditingController();
  final _groupTitle = TextEditingController();
  List<Map<String, dynamic>> _results = [];
  final Set<String> _selected = {};
  bool _loading = false;
  bool _groupMode = false;
  String? _error;

  SupabaseClient get _client => Supabase.instance.client;
  String get _myId => _client.auth.currentUser!.id;

  @override
  void dispose() {
    _search.dispose();
    _groupTitle.dispose();
    super.dispose();
  }

  String _normalizePhone(String value) {
    var digits = value.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.startsWith('00')) digits = digits.substring(2);
    if (digits.startsWith('0')) digits = '20${digits.substring(1)}';
    if (!digits.startsWith('20') && digits.length == 11) digits = '20$digits';
    return '+$digits';
  }

  Future<void> _findUsers(String value) async {
    final query = value.trim().replaceAll('%', '').replaceAll(',', '');
    if (query.isEmpty) {
      setState(() { _results = []; _error = null; });
      return;
    }
    setState(() { _loading = true; _error = null; });
    try {
      final digits = query.replaceAll(RegExp(r'[^0-9]'), '');
      dynamic response;
      if (digits.length >= 10) {
        response = await _client.rpc('search_profile_by_phone', params: {
          '_phone': _normalizePhone(query),
        });
      } else {
        response = await _client.from('profiles')
          .select('id, username, display_name, avatar_url')
          .neq('id', _myId)
          .or('username.ilike.%$query%,display_name.ilike.%$query%')
          .limit(30);
      }
      if (mounted) setState(() => _results = List<Map<String, dynamic>>.from(response as List));
    } catch (_) {
      if (mounted) setState(() => _error = KayfyText.ar
        ? 'حصلت مشكلة أثناء البحث. تأكد من كتابة الرقم بكود الدولة.'
        : 'Search failed. Check the phone number country code and try again.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _startChat(Map<String, dynamic> person) async {
    await _createConversation(
      kind: 'direct',
      memberIds: [person['id'] as String],
      title: null,
      directPerson: person,
    );
  }

  Future<void> _createGroup() async {
    final title = _groupTitle.text.trim();
    if (title.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('اكتب اسمًا للمجموعة.')),
      );
      return;
    }
    if (_selected.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('اختر شخصًا واحدًا على الأقل لإضافته للمجموعة.')),
      );
      return;
    }
    await _createConversation(
      kind: 'group',
      memberIds: _selected.toList(),
      title: title,
    );
  }

  Future<void> _createConversation({
    required String kind,
    required List<String> memberIds,
    required String? title,
    Map<String, dynamic>? directPerson,
  }) async {
    setState(() => _loading = true);
    try {
      if (kind == 'direct' && directPerson != null) {
        final existing = await _client.from('conversation_members')
            .select('conversation_id')
            .eq('user_id', _myId);
        for (final row in existing) {
          final id = row['conversation_id'] as String;
          final conversation = await _client.from('conversations')
              .select('id, kind')
              .eq('id', id).maybeSingle();
          if (conversation == null || conversation['kind'] != 'direct') continue;
          final members = await _client.from('conversation_members')
              .select('user_id').eq('conversation_id', id);
          final ids = members.map((m) => m['user_id'] as String).toSet();
          if (ids.length == 2 && ids.contains(memberIds.first)) {
            if (!mounted) return;
            final name = (directPerson['display_name'] as String?)?.trim() ?? '';
            Navigator.of(context).pushReplacement(MaterialPageRoute(
              builder: (_) => ChatScreen(
                conversationId: id,
                title: name.isNotEmpty ? name : '@${directPerson['username']}',
              ),
            ));
            return;
          }
        }
      }

      final conversation = await _client.from('conversations').insert({
        'kind': kind,
        'created_by': _myId,
        if (title != null) 'title': title,
      }).select('id').single();
      final conversationId = conversation['id'] as String;
      final allMembers = <String>{_myId, ...memberIds}.toList();
      await _client.from('conversation_members').insert(
        allMembers.map((id) => {
          'conversation_id': conversationId,
          'user_id': id,
          'role': id == _myId ? 'owner' : 'member',
        }).toList(),
      );
      if (!mounted) return;
      final chatTitle = title ?? (() {
        final name = (directPerson?['display_name'] as String?)?.trim() ?? '';
        return name.isNotEmpty ? name : '@${directPerson?['username'] ?? 'user'}';
      })();
      Navigator.of(context).pushReplacement(MaterialPageRoute(
        builder: (_) => ChatScreen(conversationId: conversationId, title: chatTitle),
      ));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('لم نتمكن من بدء المحادثة. تأكد أن المستخدمين مسجلون وحاول مجددًا.')),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(_groupMode ? 'إنشاء مجموعة' : 'محادثة جديدة'),
      actions: [
        TextButton(
          onPressed: _loading ? null : () => setState(() {
            _groupMode = !_groupMode;
            _selected.clear();
          }),
          child: Text(_groupMode ? 'محادثة خاصة' : 'مجموعة'),
        ),
      ],
    ),
    body: Column(
      children: [
        if (_groupMode)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: TextField(
              controller: _groupTitle,
              decoration: const InputDecoration(
                labelText: 'اسم المجموعة',
                prefixIcon: Icon(Icons.groups_outlined),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            controller: _search,
            onChanged: _findUsers,
            decoration: InputDecoration(
              hintText: KayfyText.search,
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
              ? Center(child: Text(KayfyText.ar ? 'اكتب اسمًا أو يوزر أو رقم هاتف للبحث' : 'Search by name, username or phone number'))
              : ListView.separated(
                  itemCount: _results.length,
                  separatorBuilder: (_, __) => const Divider(height: 1, indent: 72),
                  itemBuilder: (context, index) {
                    final person = _results[index];
                    final id = person['id'] as String;
                    final name = (person['display_name'] as String?)?.trim() ?? '';
                    final username = person['username'] as String? ?? '';
                    final selected = _selected.contains(id);
                    return ListTile(
                      leading: const CircleAvatar(child: Icon(Icons.person_outline)),
                      title: Text(name.isNotEmpty ? name : '@$username'),
                      subtitle: Text('@$username'),
                      trailing: _groupMode
                          ? Checkbox(
                              value: selected,
                              onChanged: _loading ? null : (value) => setState(() {
                                if (value == true) { _selected.add(id); } else { _selected.remove(id); }
                              }),
                            )
                          : const Icon(Icons.chat_bubble_outline),
                      onTap: _loading ? null : () {
                        if (_groupMode) {
                          setState(() {
                            if (selected) { _selected.remove(id); } else { _selected.add(id); }
                          });
                        } else {
                          _startChat(person);
                        }
                      },
                    );
                  },
                ),
        ),
        if (_groupMode)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _loading ? null : _createGroup,
                  icon: const Icon(Icons.group_add),
                  label: Text('إنشاء المجموعة (${_selected.length})'),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}
