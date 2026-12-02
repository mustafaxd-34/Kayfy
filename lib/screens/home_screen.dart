import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'new_chat_screen.dart';
import 'settings_screen.dart';
import '../app_preferences.dart';
import 'chat_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  SupabaseClient get _client => Supabase.instance.client;
  String get _userId => _client.auth.currentUser!.id;

  Future<List<Map<String, dynamic>>> _loadChats() async {
    final memberships = await _client
        .from('conversation_members')
        .select('conversation_id')
        .eq('user_id', _userId);
    final ids = memberships.map((e) => e['conversation_id'] as String).toList();
    if (ids.isEmpty) return [];
    final chats = await _client
        .from('conversations')
        .select('id, kind, title, created_at')
        .inFilter('id', ids)
        .order('created_at', ascending: false);
    return List<Map<String, dynamic>>.from(chats);
  }

  Future<String> _chatTitle(Map<String, dynamic> chat) async {
    if (chat['title'] != null) return chat['title'] as String;
    final members = await _client
        .from('conversation_members')
        .select('user_id')
        .eq('conversation_id', chat['id'] as String);
    final otherIds = members
        .map((e) => e['user_id'] as String)
        .where((id) => id != _userId)
        .toList();
    if (otherIds.isEmpty) return 'محادثة جديدة';
    final profile = await _client
        .from('profiles')
        .select('display_name, username')
        .eq('id', otherIds.first)
        .maybeSingle();
    if (profile == null) return 'مستخدم';
    final name = (profile['display_name'] as String?)?.trim() ?? '';
    return name.isNotEmpty ? name : '@${profile['username'] ?? 'user'}';
  }

  Future<void> _openChat(Map<String, dynamic> chat) async {
    final title = await _chatTitle(chat);
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ChatScreen(conversationId: chat['id'] as String, title: title),
    ));
    if (mounted) setState(() {});
  }

  Future<void> _newChat() async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NewChatScreen()));
    if (mounted) setState(() {});
  }

  Future<void> _signOut() async {
    await _client.auth.signOut();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(KayfyText.chats),
        actions: [
          IconButton(tooltip: KayfyText.settings, onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen())), icon: const Icon(Icons.settings_outlined)),
          IconButton(tooltip: KayfyText.newChat, onPressed: _newChat, icon: const Icon(Icons.edit_square)),
          IconButton(tooltip: KayfyText.logout, onPressed: _signOut, icon: const Icon(Icons.logout)),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _newChat,
        backgroundColor: const Color(0xFF073B2E),
        foregroundColor: Colors.white,
        child: const Icon(Icons.chat_rounded),
      ),
      body: RefreshIndicator(
        onRefresh: () async => setState(() {}),
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: _loadChats(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return ListView(children: [
                const SizedBox(height: 120),
                const Icon(Icons.cloud_off, size: 44),
                const SizedBox(height: 12),
                Center(child: Text('تعذر تحميل المحادثات: ${snapshot.error}')),
              ]);
            }
            final chats = snapshot.data ?? [];
            if (chats.isEmpty) {
              return ListView(
                children: [
                  const SizedBox(height: 90),
                  const Icon(Icons.forum_outlined, size: 68, color: Color(0xFF7C958B)),
                  const SizedBox(height: 18),
                  Center(child: Text(KayfyText.noChats, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
                  const SizedBox(height: 8),
                  Center(child: Text(KayfyText.startChat)),
                  const SizedBox(height: 18),
                  Center(child: FilledButton.icon(onPressed: _newChat, icon: const Icon(Icons.add), label: Text(KayfyText.startChat))),
                ],
              );
            }
            return ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              itemCount: chats.length,
              separatorBuilder: (_, __) => const Divider(height: 1, indent: 76),
              itemBuilder: (context, index) {
                final chat = chats[index];
                return FutureBuilder<String>(
                  future: _chatTitle(chat),
                  builder: (context, titleSnapshot) {
                    final title = titleSnapshot.data ?? '...';
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 5),
                      leading: CircleAvatar(
                        radius: 25,
                        backgroundColor: const Color(0xFFDCEFE6),
                        child: Text(title.isNotEmpty ? title.characters.first.toUpperCase() : 'K',
                          style: const TextStyle(color: Color(0xFF073B2E), fontWeight: FontWeight.bold)),
                      ),
                      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(chat['kind'] == 'group' ? KayfyText.group : KayfyText.privateChat),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _openChat(chat),
                    );
                  },
                );
              },
            );
          },
        ),
      ),
    );
  }
}
