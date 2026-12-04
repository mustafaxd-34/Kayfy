import 'package:flutter/material.dart';

import '../app_preferences.dart';
import '../services/chat_service.dart';
import '../widgets/avatar.dart';
import '../widgets/glass.dart';

/// Pick a chat to forward a message to. Pops with the conversation id.
class ForwardScreen extends StatefulWidget {
  const ForwardScreen({super.key});

  @override
  State<ForwardScreen> createState() => _ForwardScreenState();
}

class _ForwardScreenState extends State<ForwardScreen> {
  late final Future<List<Map<String, dynamic>>> _future = ChatService.loadChats();
  String _q = '';

  @override
  Widget build(BuildContext context) {
    return GlassScaffold(
      appBar: glassAppBar(context, title: Text(tr('تحويل إلى...', 'Forward to...'))),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: TextField(
            onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
            decoration: InputDecoration(
              isDense: true,
              hintText: tr('بحث', 'Search'),
              prefixIcon: const Icon(Icons.search),
            ),
          ),
        ),
        Expanded(
          child: FutureBuilder<List<Map<String, dynamic>>>(
            future: _future,
            builder: (context, snap) {
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final chats = snap.data!
                  .where((c) => _q.isEmpty || (c['title'] as String).toLowerCase().contains(_q))
                  .toList();
              if (chats.isEmpty) return Center(child: Text(tr('لا توجد محادثات', 'No chats')));
              return ListView.separated(
                itemCount: chats.length,
                separatorBuilder: (_, __) => Divider(indent: 76, color: KColors.sep(context)),
                itemBuilder: (context, i) {
                  final c = chats[i];
                  return ListTile(
                    leading: KAvatar(
                        url: c['avatar'] as String?,
                        name: c['title'] as String,
                        radius: 22,
                        group: c['kind'] == 'group'),
                    title: Text(c['title'] as String),
                    onTap: () => Navigator.pop(context, c['id'] as String),
                  );
                },
              );
            },
          ),
        ),
      ]),
    );
  }
}
