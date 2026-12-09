import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'chat_service.dart';
import 'local_db.dart';

/// Exports all chats to a JSON file saved on the phone.
class BackupService {
  static SupabaseClient get _c => Supabase.instance.client;

  /// Returns the saved path, or null if the user cancelled the save dialog.
  static Future<String?> exportToDevice() async {
    final me = _c.auth.currentUser!;
    final chats = await ChatService.loadChats(); // server, or the copy on the device
    final hidden = await _hiddenIds(me.id);

    // Messages per chat: server first (all pages), local copy if offline.
    final messagesByChat = <String, List<Map<String, dynamic>>>{};
    for (final chat in chats) {
      final id = chat['id'] as String;
      messagesByChat[id] = await _messagesOf(id);
    }

    final senderIds = <String>{
      for (final list in messagesByChat.values) for (final m in list) m['sender_id'] as String,
    }.toList();
    final names = <String, String>{};
    if (senderIds.isNotEmpty) {
      try {
        final ps = await _c.from('profiles').select('id, display_name, username').inFilter('id', senderIds);
        for (final p in ps) {
          final n = (p['display_name'] as String?)?.trim() ?? '';
          names[p['id'] as String] = n.isNotEmpty ? n : '@${p['username'] ?? ''}';
        }
      } catch (_) {}
    }

    final out = {
      'app': 'Kayfy',
      'format_version': 1,
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'user': {'id': me.id, 'email': me.email},
      'chats': [
        for (final chat in chats)
          {
            'id': chat['id'],
            'title': chat['title'],
            'type': chat['kind'],
            'messages': [
              for (final m in messagesByChat[chat['id']] ?? const <Map<String, dynamic>>[])
                if (!hidden.contains(m['id']))
                  {
                    'id': m['id'],
                    'time': m['created_at'],
                    'from': {'id': m['sender_id'], 'name': names[m['sender_id']] ?? ''},
                    'type': m['message_type'],
                    'text': m['message_type'] == 'text' ? m['content'] : null,
                    'file_name': m['message_type'] == 'file' ? m['content'] : null,
                    'voice_seconds': m['message_type'] == 'audio' ? m['content'] : null,
                    'media_path': m['media_url'],
                    'reply_to': m['reply_to_id'],
                    'edited_at': m['edited_at'],
                  },
            ],
          },
      ],
    };

    final bytes = Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent('  ').convert(out)));
    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
    return FilePicker.platform.saveFile(
      dialogTitle: 'Kayfy backup',
      fileName: 'kayfy_backup_$stamp.json',
      bytes: bytes,
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
  }

  static Future<Set<String>> _hiddenIds(String userId) async {
    try {
      final rows = await _c.from('message_hidden').select('message_id').eq('user_id', userId);
      return rows.map((r) => r['message_id'] as String).toSet();
    } catch (_) {
      return LocalDb.loadHidden();
    }
  }

  static Future<List<Map<String, dynamic>>> _messagesOf(String conversationId) async {
    try {
      final all = <Map<String, dynamic>>[];
      var from = 0;
      while (true) {
        final page = await _c
            .from('messages')
            .select('id, conversation_id, sender_id, content, message_type, media_url, reply_to_id, created_at, edited_at, deleted_at')
            .eq('conversation_id', conversationId)
            .isFilter('deleted_at', null)
            .order('created_at', ascending: true)
            .range(from, from + 999);
        all.addAll(page);
        if (page.length < 1000) break;
        from += 1000;
      }
      await LocalDb.saveMessages(all);
      return all;
    } catch (_) {
      return LocalDb.messagesFor(conversationId);
    }
  }
}
