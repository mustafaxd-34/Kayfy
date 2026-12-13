import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_preferences.dart';
import '../services/chat_service.dart';
import '../services/errors.dart';
import '../services/local_db.dart';
import '../widgets/avatar.dart';
import '../widgets/emoji_data.dart';
import '../widgets/glass.dart';
import '../widgets/media_image.dart';
import '../services/media_service.dart';
import 'forward_screen.dart';
import 'group_info_screen.dart';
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
  final _searchCtl = TextEditingController();
  final _scroll = ScrollController();
  final _picker = ImagePicker();
  final _inputFocus = FocusNode();
  final _rec = AudioRecorder();
  final Map<String, String> _names = {};
  final Set<String> _starred = {};

  late final Stream<List<Msg>> _messages;
  late final Stream<List<Msg>> _reactions;
  late final Stream<List<Msg>> _members;
  late final Stream<List<Msg>> _hidden;
  Stream<List<Msg>>? _peer;

  RealtimeChannel? _typingChannel;
  Timer? _typingThrottle;
  Timer? _typingOff;
  Timer? _statusTimer;
  Timer? _recTimer;

  bool _typingOther = false;
  bool _sending = false;
  bool _showEmoji = false;
  bool _searching = false;
  bool _recording = false;
  bool _iBlocked = false;
  int _recSecs = 0;
  String _q = '';
  String _emojiCat = kEmojiCategories.keys.first;
  Msg? _replyTo;
  Msg? _editing;
  int _lastCount = 0;
  List<Msg> _reactRows = const [];
  List<Msg> _local = const [];
  List<Msg> _pending = const [];
  Set<String> _hiddenLocal = {};
  Object? _lastSavedRef;
  Object? _lastHiddenRef;
  StreamSubscription<Amplitude>? _ampSub;
  List<double> _amps = const [];

  SupabaseClient get _client => Supabase.instance.client;
  String get _myId => _client.auth.currentUser!.id;
  String get _cid => widget.conversationId;
  bool get _isGroup => widget.peerId == null;

  @override
  void initState() {
    super.initState();
    ActiveChat.id = _cid;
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
    _hidden = _client
        .from('message_hidden')
        .stream(primaryKey: ['message_id', 'user_id'])
        .eq('user_id', _myId);
    if (widget.peerId != null) {
      _peer = _client.from('profiles').stream(primaryKey: ['id']).eq('id', widget.peerId!);
      _loadBlocked();
    }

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
    _statusTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() {});
    });
    LocalDb.messagesFor(_cid).then((rows) {
      if (mounted) setState(() => _local = rows);
    });
    LocalDb.loadHidden().then((ids) {
      if (mounted && _hiddenLocal.isEmpty) setState(() => _hiddenLocal = ids);
    });
    _loadPending();
    ChatService.outboxTick.addListener(_loadPending);
    ChatService.flushOutbox();
    _markRead();
    _loadNames();
    _loadStarred();
  }

  @override
  void dispose() {
    if (ActiveChat.id == _cid) ActiveChat.id = null;
    _typingThrottle?.cancel();
    _typingOff?.cancel();
    _statusTimer?.cancel();
    _recTimer?.cancel();
    _ampSub?.cancel();
    ChatService.outboxTick.removeListener(_loadPending);
    if (_typingChannel != null) _client.removeChannel(_typingChannel!);
    _rec.dispose();
    _message.dispose();
    _searchCtl.dispose();
    _inputFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- loading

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
      await LocalDb.putJson('names:$_cid', _names);
      if (mounted) setState(() {});
    } catch (_) {
      final cached = await LocalDb.getJson('names:$_cid');
      if (cached is Map && mounted) {
        setState(() => cached.forEach((k, v) => _names[k as String] = v as String));
      }
    }
  }

  Future<void> _loadPending() async {
    final rows = await LocalDb.pendingFor(_cid);
    if (!mounted) return;
    setState(() => _pending = rows.map((r) {
          final p = Map<String, dynamic>.from(r['payload'] as Map);
          return <String, dynamic>{
            'id': 'local_${r['local_id']}',
            'conversation_id': _cid,
            'sender_id': _myId,
            'content': p['content'],
            'message_type': p['message_type'] ?? 'text',
            'reply_to_id': p['reply_to_id'],
            'created_at': r['created_at'],
            'pending': true,
          };
        }).toList());
  }

  Future<void> _loadStarred() async {
    try {
      final rows = await _client.from('starred_messages').select('message_id').eq('user_id', _myId);
      _starred
        ..clear()
        ..addAll(rows.map((e) => e['message_id'] as String));
      await LocalDb.putJson('starred_ids', _starred.toList());
      if (mounted) setState(() {});
    } catch (_) {
      final cached = await LocalDb.getJson('starred_ids');
      if (cached is List && mounted) setState(() => _starred.addAll(cached.cast<String>()));
    }
  }

  Future<void> _loadBlocked() async {
    try {
      final rows = await _client
          .from('blocks')
          .select('blocked_id')
          .eq('blocker_id', _myId)
          .eq('blocked_id', widget.peerId!);
      if (mounted) setState(() => _iBlocked = rows.isNotEmpty);
    } catch (_) {}
  }

  Future<void> _markRead() async {
    try {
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

  // ---------------------------------------------------------------- sending

  Future<void> _send() async {
    final text = _message.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    final editing = _editing;
    final reply = _replyTo;
    final payload = <String, dynamic>{
      'conversation_id': _cid,
      'sender_id': _myId,
      'content': text,
      'message_type': 'text',
      if (reply != null && !'${reply['id']}'.startsWith('local_')) 'reply_to_id': reply['id'],
    };
    _message.clear();
    try {
      if (editing != null) {
        await _client.from('messages').update({
          'content': text,
          'edited_at': DateTime.now().toUtc().toIso8601String(),
        }).eq('id', editing['id'] as String);
      } else {
        await _client.from('messages').insert(payload);
      }
      if (mounted) setState(() { _editing = null; _replyTo = null; });
    } catch (e) {
      if (editing == null && isNetworkError(e)) {
        // Offline: keep it on the device and send it automatically later.
        await LocalDb.addPending(_cid, payload);
        ChatService.outboxTick.value++;
        if (mounted) setState(() => _replyTo = null);
      } else {
        _message.text = text;
        _toast(friendlyError(e,
            fallbackAr: 'لم يتم إرسال الرسالة. حاول مرة أخرى.',
            fallbackEn: 'Message not sent. Try again.'));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _sendMedia({
    required String type,
    required File file,
    required String name,
    required String contentType,
    String? content,
  }) async {
    setState(() => _sending = true);
    try {
      final dot = name.lastIndexOf('.');
      final ext = dot >= 0 ? name.substring(dot) : '';
      final path = '$_cid/${DateTime.now().microsecondsSinceEpoch}$ext';
      await _client.storage
          .from('chat-media')
          .upload(path, file, fileOptions: FileOptions(contentType: contentType));
      await _client.from('messages').insert({
        'conversation_id': _cid,
        'sender_id': _myId,
        'content': content ?? name,
        'message_type': type,
        'media_url': path,
        if (_replyTo != null) 'reply_to_id': _replyTo!['id'],
      });
      if (mounted) setState(() => _replyTo = null);
    } catch (e) {
      _toast(isNetworkError(e)
          ? friendlyError(e)
          : tr('تعذر الإرسال (الحد الأقصى 50 ميجا)', 'Could not send (50 MB max)'));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _pickImage(ImageSource source) async {
    final x = await _picker.pickImage(source: source, imageQuality: 80, maxWidth: 1600);
    if (x == null) return;
    await _sendMedia(
        type: 'image', file: File(x.path), name: 'photo.jpg', contentType: 'image/jpeg', content: '');
  }

  Future<void> _pickVideo() async {
    final x = await _picker.pickVideo(source: ImageSource.gallery);
    if (x == null) return;
    await _sendMedia(
        type: 'file',
        file: File(x.path),
        name: x.name.isEmpty ? 'video.mp4' : x.name,
        contentType: x.mimeType ?? 'video/mp4');
  }

  Future<void> _pickDocument() async {
    final r = await FilePicker.platform.pickFiles();
    if (r == null || r.files.isEmpty || r.files.single.path == null) return;
    final f = r.files.single;
    await _sendMedia(
        type: 'file',
        file: File(f.path!),
        name: f.name,
        contentType: _mimeFor(f.name));
  }

  String _mimeFor(String name) {
    final n = name.toLowerCase();
    if (n.endsWith('.pdf')) return 'application/pdf';
    if (n.endsWith('.png')) return 'image/png';
    if (n.endsWith('.jpg') || n.endsWith('.jpeg')) return 'image/jpeg';
    if (n.endsWith('.mp4')) return 'video/mp4';
    if (n.endsWith('.mp3')) return 'audio/mpeg';
    if (n.endsWith('.txt')) return 'text/plain';
    if (n.endsWith('.zip')) return 'application/zip';
    return 'application/octet-stream';
  }

  void _attachSheet() {
    Widget item(IconData icon, Color color, String label, VoidCallback onTap) => ListTile(
          leading: CircleAvatar(backgroundColor: color, child: Icon(icon, color: Colors.white)),
          title: Text(label),
          onTap: () {
            Navigator.pop(context);
            onTap();
          },
        );
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 8),
          item(Icons.photo_library, const Color(0xFF7F66FF), tr('الصور', 'Photos'),
              () => _pickImage(ImageSource.gallery)),
          item(Icons.photo_camera, const Color(0xFFFF2E74), tr('الكاميرا', 'Camera'),
              () => _pickImage(ImageSource.camera)),
          item(Icons.videocam, const Color(0xFFFF8A00), tr('فيديو', 'Video'), _pickVideo),
          item(Icons.insert_drive_file, const Color(0xFF009DE2), tr('مستند', 'Document'),
              _pickDocument),
          item(Icons.location_on, const Color(0xFF1FA855), tr('الموقع', 'Location'), _sendLocation),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  Future<void> _sendLocation() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        _toast(tr('شغّل خدمة الموقع (GPS) أولًا', 'Turn on location services first'));
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        _toast(tr('اسمح للتطبيق بالوصول للموقع من إعدادات الهاتف', 'Allow location access in phone settings'));
        return;
      }
      if (mounted) setState(() => _sending = true);
      final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(accuracy: LocationAccuracy.high));
      final payload = <String, dynamic>{
        'conversation_id': _cid,
        'sender_id': _myId,
        'content': 'geo:${pos.latitude.toStringAsFixed(6)},${pos.longitude.toStringAsFixed(6)}',
        'message_type': 'text',
      };
      try {
        await _client.from('messages').insert(payload);
      } catch (e) {
        if (!isNetworkError(e)) rethrow;
        await LocalDb.addPending(_cid, payload);
        ChatService.outboxTick.value++;
      }
    } catch (_) {
      _toast(tr('تعذر تحديد موقعك', 'Could not get your location'));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  // ---------------------------------------------------------------- voice

  Future<void> _startRecord() async {
    try {
      if (!await _rec.hasPermission()) {
        _toast(tr('اسمح باستخدام الميكروفون من إعدادات الهاتف', 'Allow microphone access in phone settings'));
        return;
      }
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _rec.start(const RecordConfig(encoder: AudioEncoder.aacLc), path: path);
      setState(() { _recording = true; _recSecs = 0; _amps = const []; });
      _ampSub?.cancel();
      _ampSub = _rec.onAmplitudeChanged(const Duration(milliseconds: 120)).listen((a) {
        final v = ((a.current + 50) / 50).clamp(0.0, 1.0).toDouble();
        if (!mounted) return;
        setState(() {
          final l = [..._amps, v];
          _amps = l.length > 40 ? l.sublist(l.length - 40) : l;
        });
      });
      _recTimer?.cancel();
      _recTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => _recSecs++);
      });
    } catch (_) {
      _toast(tr('تعذر بدء التسجيل', 'Could not start recording'));
    }
  }

  Future<void> _stopRecord({required bool send}) async {
    _recTimer?.cancel();
    _ampSub?.cancel();
    final secs = _recSecs;
    String? path;
    try {
      if (send) {
        path = await _rec.stop();
      } else {
        await _rec.cancel();
      }
    } catch (_) {}
    if (mounted) setState(() => _recording = false);
    if (send && path != null && secs >= 1) {
      await _sendMedia(
          type: 'audio',
          file: File(path),
          name: 'voice.m4a',
          contentType: 'audio/mp4',
          content: '$secs');
    }
  }

  // ---------------------------------------------------------------- actions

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

  Future<void> _toggleStar(Msg m) async {
    final id = m['id'] as String;
    try {
      if (_starred.contains(id)) {
        await _client.from('starred_messages').delete().eq('message_id', id).eq('user_id', _myId);
        if (mounted) setState(() => _starred.remove(id));
      } else {
        await _client.from('starred_messages').insert({'message_id': id});
        if (mounted) setState(() => _starred.add(id));
      }
    } catch (_) {
      _toast(tr('تعذر التنفيذ', 'Could not do that'));
    }
  }

  Future<void> _forward(Msg msg) async {
    final target = await Navigator.of(context)
        .push<String>(MaterialPageRoute(builder: (_) => const ForwardScreen()));
    if (target == null) return;
    try {
      String? media = msg['media_url'] as String?;
      if (media != null && media.isNotEmpty) {
        final dot = media.lastIndexOf('.');
        final dest = '$target/${DateTime.now().microsecondsSinceEpoch}${dot >= 0 ? media.substring(dot) : ''}';
        await _client.storage.from('chat-media').copy(media, dest);
        media = dest;
      }
      await _client.from('messages').insert({
        'conversation_id': target,
        'sender_id': _myId,
        'content': msg['content'] ?? '',
        'message_type': msg['message_type'] ?? 'text',
        if (media != null && media.isNotEmpty) 'media_url': media,
      });
      _toast(tr('تم التحويل', 'Forwarded'));
    } catch (_) {
      _toast(tr('تعذر تحويل الرسالة', 'Could not forward'));
    }
  }

  void _delete(Msg msg) {
    final mine = msg['sender_id'] == _myId;
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 8),
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: Text(tr('حذف عندي فقط', 'Delete for me')),
            onTap: () async {
              Navigator.pop(ctx);
              try {
                await _client.from('message_hidden').insert({'message_id': msg['id']});
              } catch (_) {
                _toast(tr('تعذر الحذف', 'Could not delete'));
              }
            },
          ),
          if (mine)
            ListTile(
              leading: const Icon(Icons.delete_forever, color: Colors.red),
              title: Text(tr('حذف للجميع', 'Delete for everyone'),
                  style: const TextStyle(color: Colors.red)),
              onTap: () async {
                Navigator.pop(ctx);
                try {
                  await _client.from('messages').update({
                    'content': '',
                    'deleted_at': DateTime.now().toUtc().toIso8601String(),
                  }).eq('id', msg['id'] as String);
                } catch (_) {
                  _toast(tr('تعذر الحذف', 'Could not delete'));
                }
              },
            ),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  void _actions(Msg msg) {
    final mine = msg['sender_id'] == _myId;
    final isText = msg['message_type'] == 'text';
    final starred = _starred.contains(msg['id']);
    Widget tile(IconData icon, String label, VoidCallback onTap) => ListTile(
          leading: Icon(icon),
          title: Text(label),
          onTap: () {
            Navigator.pop(context);
            onTap();
          },
        );
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const SizedBox(height: 8),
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
            tile(Icons.reply, tr('رد', 'Reply'),
                () => setState(() { _replyTo = msg; _editing = null; })),
            if (isText)
              tile(Icons.copy, tr('نسخ', 'Copy'),
                  () => Clipboard.setData(ClipboardData(text: msg['content'] as String? ?? ''))),
            tile(Icons.forward, tr('تحويل', 'Forward'), () => _forward(msg)),
            tile(starred ? Icons.star : Icons.star_border,
                starred ? tr('إلغاء التمييز', 'Unstar') : tr('تمييز بنجمة', 'Star'),
                () => _toggleStar(msg)),
            if (mine && isText)
              tile(Icons.edit_outlined, tr('تعديل', 'Edit'), () {
                setState(() { _editing = msg; _replyTo = null; });
                _message.text = msg['content'] as String? ?? '';
              }),
            tile(Icons.delete_outline, tr('حذف', 'Delete'), () => _delete(msg)),
            const SizedBox(height: 8),
          ]),
        ),
      ),
    );
  }

  Future<void> _toggleBlock() async {
    final id = widget.peerId!;
    if (!_iBlocked) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('حظر ${widget.title}؟', 'Block ${widget.title}?')),
          content: Text(tr('لن يستطيع مراسلتك بعد الآن.', 'They will no longer be able to message you.')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('إلغاء', 'Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('حظر', 'Block'))),
          ],
        ),
      );
      if (ok != true) return;
    }
    try {
      if (_iBlocked) {
        await _client.from('blocks').delete().eq('blocker_id', _myId).eq('blocked_id', id);
      } else {
        await _client.from('blocks').insert({'blocked_id': id});
      }
      if (mounted) setState(() => _iBlocked = !_iBlocked);
    } catch (_) {
      _toast(tr('تعذر التنفيذ', 'Could not do that'));
    }
  }

  Future<void> _openInfo() async {
    String? result;
    if (widget.peerId != null) {
      result = await Navigator.of(context).push<String>(MaterialPageRoute(
          builder: (_) => ProfileScreen(userId: widget.peerId!, conversationId: _cid)));
    } else {
      result = await Navigator.of(context).push<String>(MaterialPageRoute(
          builder: (_) => GroupInfoScreen(conversationId: _cid, title: widget.title)));
    }
    if (result == 'search' && mounted) setState(() => _searching = true);
  }

  String _preview(Msg m) => ChatService.previewOf(m);

  // ---------------------------------------------------------------- build

  Widget _statusLine() {
    final sub = KColors.sub(context);
    final small = TextStyle(fontSize: 12, color: sub);
    if (_typingOther) {
      return Text(tr('يكتب الآن...', 'typing...'),
          style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.primary));
    }
    if (_peer == null) return const SizedBox.shrink();
    return StreamBuilder<List<Msg>>(
      stream: _peer,
      builder: (context, s) {
        final row = (s.data?.isNotEmpty ?? false) ? s.data!.first : null;
        final raw = row?['last_seen_at'] as String?;
        if (raw == null) return const SizedBox.shrink();
        final t = DateTime.parse(raw).toLocal();
        if (DateTime.now().difference(t).inSeconds < 70) {
          return Text(tr('متصل الآن', 'online'), style: small);
        }
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        final day = DateTime(t.year, t.month, t.day);
        final diff = today.difference(day).inDays;
        final label = diff == 0
            ? tr('آخر ظهور ${fmtTime(t)}', 'last seen ${fmtTime(t)}')
            : diff == 1
                ? tr('آخر ظهور أمس', 'last seen yesterday')
                : tr('آخر ظهور ${t.day}/${t.month}', 'last seen ${t.day}/${t.month}');
        return Text(label, style: small, maxLines: 1, overflow: TextOverflow.ellipsis);
      },
    );
  }

  PreferredSizeWidget _appBar() {
    if (_searching) {
      return AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => setState(() { _searching = false; _q = ''; _searchCtl.clear(); }),
        ),
        title: TextField(
          controller: _searchCtl,
          autofocus: true,
          onChanged: (v) => setState(() => _q = v.trim()),
          decoration: InputDecoration(
            hintText: tr('بحث في المحادثة', 'Search in chat'),
            border: InputBorder.none,
            filled: false,
          ),
        ),
      );
    }
    return AppBar(
      titleSpacing: 0,
      title: InkWell(
        onTap: _openInfo,
        child: Row(children: [
          KAvatar(url: widget.avatarUrl, name: widget.title, radius: 19, group: _isGroup),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 17)),
              _statusLine(),
            ]),
          ),
        ]),
      ),
      actions: [
        IconButton(
          icon: const Icon(Icons.search),
          onPressed: () => setState(() => _searching = true),
        ),
        PopupMenuButton<String>(
          onSelected: (v) {
            if (v == 'info') _openInfo();
            if (v == 'block') _toggleBlock();
          },
          itemBuilder: (_) => [
            PopupMenuItem(
                value: 'info',
                child: Text(_isGroup ? tr('معلومات المجموعة', 'Group info') : tr('معلومات جهة الاتصال', 'Contact info'))),
            if (!_isGroup)
              PopupMenuItem(
                  value: 'block',
                  child: Text(_iBlocked ? tr('إلغاء الحظر', 'Unblock') : tr('حظر', 'Block'))),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: _appBar(),
      body: Column(children: [
        Expanded(child: ChatWallpaper(child: _list())),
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
          stream: _hidden,
          builder: (context, hs) => StreamBuilder<List<Msg>>(
            stream: _messages,
            builder: (context, snap) {
              final serverRows = snap.data;
              if (serverRows != null && !identical(serverRows, _lastSavedRef)) {
                _lastSavedRef = serverRows;
                LocalDb.saveMessages(serverRows);
                ChatService.flushOutbox();
              }
              // Offline (or still connecting): show the copy saved on the device.
              final base = serverRows ?? _local;
              if (serverRows == null && base.isEmpty && _pending.isEmpty && !snap.hasError) {
                return const Center(child: CircularProgressIndicator());
              }
              final hiddenData = hs.data;
              if (hiddenData != null && !identical(hiddenData, _lastHiddenRef)) {
                _lastHiddenRef = hiddenData;
                _hiddenLocal = {for (final h in hiddenData) h['message_id'] as String};
                LocalDb.saveHidden(_hiddenLocal);
              }
              final hiddenIds = _hiddenLocal;
              // Deleted-for-everyone and hidden-for-me messages disappear without a trace.
              final all = [...base, ..._pending]
                  .where((r) => r['deleted_at'] == null && !hiddenIds.contains(r['id']))
                  .toList()
                ..sort((x, y) {
                  final c = DateTime.parse(x['created_at'] as String)
                      .compareTo(DateTime.parse(y['created_at'] as String));
                  return c != 0 ? c : (x['id'] as String).compareTo(y['id'] as String);
                });
              final rows = _q.isEmpty
                  ? all
                  : all
                      .where((r) => ((r['content'] as String?) ?? '').toLowerCase().contains(_q.toLowerCase()))
                      .toList();
              final members = ms.data ?? const <Msg>[];
              final reacts = (rs.data ?? const <Msg>[])
                  .where((r) => (r['emoji'] as String?)?.isNotEmpty ?? false)
                  .toList();
              _reactRows = reacts;
              if (rows.isEmpty) {
                return Center(
                    child: Text(_q.isEmpty ? tr('ابدأ أول رسالة 👋', 'Send the first message 👋') : tr('لا نتائج', 'No results')));
              }
              if (_q.isEmpty && all.length != _lastCount) {
                _lastCount = all.length;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
                });
                if (all.last['sender_id'] != _myId) _markRead();
              }
              final byId = {for (final r in all) r['id'] as String: r};
              return ListView.builder(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
                itemCount: rows.length,
                itemBuilder: (context, i) {
                  final row = rows[i];
                  final day = DateTime.parse(row['created_at'] as String).toLocal();
                  final prev = i == 0 ? null : DateTime.parse(rows[i - 1]['created_at'] as String).toLocal();
                  final newDay = prev == null || prev.year != day.year || prev.month != day.month || prev.day != day.day;
                  return Column(children: [
                    if (newDay) _dayChip(fmtDay(day)),
                    _bubble(row, byId, reacts, members),
                  ]);
                },
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _dayChip(String label) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: KColors.dark(context) ? const Color(0xFF182229) : Colors.white.withValues(alpha: .92),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(label, style: TextStyle(fontSize: 12, color: KColors.sub(context))),
        ),
      );

  Widget _bubble(Msg row, Map<String, Msg> byId, List<Msg> reacts, List<Msg> members) {
    final accent = Theme.of(context).colorScheme.primary;
    final mine = row['sender_id'] == _myId;
    final created = DateTime.parse(row['created_at'] as String);
    final type = (row['message_type'] as String?) ?? 'text';
    final bg = mine ? KColors.bubbleOut(context) : KColors.bubbleIn(context);
    final textColor = KColors.bubbleText(context);
    final sub = KColors.sub(context);

    final others = members.where((m) => m['user_id'] != _myId);
    bool reached(String key) =>
        others.isNotEmpty &&
        others.every((m) =>
            m[key] != null && !DateTime.parse(m[key] as String).isBefore(created));
    final read = reached('last_read_at');
    final delivered = read || reached('last_delivered_at');

    final replied = row['reply_to_id'] == null ? null : byId[row['reply_to_id'] as String];
    final myReacts = reacts.where((r) => r['message_id'] == row['id']).toList();
    final counts = <String, int>{};
    for (final r in myReacts) {
      counts[r['emoji'] as String] = (counts[r['emoji'] as String] ?? 0) + 1;
    }
    final myEmoji = myReacts.where((r) => r['user_id'] == _myId).map((r) => r['emoji']).firstOrNull;
    final starred = _starred.contains(row['id']);

    Widget content;
    if (type == 'image') {
      content = _chatImage(row['media_url'] as String);
    } else if (type == 'audio') {
      content = _VoiceBubble(
        seed: row['id'] as String,
        url: _signedUrl(row['media_url'] as String),
        secs: int.tryParse((row['content'] as String?) ?? '') ?? 0,
        color: accent,
        textColor: textColor,
      );
    } else if (type == 'file') {
      content = _fileTile(row, textColor, sub);
    } else if (((row['content'] as String?) ?? '').startsWith('geo:')) {
      content = _locationCard(row['content'] as String, textColor, sub);
    } else {
      content = Text(row['content'] as String? ?? '', style: TextStyle(color: textColor, fontSize: 16));
    }

    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: row['pending'] == true ? null : () => _actions(row),
        onHorizontalDragEnd: (d) {
          if (row['pending'] != true && (d.primaryVelocity ?? 0).abs() > 300) {
            setState(() { _replyTo = row; _editing = null; });
            _inputFocus.requestFocus();
          }
        },
        child: Column(
          crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            Container(
              constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * .78),
              margin: const EdgeInsets.only(top: 3, bottom: 1),
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(12),
                  topRight: const Radius.circular(12),
                  bottomLeft: Radius.circular(mine ? 12 : 3),
                  bottomRight: Radius.circular(mine ? 3 : 12),
                ),
                boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 1, offset: Offset(0, 1))],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_isGroup && !mine)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(_names[row['sender_id']] ?? '',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: accent)),
                    ),
                  if (replied != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: .07),
                            border: BorderDirectional(start: BorderSide(color: accent, width: 4)),
                          ),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(replied['sender_id'] == _myId ? tr('أنت', 'You') : (_names[replied['sender_id']] ?? ''),
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: accent)),
                            Text(_preview(replied),
                                maxLines: 2, overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 13, color: sub)),
                          ]),
                        ),
                      ),
                    ),
                  content,
                  const SizedBox(height: 2),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    if (starred) Icon(Icons.star, size: 12, color: sub),
                    if (starred) const SizedBox(width: 3),
                    if (row['edited_at'] != null)
                      Text('${tr('معدّلة', 'edited')}  ', style: TextStyle(fontSize: 11, color: sub)),
                    Text(fmtTime(created.toLocal()), style: TextStyle(fontSize: 11, color: sub)),
                    if (mine) ...[
                      const SizedBox(width: 3),
                      row['pending'] == true
                          ? Icon(Icons.schedule, size: 14, color: sub)
                          : Icon(delivered ? Icons.done_all : Icons.done,
                              size: 15, color: read ? KColors.readTick : sub),
                    ],
                  ]),
                ],
              ),
            ),
            if (counts.isNotEmpty)
              Wrap(spacing: 4, children: counts.entries.map((e) {
                final active = e.key == myEmoji;
                return InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _react(row, e.key),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: active ? accent.withValues(alpha: .25) : KColors.card(context),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: KColors.sep(context)),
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

  Future<String> _signedUrl(String path) => MediaService.url(path);

  Widget _chatImage(String path) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: GestureDetector(
        onTap: () => showDialog(
          context: context,
          builder: (_) => Dialog(
            backgroundColor: Colors.transparent,
            child: InteractiveViewer(child: StorageImage(path, fit: BoxFit.contain)),
          ),
        ),
        child: StorageImage(path, width: 230),
      ),
    );
  }

  Widget _locationCard(String content, Color textColor, Color sub) {
    final parts = content.substring(4).split(',');
    final lat = parts.isNotEmpty ? parts[0] : '';
    final lng = parts.length > 1 ? parts[1] : '';
    final accent = Theme.of(context).colorScheme.primary;
    return InkWell(
      onTap: () async {
        try {
          await launchUrl(
              Uri.parse('https://www.google.com/maps/search/?api=1&query=$lat,$lng'),
              mode: LaunchMode.externalApplication);
        } catch (_) {
          _toast(tr('تعذر فتح الخرائط', 'Could not open Maps'));
        }
      },
      child: SizedBox(
        width: 220,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            height: 90,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: .15),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Center(child: Icon(Icons.location_on, size: 46, color: Colors.red)),
          ),
          const SizedBox(height: 6),
          Text(tr('الموقع', 'Location'),
              style: TextStyle(fontWeight: FontWeight.w600, color: textColor)),
          Text('$lat, $lng', style: TextStyle(fontSize: 12, color: sub)),
          Text(tr('اضغط للفتح في الخرائط', 'Tap to open in Maps'),
              style: TextStyle(fontSize: 12, color: accent)),
        ]),
      ),
    );
  }

  Widget _fileTile(Msg row, Color textColor, Color sub) {
    final name = (row['content'] as String?) ?? '';
    final lower = name.toLowerCase();
    final isVideo = lower.endsWith('.mp4') || lower.endsWith('.mov') || lower.endsWith('.mkv') || lower.endsWith('.webm');
    return InkWell(
      onTap: () async {
        try {
          final url = await _signedUrl(row['media_url'] as String);
          await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
        } catch (_) {
          _toast(tr('تعذر فتح الملف', 'Could not open the file'));
        }
      },
      child: SizedBox(
        width: 220,
        child: Row(children: [
          Icon(isVideo ? Icons.play_circle_fill : Icons.insert_drive_file, size: 36, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(name.isEmpty ? tr('ملف', 'File') : name,
                maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: textColor)),
          ),
        ]),
      ),
    );
  }

  Widget _banner() {
    final editing = _editing != null;
    final m = editing ? _editing! : _replyTo!;
    final accent = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 2, 4, 6),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsetsDirectional.fromSTEB(10, 6, 4, 6),
          decoration: BoxDecoration(
            color: KColors.field(context),
            border: BorderDirectional(start: BorderSide(color: accent, width: 4)),
          ),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(editing ? tr('تعديل الرسالة', 'Editing message')
                        : (m['sender_id'] == _myId ? tr('أنت', 'You') : (_names[m['sender_id']] ?? '')),
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: accent)),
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

  String _mmss(int s) => '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';

  Widget _composer() {
    final accent = Theme.of(context).colorScheme.primary;
    Widget inner;
    if (_iBlocked) {
      inner = Padding(
        padding: const EdgeInsets.all(8),
        child: Row(children: [
          Expanded(child: Text(tr('لقد حظرت جهة الاتصال هذه', 'You blocked this contact'))),
          TextButton(onPressed: _toggleBlock, child: Text(tr('إلغاء الحظر', 'Unblock'))),
        ]),
      );
    } else if (_recording) {
      inner = Row(children: [
        IconButton(
            onPressed: () => _stopRecord(send: false),
            icon: const Icon(Icons.delete_outline, color: Colors.red, size: 26)),
        Expanded(
          child: Container(
            height: 46,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: KColors.card(context),
              borderRadius: BorderRadius.circular(23),
              border: Border.all(color: KColors.sep(context)),
            ),
            child: Row(children: [
              const _PulsingDot(),
              const SizedBox(width: 8),
              Text(_mmss(_recSecs), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(width: 12),
              Expanded(
                child: SizedBox(
                  height: 30,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      for (final v in _amps)
                        Container(
                          width: 3,
                          height: 4 + 22 * v,
                          margin: const EdgeInsets.symmetric(horizontal: 1),
                          decoration: BoxDecoration(
                              color: accent, borderRadius: BorderRadius.circular(2)),
                        ),
                    ],
                  ),
                ),
              ),
            ]),
          ),
        ),
        const SizedBox(width: 6),
        IconButton.filled(
          onPressed: () => _stopRecord(send: true),
          style: IconButton.styleFrom(backgroundColor: accent, foregroundColor: Colors.white),
          icon: const Icon(Icons.send_rounded),
        ),
      ]);
    } else {
      inner = Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        if (_editing == null)
          IconButton(onPressed: _attachSheet, icon: Icon(Icons.add, color: accent, size: 28)),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: TextField(
              controller: _message,
              focusNode: _inputFocus,
              minLines: 1,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: KayfyText.messageHint,
                isDense: true,
                filled: true,
                fillColor: KColors.card(context),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(20),
                    borderSide: BorderSide(color: KColors.sep(context))),
                enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(20),
                    borderSide: BorderSide(color: KColors.sep(context))),
                suffixIcon: IconButton(
                  onPressed: _toggleEmoji,
                  icon: Icon(_showEmoji ? Icons.keyboard_alt_outlined : Icons.emoji_emotions_outlined,
                      color: KColors.sub(context)),
                ),
              ),
            ),
          ),
        ),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _message,
          builder: (context, v, _) {
            final hasText = v.text.trim().isNotEmpty;
            if (hasText || _editing != null) {
              return IconButton.filled(
                onPressed: _sending ? null : _send,
                style: IconButton.styleFrom(backgroundColor: accent, foregroundColor: Colors.white),
                icon: _sending
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : Icon(_editing != null ? Icons.check_rounded : Icons.send_rounded),
              );
            }
            return IconButton(
              onPressed: _sending ? null : _startRecord,
              icon: Icon(Icons.mic, color: accent, size: 28),
            );
          },
        ),
      ]);
    }
    return Container(
      color: KColors.bar(context),
      child: SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (_replyTo != null || _editing != null) _banner(),
          inner,
          if (_showEmoji) _emojiPanel(),
        ]),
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
    final accent = Theme.of(context).colorScheme.primary;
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
                        color: active ? accent.withValues(alpha: .2) : null,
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

