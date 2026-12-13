import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app_preferences.dart';
import 'errors.dart';
import 'local_db.dart';

/// The conversation currently open on screen (so we do not show banners for it).
class ActiveChat {
  static String? id;
}

class ChatService {
  static SupabaseClient get _c => Supabase.instance.client;
  static String get me => _c.auth.currentUser!.id;

  /// Bumps whenever the offline outbox changes (screens listen to refresh).
  static final ValueNotifier<int> outboxTick = ValueNotifier<int>(0);
  static bool _flushing = false;

  /// Chats from the server (and saved on the device); falls back to the saved copy offline.
  static Future<List<Map<String, dynamic>>> loadChats() async {
    try {
      final fresh = await fetchChats();
      await LocalDb.saveChats(me, fresh);
      return fresh;
    } catch (e) {
      final cached = await LocalDb.loadChats(me);
      if (cached.isNotEmpty) return cached;
      rethrow;
    }
  }

  /// Sends messages that were written while offline. Safe to call often.
  static Future<void> flushOutbox() async {
    if (_flushing) return;
    _flushing = true;
    try {
      final rows = await LocalDb.pendingFor(null);
      for (final r in rows) {
        try {
          await _c.from('messages').insert(Map<String, dynamic>.from(r['payload'] as Map));
          await LocalDb.removePending(r['local_id'] as String);
          outboxTick.value++;
        } catch (e) {
          if (isNetworkError(e)) break;
          // Permanent failure (for example the sender was blocked): drop it.
          await LocalDb.removePending(r['local_id'] as String);
          outboxTick.value++;
        }
      }
    } finally {
      _flushing = false;
    }
  }

  static Future<List<Map<String, dynamic>>> fetchChats() async {
    final mem = await _c
        .from('conversation_members')
        .select('conversation_id, pinned, muted, archived, last_read_at')
        .eq('user_id', me);
    if (mem.isEmpty) return [];
    final byId = {for (final m in mem) m['conversation_id'] as String: m};
    final chats = await _c
        .from('conversations')
        .select('id, kind, title, avatar_url, updated_at')
        .inFilter('id', byId.keys.toList());
    final items =
        await Future.wait(chats.map((c) => _enrich(c, byId[c['id'] as String]!)));
    items.sort((a, b) {
      if (a['pinned'] != b['pinned']) return (a['pinned'] as bool) ? -1 : 1;
      return (b['sort'] as String).compareTo(a['sort'] as String);
    });
    return items;
  }

  static Future<Map<String, dynamic>> _enrich(
      Map<String, dynamic> chat, Map<String, dynamic> m) async {
    final peerF = peerOf(chat);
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

  static Future<Map<String, dynamic>?> _lastMessage(String id) async {
    final rows = await _c
        .from('messages')
        .select('content, message_type, sender_id, created_at')
        .eq('conversation_id', id)
        .isFilter('deleted_at', null)
        .order('created_at', ascending: false)
        .limit(1);
    return rows.isEmpty ? null : rows.first;
  }

  static Future<int> _unread(String id, String since) async {
    final res = await _c
        .from('messages')
        .select('id')
        .eq('conversation_id', id)
        .neq('sender_id', me)
        .gt('created_at', since)
        .isFilter('deleted_at', null)
        .count(CountOption.exact);
    return res.count;
  }

  /// Title / peer / avatar for a conversation row (direct chats use the other person).
  static Future<Map<String, String?>> peerOf(Map<String, dynamic> chat) async {
    if (chat['kind'] == 'group' || chat['title'] != null) {
      return {
        'title': (chat['title'] as String?) ?? tr('مجموعة', 'Group'),
        'peer_id': null,
        'avatar': chat['avatar_url'] as String?,
      };
    }
    final members = await _c
        .from('conversation_members')
        .select('user_id')
        .eq('conversation_id', chat['id'] as String);
    final otherIds =
        members.map((e) => e['user_id'] as String).where((id) => id != me).toList();
    if (otherIds.isEmpty) {
      return {'title': tr('محادثة جديدة', 'New chat'), 'peer_id': null, 'avatar': null};
    }
    final profile = await _c
        .from('profiles')
        .select('display_name, username, avatar_url')
        .eq('id', otherIds.first)
        .maybeSingle();
    if (profile == null) {
      return {'title': tr('مستخدم', 'User'), 'peer_id': otherIds.first, 'avatar': null};
    }
    final name = (profile['display_name'] as String?)?.trim() ?? '';
    await LocalDb.putJson('profile:${otherIds.first}', {...profile, 'id': otherIds.first});
    return {
      'title': name.isNotEmpty ? name : '@${profile['username'] ?? 'user'}',
      'peer_id': otherIds.first,
      'avatar': profile['avatar_url'] as String?,
    };
  }

  static Future<Map<String, String?>?> conversationInfo(String id) async {
    final chat = await _c
        .from('conversations')
        .select('id, kind, title, avatar_url')
        .eq('id', id)
        .maybeSingle();
    if (chat == null) return null;
    final p = await peerOf(chat);
    return {...p, 'kind': chat['kind'] as String?};
  }

  static String previewOf(Map<String, dynamic> m) {
    switch (m['message_type']) {
      case 'image':
        return tr('📷 صورة', '📷 Photo');
      case 'audio':
        return tr('🎤 رسالة صوتية', '🎤 Voice message');
      case 'file':
        final n = (m['content'] as String?) ?? '';
        return '📎 ${n.isEmpty ? tr('ملف', 'File') : n}';
      default:
        final t = (m['content'] as String?) ?? '';
        if (t.startsWith('geo:')) return tr('📍 موقع', '📍 Location');
        return t;
    }
  }
}
