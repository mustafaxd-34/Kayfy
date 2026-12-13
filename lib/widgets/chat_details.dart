import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_preferences.dart';
import '../services/chat_service.dart';
import '../services/local_db.dart';
import '../services/media_service.dart';
import 'glass.dart';
import 'media_image.dart';

/// "Media, files, starred messages and search" for one conversation.
/// Works from the copy saved on the device, and refreshes from the server when online.
class ChatDetails extends StatefulWidget {
  const ChatDetails({super.key, required this.conversationId, required this.title, this.onSearch});
  final String conversationId;
  final String title;
  final VoidCallback? onSearch;

  @override
  State<ChatDetails> createState() => _ChatDetailsState();
}

class _ChatDetailsState extends State<ChatDetails> {
  SupabaseClient get _client => Supabase.instance.client;
  String get _me => _client.auth.currentUser!.id;
  String get _cid => widget.conversationId;

  List<Map<String, dynamic>> _media = [];
  List<Map<String, dynamic>> _docs = [];
  List<Map<String, dynamic>> _starred = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await _fromLocal();
    try {
      // Pictures and files may not be on this device yet.
      final rows = await _client
          .from('messages')
          .select('id, conversation_id, sender_id, content, message_type, media_url, created_at, deleted_at')
          .eq('conversation_id', _cid)
          .inFilter('message_type', ['image', 'file'])
          .isFilter('deleted_at', null)
          .order('created_at', ascending: false)
          .limit(500);
      await LocalDb.saveMessages(rows);
      final starredRows = await _client.from('starred_messages').select('message_id').eq('user_id', _me);
      final ids = starredRows.map((e) => e['message_id'] as String).toList();
      await LocalDb.putJson('starred_ids', ids);
      // Starred messages of this chat that are not saved locally yet.
      final local = await LocalDb.messagesFor(_cid);
      final have = local.map((m) => m['id'] as String).toSet();
      final missing = ids.where((i) => !have.contains(i)).toList();
      if (missing.isNotEmpty) {
        final extra = await _client
            .from('messages')
            .select('id, conversation_id, sender_id, content, message_type, media_url, created_at, deleted_at')
            .eq('conversation_id', _cid)
            .inFilter('id', missing);
        await LocalDb.saveMessages(extra);
      }
    } catch (_) {}
    await _fromLocal();
  }

  Future<void> _fromLocal() async {
    final rows = await LocalDb.messagesFor(_cid);
    final hidden = await LocalDb.loadHidden();
    final starredIds = ((await LocalDb.getJson('starred_ids')) as List?)?.cast<String>().toSet() ?? <String>{};
    final visible = rows.where((m) => !hidden.contains(m['id'])).toList();
    final media = visible
        .where((m) => m['message_type'] == 'image' && (m['media_url'] as String?) != null)
        .toList()
        .reversed
        .toList();
    final docs = visible
        .where((m) => m['message_type'] == 'file' && (m['media_url'] as String?) != null)
        .toList()
        .reversed
        .toList();
    final starred = visible.where((m) => starredIds.contains(m['id'])).toList().reversed.toList();
    if (!mounted) return;
    setState(() {
      _media = media;
      _docs = docs;
      _starred = starred;
    });
  }

  void _openGallery(int tab) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ChatMediaScreen(title: widget.title, media: _media, docs: _docs, initialTab: tab),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final sub = KColors.sub(context);
    final count = (int n) => Text('$n', style: TextStyle(color: sub));
    return Column(children: [
      KSection(title: tr('الوسائط والملفات', 'Media & files'), children: [
        if (_media.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: SizedBox(
              height: 78,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _media.length > 10 ? 10 : _media.length,
                separatorBuilder: (_, __) => const SizedBox(width: 6),
                itemBuilder: (context, i) => GestureDetector(
                  onTap: () => _openGallery(0),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: StorageImage(_media[i]['media_url'] as String, width: 78, height: 78),
                  ),
                ),
              ),
            ),
          ),
        KRow(
          icon: Icons.photo_library,
          title: tr('الصور', 'Photos'),
          color: const Color(0xFF7F66FF),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [count(_media.length), const Icon(Icons.chevron_right)]),
          onTap: () => _openGallery(0),
        ),
        KRow(
          icon: Icons.insert_drive_file,
          title: tr('الملفات والمستندات', 'Files & documents'),
          color: const Color(0xFF009DE2),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [count(_docs.length), const Icon(Icons.chevron_right)]),
          onTap: () => _openGallery(1),
        ),
      ]),
      KSection(children: [
        KRow(
          icon: Icons.star,
          title: tr('الرسائل المميزة بنجمة', 'Starred messages'),
          color: const Color(0xFFF5B301),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [count(_starred.length), const Icon(Icons.chevron_right)]),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => ChatStarredScreen(title: widget.title, messages: _starred),
          )),
        ),
        if (widget.onSearch != null)
          KRow(
            icon: Icons.search,
            title: tr('بحث في المحادثة', 'Search in chat'),
            color: const Color(0xFF2F7DF6),
            trailing: const Icon(Icons.chevron_right),
            onTap: widget.onSearch,
          ),
      ]),
    ]);
  }
}