class _PulsingDot extends StatefulWidget {
  const _PulsingDot();
  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 800))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: Tween<double>(begin: .25, end: 1).animate(_c),
        child: const Icon(Icons.fiber_manual_record, color: Colors.red, size: 16),
      );
}

class _VoiceBubble extends StatefulWidget {
  const _VoiceBubble({
    required this.seed,
    required this.url,
    required this.secs,
    required this.color,
    required this.textColor,
  });
  final String seed;
  final Future<String> url;
  final int secs;
  final Color color;
  final Color textColor;

  @override
  State<_VoiceBubble> createState() => _VoiceBubbleState();
}

class _VoiceBubbleState extends State<_VoiceBubble> {
  final _player = AudioPlayer();
  final List<StreamSubscription<dynamic>> _subs = [];
  late final List<double> _bars = _makeBars(widget.seed);
  bool _playing = false;
  bool _started = false;
  double _rate = 1.0;
  Duration _pos = Duration.zero;
  Duration? _dur;

  static List<double> _makeBars(String seed) {
    final rnd = Random(seed.hashCode);
    final out = <double>[];
    var last = .5;
    for (var i = 0; i < 32; i++) {
      last = (last * .5 + rnd.nextDouble() * .5 + .15).clamp(.2, 1.0).toDouble();
      out.add(last);
    }
    return out;
  }

