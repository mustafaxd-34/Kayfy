import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app_preferences.dart';
import '../widgets/avatar.dart';
import '../widgets/emoji_data.dart';
import '../widgets/glass.dart';
import 'profile_screen.dart';

typedef Msg = Map<String, dynamic>;

class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.conversationId,
    required this.title,
    this.peerId,
    this.avatarUrl,
  });
  final String conversationId;
  final String title;
  final String? peerId;
  final String? avatarUrl;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _message = TextEditingController();
  final _scroll = ScrollController();
  final _picker = ImagePicker();
  final Map<String, String> _names = {};
  final Map<String, Future<String>> _signed = {};

  late final Stream<List<Msg>> _messages;
  late final Stream<List<Msg>> _reactions;
  late final Stream<List<Msg>> _members;
  RealtimeChannel? _typingChannel;
  Timer? _typingThrottle;
  Timer? _typingOff;

  bool _typingOther = false;
  bool _sending = false;
  bool _showEmoji = false;
  String _emojiCat = kEmojiCategories.keys.first;
  final _inputFocus = FocusNode();
  Msg? _replyTo;
  Msg? _editing;
  int _lastCount = 0;
  List<Msg> _reactRows = const [];

  SupabaseClient get _client => Supabase.instance.client;
  String get _myId => _client.auth.currentUser!.id;
  String get _cid => widget.conversationId;

  @override
  void initState() {
    super.initState();
    // Streams are created once; creating them in build() re-subscribes on every rebuild.
    _messages = _client
        .from('messages')
        .stream(primaryKey: ['id'])
        .eq('conversation_id', _cid)
        .order('created_at');
    _reactions = _client
        .from('message_reactions')
        .stream(primaryKey: ['message_id', 'user_id'])
        .eq('conversation_id', _cid);
    _members = _client
        .from('conversation_members')
        .stream(primaryKey: ['conversation_id', 'user_id'])
        .eq('conversation_id', _cid);

    _typingChannel = _client
        .channel('typing:$_cid')
        .onBroadcast(
          event: 'typing',
          callback: (payload) {
            final data = payload['payload'] is Map ? payload['payload'] as Map : payload;
            if (data['user'] == _myId) return;
            if (mounted) setState(() => _typingOther = true);
            _typingOff?.cancel();
            _typingOff = Timer(const Duration(seconds: 3), () {
              if (mounted) setState(() => _typingOther = false);
            });
          },
        )
        .subscribe();

    _message.addListener(_onTyping);
    _inputFocus.addListener(() {
      if (_inputFocus.hasFocus && _showEmoji) setState(() => _showEmoji = false);
    });
    _markRead();
    _loadNames();
  }

  @override
  void dispose() {
    _typingThrottle?.cancel();
    _typingOff?.cancel();
    if (_typingChannel != null) _client.removeChannel(_typingChannel!);
    _message.dispose();
    _inputFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadNames() async {
    try {
      final mem = await _client
          .from('conversation_members')
          .select('user_id')
          .eq('conversation_id', _cid);
      final ids = mem.map((e) => e['user_id'] as String).toList();
      final profiles = await _client
          .from('profiles')
          .select('id, display_name, username')
          .inFilter('id', ids);
      for (final p in profiles) {
        final n = (p['display_name'] as String?)?.trim() ?? '';
        _names[p['id'] as String] = n.isNotEmpty ? n : '@${p['username'] ?? 'user'}';
      }
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _markRead() async {
    try {
      // The server stamps the real time (see stamp_last_read trigger).
      await _client
          .from('conversation_members')
          .update({'last_read_at': DateTime.now().toUtc().toIso8601String()})
          .eq('conversation_id', _cid)
          .eq('user_id', _myId);
    } catch (_) {}
  }

  void _onTyping() {
    if (_message.text.isEmpty || _typingThrottle != null) return;
    _typingChannel?.sendBroadcastMessage(event: 'typing', payload: {'user': _myId});
    _typingThrottle = Timer(const Duration(seconds: 2), () => _typingThrottle = null);
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _send() async {
    final text = _message.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    final editing = _editing;
    final reply = _replyTo;
    _message.clear();
    try {
      if (editing != null) {
        await _client.from('messages').update({
          'content': text,
          'edited_at': DateTime.now().toUtc().toIso8601String(),
        }).eq('id', editing['id'] as String);
      } else {
        await _client.from('messages').insert({
          'conversation_id': _cid,
          'sender_id': _myId,
          'content': text,
          'message_type': 'text',
          if (reply != null) 'reply_to_id': reply['id'],
        });
      }
      if (mounted) setState(() { _editing = null; _replyTo = null; });
    } catch (_) {
      _message.text = text;
      _toast(tr('لم يتم إرسال الرسالة. حاول مرة أخرى.', 'Message not sent. Try again.'));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _sendImage() async {
    final x = await _picker.pickImage(
        source: ImageSource.gallery, imageQuality: 80, maxWidth: 1600);
    if (x == null) return;
    setState(() => _sending = true);
    try {
      final path = '$_cid/${DateTime.now().microsecondsSinceEpoch}.jpg';
      await _client.storage.from('chat-media').upload(path, File(x.path),
          fileOptions: const FileOptions(contentType: 'image/jpeg'));
      await _client.from('messages').insert({
        'conversation_id': _cid,
        'sender_id': _myId,
        'content': '',
        'message_type': 'image',
        'media_url': path,
        if (_replyTo != null) 'reply_to_id': _replyTo!['id'],
      });
      if (mounted) setState(() => _replyTo = null);
    } catch (_) {
      _toast(tr('تعذر إرسال الصورة', 'Could not send the photo'));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _react(Msg msg, String emoji) async {
    final id = msg['id'] as String;
    final mine = _reactRows.where((r) => r['message_id'] == id && r['user_id'] == _myId);
    final current = mine.isEmpty ? '' : (mine.first['emoji'] as String);
    try {
      await _client.from('message_reactions').upsert({
        'message_id': id,
        'conversation_id': _cid,
        'user_id': _myId,
        'emoji': current == emoji ? '' : emoji,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'message_id,user_id');
    } catch (_) {
      _toast(tr('تعذر إضافة التفاعل', 'Could not react'));
    }
  }

  Future<void> _deleteForEveryone(Msg msg) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('حذف الرسالة للجميع؟', 'Delete for everyone?')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('حذف', 'Delete'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _client.from('messages').update({
        'content': '',
        'deleted_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', msg['id'] as String);
    } catch (_) {
      _toast(tr('تعذر حذف الرسالة', 'Could not delete'));
    }
  }

  void _actions(Msg msg) {
    if (msg['deleted_at'] != null) return;
    final mine = msg['sender_id'] == _myId;
    final isText = msg['message_type'] == 'text';
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Glass(
            radius: 26,
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: ['👍', '❤️', '😂', '😮', '😢', '🙏']
                    .map((e) => InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: () { Navigator.pop(ctx); _react(msg, e); },
                          child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Text(e, style: const TextStyle(fontSize: 28))),
                        ))
                    .toList(),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.reply),
                title: Text(tr('رد', 'Reply')),
                onTap: () { Navigator.pop(ctx); setState(() { _replyTo = msg; _editing = null; }); },
              ),
              if (isText)
                ListTile(
                  leading: const Icon(Icons.copy),
                  title: Text(tr('نسخ', 'Copy')),
                  onTap: () {
                    Navigator.pop(ctx);
                    Clipboard.setData(ClipboardData(text: msg['content'] as String? ?? ''));
                  },
                ),
              if (mine && isText)
                ListTile(
                  leading: const Icon(Icons.edit_outlined),
                  title: Text(tr('تعديل', 'Edit')),
                  onTap: () {
                    Navigator.pop(ctx);
                    setState(() { _editing = msg; _replyTo = null; });
                    _message.text = msg['content'] as String? ?? '';
                  },
                ),
              if (mine)
                ListTile(
                  leading: const Icon(Icons.delete_outline),
                  title: Text(tr('حذف للجميع', 'Delete for everyone')),
                  onTap: () { Navigator.pop(ctx); _deleteForEveryone(msg); },
                ),
            ]),
          ),
        ),
      ),
    );
  }

  String _preview(Msg m) {
    if (m['deleted_at'] != null) return tr('تم حذف هذه الرسالة', 'This message was deleted');
    if (m['message_type'] == 'image') return tr('📷 صورة', '📷 Photo');
    return (m['content'] as String?) ?? '';
  }

  @override
  Widget build(BuildContext context) {
    return GlassScaffold(
      appBar: glassAppBar(
        context,
        title: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: widget.peerId == null
              ? null
              : () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => ProfileScreen(userId: widget.peerId!))),
          child: Row(children: [
            KAvatar(
                url: widget.avatarUrl,
                name: widget.title,
                radius: 19,
                group: widget.peerId == null),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17)),
                  if (_typingOther)
                    Text(tr('يكتب الآن...', 'typing...'),
                        style: const TextStyle(fontSize: 12)),
                ],
              ),
            ),
          ]),
        ),
      ),
      body: Column(children: [
        Expanded(child: _list()),
        _composer(),
      ]),
    );
  }

  Widget _list() {
    return StreamBuilder<List<Msg>>(
      stream: _members,
      builder: (context, ms) => StreamBuilder<List<Msg>>(
        stream: _reactions,
        builder: (context, rs) => StreamBuilder<List<Msg>>(
          stream: _messages,
          builder: (context, snap) {
            if (snap.hasError) {
              return Center(child: Text(tr('تعذر تحميل الرسائل', 'Could not load messages')));
            }
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            // Realtime events can arrive out of order, so always sort by time here.
            final rows = [...snap.data!]..sort((x, y) {
              final c = DateTime.parse(x['created_at'] as String)
                  .compareTo(DateTime.parse(y['created_at'] as String));
              return c != 0 ? c : (x['id'] as String).compareTo(y['id'] as String);
            });
            final members = ms.data ?? const <Msg>[];
            final reacts = (rs.data ?? const <Msg>[])
                .where((r) => (r['emoji'] as String?)?.isNotEmpty ?? false)
                .toList();
            _reactRows = reacts;
            if (rows.isEmpty) return Center(child: Text(tr('ابدأ أول رسالة 👋', 'Send the first message 👋')));

            if (rows.length != _lastCount) {
              _lastCount = rows.length;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
              });
              if (rows.last['sender_id'] != _myId) _markRead();
            }

            final byId = {for (final r in rows) r['id'] as String: r};
            final isGroup = members.length > 2;
            return ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
              itemCount: rows.length,
              itemBuilder: (context, i) {
                final row = rows[i];
                final day = DateTime.parse(row['created_at'] as String).toLocal();
                final prev = i == 0 ? null : DateTime.parse(rows[i - 1]['created_at'] as String).toLocal();
                final newDay = prev == null || prev.year != day.year || prev.month != day.month || prev.day != day.day;
                return Column(children: [
                  if (newDay) _dayChip(fmtDay(day)),
                  _bubble(row, byId, reacts, members, isGroup),
                ]);
              },
            );
          },
        ),
      ),
    );
  }

  Widget _dayChip(String label) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Glass(
          radius: 14,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Text(label, style: const TextStyle(fontSize: 12)),
        ),
      );

  Widget _bubble(Msg row, Map<String, Msg> byId, List<Msg> reacts, List<Msg> members, bool isGroup) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final seed = scheme.primary;
    final mine = row['sender_id'] == _myId;
    final deleted = row['deleted_at'] != null;
    final created = DateTime.parse(row['created_at'] as String);
    final textColor = mine ? scheme.onPrimary : scheme.onSurface;
    final subColor = textColor.withValues(alpha: .7);

    final others = members.where((m) => m['user_id'] != _myId);
    final read = others.isNotEmpty &&
        others.every((m) =>
            m['last_read_at'] != null &&
            !DateTime.parse(m['last_read_at'] as String).isBefore(created));

    final replied = row['reply_to_id'] == null ? null : byId[row['reply_to_id'] as String];
    final myReacts = reacts.where((r) => r['message_id'] == row['id']).toList();
    final counts = <String, int>{};
    for (final r in myReacts) {
      counts[r['emoji'] as String] = (counts[r['emoji'] as String] ?? 0) + 1;
    }
    final myEmoji = myReacts.where((r) => r['user_id'] == _myId).map((r) => r['emoji']).firstOrNull;

    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: () => _actions(row),
        child: Column(
          crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            Container(
              constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * .78),
              margin: const EdgeInsets.only(top: 4, bottom: 2),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
              decoration: BoxDecoration(
                gradient: mine
                    ? LinearGradient(colors: [seed, Color.lerp(seed, Colors.cyan, .25)!.withValues(alpha: .9)])
                    : null,
                color: mine ? null : Colors.white.withValues(alpha: dark ? .1 : .65),
                border: Border.all(color: Colors.white.withValues(alpha: dark ? .15 : .7)),
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(18),
                  topRight: const Radius.circular(18),
                  bottomLeft: Radius.circular(mine ? 18 : 4),
                  bottomRight: Radius.circular(mine ? 4 : 18),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isGroup && !mine)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(_names[row['sender_id']] ?? '',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: seed)),
                    ),
                  if (replied != null && !deleted)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: .12),
                            border: BorderDirectional(start: BorderSide(color: mine ? scheme.onPrimary : seed, width: 3)),
                          ),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(replied['sender_id'] == _myId ? tr('أنت', 'You') : (_names[replied['sender_id']] ?? ''),
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: subColor)),
                            Text(_preview(replied), maxLines: 2, overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 13, color: textColor)),
                          ]),
                        ),
                      ),
                    ),
                  if (deleted)
                    Text(tr('🚫 تم حذف هذه الرسالة', '🚫 This message was deleted'),
                        style: TextStyle(fontStyle: FontStyle.italic, color: subColor))
                  else if (row['message_type'] == 'image')
                    _chatImage(row['media_url'] as String)
                  else
                    Text(row['content'] as String? ?? '', style: TextStyle(color: textColor, fontSize: 16)),
                  const SizedBox(height: 2),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    if (row['edited_at'] != null && !deleted)
                      Text('${tr('معدّلة', 'edited')}  ', style: TextStyle(fontSize: 11, color: subColor)),
                    Text(fmtTime(created.toLocal()), style: TextStyle(fontSize: 11, color: subColor)),
                    if (mine && !deleted) ...[
                      const SizedBox(width: 4),
                      Icon(read ? Icons.done_all : Icons.done, size: 15,
                          color: read ? (dark ? const Color(0xFF0B57D0) : const Color(0xFF8AD4FF)) : subColor),
                    ],
                  ]),
                ],
              ),
            ),
            if (counts.isNotEmpty && !deleted)
              Wrap(spacing: 4, children: counts.entries.map((e) {
                final active = e.key == myEmoji;
                return InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _react(row, e.key),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: (active ? seed : Colors.white).withValues(alpha: active ? .35 : (dark ? .12 : .75)),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white.withValues(alpha: .5)),
                    ),
                    child: Text(e.value > 1 ? '${e.key} ${e.value}' : e.key, style: const TextStyle(fontSize: 13)),
                  ),
                );
              }).toList()),
          ],
        ),
      ),
    );
  }

  Widget _chatImage(String path) {
    final future = _signed.putIfAbsent(
        path, () => _client.storage.from('chat-media').createSignedUrl(path, 3600));
    return FutureBuilder<String>(
      future: future,
      builder: (context, s) {
        if (!s.hasData) {
          return const SizedBox(width: 200, height: 140, child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
        }
        return ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: GestureDetector(
            onTap: () => showDialog(
              context: context,
              builder: (_) => Dialog(
                backgroundColor: Colors.transparent,
                child: InteractiveViewer(child: Image.network(s.data!)),
              ),
            ),
            child: Image.network(s.data!, width: 220, fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox(width: 200, height: 100, child: Icon(Icons.broken_image))),
          ),
        );
      },
    );
  }

  Widget _banner() {
    final editing = _editing != null;
    final m = editing ? _editing! : _replyTo!;
    final seed = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 2, 4, 6),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsetsDirectional.fromSTEB(10, 6, 4, 6),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: .08),
            border: BorderDirectional(start: BorderSide(color: seed, width: 3)),
          ),
          child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(editing ? tr('تعديل الرسالة', 'Editing message')
                    : (m['sender_id'] == _myId ? tr('أنت', 'You') : (_names[m['sender_id']] ?? '')),
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: seed)),
            Text(_preview(m), maxLines: 1, overflow: TextOverflow.ellipsis),
          ]),
        ),
        IconButton(
          icon: const Icon(Icons.close, size: 20),
          onPressed: () {
            if (editing) _message.clear();
            setState(() { _editing = null; _replyTo = null; });
          },
        ),
      ]),
        ),
      ),
    );
  }

  Widget _composer() {
    final scheme = Theme.of(context).colorScheme;
    final seed = scheme.primary;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
        child: Glass(
          radius: 28,
          padding: const EdgeInsets.all(6),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (_replyTo != null || _editing != null) _banner(),
            Row(children: [
              IconButton(
                onPressed: _toggleEmoji,
                icon: Icon(_showEmoji ? Icons.keyboard_alt_outlined : Icons.emoji_emotions_outlined),
              ),
              IconButton(
                onPressed: _sending || _editing != null ? null : _sendImage,
                icon: const Icon(Icons.image_outlined),
              ),
              Expanded(
                child: TextField(
                  controller: _message,
                  focusNode: _inputFocus,
                  minLines: 1,
                  maxLines: 5,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    hintText: KayfyText.messageHint,
                    filled: false,
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                  ),
                ),
              ),
              IconButton.filled(
                onPressed: _sending ? null : _send,
                style: IconButton.styleFrom(backgroundColor: seed, foregroundColor: scheme.onPrimary),
                icon: _sending
                    ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: scheme.onPrimary))
                    : Icon(_editing != null ? Icons.check_rounded : Icons.send_rounded),
              ),
            ]),
            if (_showEmoji) _emojiPanel(),
          ]),
        ),
      ),
    );
  }

  void _toggleEmoji() {
    if (_showEmoji) {
      setState(() => _showEmoji = false);
      _inputFocus.requestFocus();
    } else {
      FocusScope.of(context).unfocus();
      setState(() => _showEmoji = true);
    }
  }

  void _insertEmoji(String e) {
    final t = _message.text;
    final sel = _message.selection;
    final start = sel.start < 0 ? t.length : sel.start;
    final end = sel.end < 0 ? t.length : sel.end;
    _message.value = TextEditingValue(
      text: t.replaceRange(start, end, e),
      selection: TextSelection.collapsed(offset: start + e.length),
    );
  }

  void _backspaceEmoji() {
    final t = _message.text;
    if (t.isEmpty) return;
    final sel = _message.selection;
    final end = sel.end < 0 ? t.length : sel.end;
    if (end == 0) return;
    final before = t.substring(0, end).characters.skipLast(1).toString();
    _message.value = TextEditingValue(
      text: before + t.substring(end),
      selection: TextSelection.collapsed(offset: before.length),
    );
  }

  Widget _emojiPanel() {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 260,
      child: Column(children: [
        const Divider(height: 8),
        SizedBox(
          height: 42,
          child: Row(children: [
            Expanded(
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: kEmojiCategories.keys.map((c) {
                  final active = c == _emojiCat;
                  return InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => setState(() => _emojiCat = c),
                    child: Container(
                      width: 46,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        color: active ? scheme.primary.withValues(alpha: .25) : null,
                      ),
                      child: Text(c, style: const TextStyle(fontSize: 22)),
                    ),
                  );
                }).toList(),
              ),
            ),
            IconButton(onPressed: _backspaceEmoji, icon: const Icon(Icons.backspace_outlined)),
          ]),
        ),
        Expanded(
          child: GridView.count(
            crossAxisCount: 8,
            padding: const EdgeInsets.symmetric(vertical: 6),
            children: kEmojiCategories[_emojiCat]!
                .map((e) => InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => _insertEmoji(e),
                      child: Center(child: Text(e, style: const TextStyle(fontSize: 26))),
                    ))
                .toList(),
          ),
        ),
      ]),
    );
  }
}