class ChatMediaScreen extends StatelessWidget {
  const ChatMediaScreen({
    super.key,
    required this.title,
    required this.media,
    required this.docs,
    this.initialTab = 0,
  });
  final String title;
  final List<Map<String, dynamic>> media;
  final List<Map<String, dynamic>> docs;
  final int initialTab;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      initialIndex: initialTab,
      child: Scaffold(
        appBar: AppBar(
          title: Text(title),
          bottom: TabBar(tabs: [
            Tab(text: '${tr('الصور', 'Photos')} (${media.length})'),
            Tab(text: '${tr('الملفات', 'Files')} (${docs.length})'),
          ]),
        ),
        body: TabBarView(children: [
          media.isEmpty
              ? Center(child: Text(tr('لا توجد صور', 'No photos yet')))
              : GridView.builder(
                  padding: const EdgeInsets.all(4),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3, mainAxisSpacing: 4, crossAxisSpacing: 4),
                  itemCount: media.length,
                  itemBuilder: (context, i) => GestureDetector(
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => _PhotoViewer(media: media, index: i),
                    )),
                    child: StorageImage(media[i]['media_url'] as String),
                  ),
                ),
          docs.isEmpty
              ? Center(child: Text(tr('لا توجد ملفات', 'No files yet')))
              : ListView.separated(
                  itemCount: docs.length,
                  separatorBuilder: (_, __) => Divider(indent: 72, color: KColors.sep(context)),
                  itemBuilder: (context, i) {
                    final d = docs[i];
                    final t = DateTime.parse(d['created_at'] as String).toLocal();
                    final name = (d['content'] as String?) ?? '';
                    final lower = name.toLowerCase();
                    final isVideo = lower.endsWith('.mp4') || lower.endsWith('.mov') || lower.endsWith('.mkv') || lower.endsWith('.webm');
                    return ListTile(
                      leading: Icon(isVideo ? Icons.play_circle_fill : Icons.insert_drive_file,
                          size: 36, color: Theme.of(context).colorScheme.primary),
                      title: Text(name.isEmpty ? tr('ملف', 'File') : name, maxLines: 2, overflow: TextOverflow.ellipsis),
                      subtitle: Text('${t.day}/${t.month}/${t.year}'),
                      onTap: () async {
                        try {
                          final url = await MediaService.url(d['media_url'] as String);
                          await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
                        } catch (_) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(tr('تعذر فتح الملف', 'Could not open the file'))));
                          }
                        }
                      },
                    );
                  },
                ),
        ]),
      ),
    );
  }
}

class _PhotoViewer extends StatefulWidget {
  const _PhotoViewer({required this.media, required this.index});
  final List<Map<String, dynamic>> media;
  final int index;

  @override
  State<_PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<_PhotoViewer> {
  late final PageController _c = PageController(initialPage: widget.index);
  late int _i = widget.index;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = DateTime.parse(widget.media[_i]['created_at'] as String).toLocal();
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text('${t.day}/${t.month}/${t.year}  ${fmtTime(t)}', style: const TextStyle(fontSize: 15)),
      ),
      body: PageView.builder(
        controller: _c,
        itemCount: widget.media.length,
        onPageChanged: (i) => setState(() => _i = i),
        itemBuilder: (context, i) => InteractiveViewer(
          child: Center(child: StorageImage(widget.media[i]['media_url'] as String, fit: BoxFit.contain)),
        ),
      ),
    );
  }
}

class ChatStarredScreen extends StatelessWidget {
  const ChatStarredScreen({super.key, required this.title, required this.messages});
  final String title;
  final List<Map<String, dynamic>> messages;

  @override
  Widget build(BuildContext context) {
    final me = Supabase.instance.client.auth.currentUser?.id;
    return Scaffold(
      appBar: AppBar(title: Text(tr('الرسائل المميزة', 'Starred messages'))),
      body: messages.isEmpty
          ? Center(child: Text(tr('لا توجد رسائل مميزة في هذه المحادثة', 'No starred messages in this chat')))
          : ListView.separated(
              itemCount: messages.length,
              separatorBuilder: (_, __) => Divider(indent: 16, color: KColors.sep(context)),
              itemBuilder: (context, i) {
                final m = messages[i];
                final t = DateTime.parse(m['created_at'] as String).toLocal();
                return ListTile(
                  leading: m['message_type'] == 'image' && m['media_url'] != null
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: StorageImage(m['media_url'] as String, width: 48, height: 48),
                        )
                      : const Icon(Icons.star, color: Color(0xFFF5B301)),
                  title: Text(m['sender_id'] == me ? tr('أنت', 'You') : title,
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                  subtitle: Text(ChatService.previewOf(m), maxLines: 3, overflow: TextOverflow.ellipsis),
                  trailing: Text('${t.day}/${t.month}  ${fmtTime(t)}',
                      style: TextStyle(fontSize: 12, color: KColors.sub(context))),
                );
              },
            ),
    );
  }
}