  @override
  void initState() {
    super.initState();
    _subs.add(_player.onPlayerStateChanged.listen((s) {
      if (mounted) setState(() => _playing = s == PlayerState.playing);
    }));
    _subs.add(_player.onPositionChanged.listen((d) {
      if (mounted) setState(() => _pos = d);
    }));
    _subs.add(_player.onDurationChanged.listen((d) {
      if (mounted) setState(() => _dur = d);
    }));
    _subs.add(_player.onPlayerComplete.listen((_) {
      if (mounted) setState(() { _started = false; _pos = Duration.zero; _playing = false; });
    }));
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _player.dispose();
    super.dispose();
  }

  int get _total => (_dur?.inSeconds ?? widget.secs).clamp(1, 36000).toInt();

  Future<void> _toggle() async {
    try {
      if (_playing) {
        await _player.pause();
      } else if (_started) {
        await _player.resume();
      } else {
        final u = await widget.url;
        _started = true;
        try {
          // Keep a copy on the device so the voice message also plays offline.
          final file = await DefaultCacheManager().getSingleFile(u, key: widget.seed);
          await _player.play(DeviceFileSource(file.path));
        } catch (_) {
          await _player.play(UrlSource(u));
        }
        await _player.setPlaybackRate(_rate);
      }
    } catch (_) {}
  }

  Future<void> _cycleRate() async {
    final next = _rate == 1.0 ? 1.5 : (_rate == 1.5 ? 2.0 : 1.0);
    setState(() => _rate = next);
    try {
      await _player.setPlaybackRate(next);
    } catch (_) {}
  }

  Future<void> _seek(double fraction) async {
    if (!_started) return;
    try {
      await _player.seek(Duration(milliseconds: (fraction.clamp(0.0, 1.0) * _total * 1000).round()));
    } catch (_) {}
  }

  String _fmt(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final value = (_pos.inMilliseconds / (_total * 1000)).clamp(0.0, 1.0).toDouble();
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final idle = widget.textColor.withValues(alpha: .28);
    final sub = widget.textColor.withValues(alpha: .65);
    return SizedBox(
      width: 232,
      child: Row(children: [
        GestureDetector(
          onTap: _toggle,
          child: CircleAvatar(
            radius: 21,
            backgroundColor: widget.color,
            child: Icon(_playing ? Icons.pause : Icons.play_arrow, color: Colors.white, size: 26),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            LayoutBuilder(builder: (context, box) {
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) {
                  final f = d.localPosition.dx / box.maxWidth;
                  _seek(rtl ? 1 - f : f);
                },
                child: SizedBox(
                  height: 30,
                  child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                    for (var i = 0; i < _bars.length; i++)
                      Expanded(
                        child: Center(
                          child: Container(
                            width: 3,
                            height: 5 + 22 * _bars[i],
                            decoration: BoxDecoration(
                              color: (i / _bars.length) < value ? widget.color : idle,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ),
                  ]),
                ),
              );
            }),
            const SizedBox(height: 2),
            Row(children: [
              Text(_started ? _fmt(_pos.inSeconds) : _fmt(widget.secs),
                  style: TextStyle(fontSize: 12, color: sub)),
              const Spacer(),
              if (_started)
                GestureDetector(
                  onTap: _cycleRate,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                    decoration: BoxDecoration(
                      color: widget.color.withValues(alpha: .18),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text('${_rate == _rate.roundToDouble() ? _rate.toInt() : _rate}x',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: widget.color)),
                  ),
                ),
            ]),
          ]),
        ),
      ]),
    );
  }
}
