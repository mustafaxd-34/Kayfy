import 'dart:convert';
import 'package:sqflite/sqflite.dart';

/// On-device copy of chats and messages so the app works without internet.
class LocalDb {
  static Database? _db;

  static Future<Database> get _d async => _db ??= await _open();

  static Future<Database> _open() async {
    final path = '${await getDatabasesPath()}/kayfy_local.db';
    return openDatabase(
      path,
      version: 2,
      onUpgrade: (d, oldV, newV) async {
        if (oldV < 2) {
          await d.execute('CREATE TABLE IF NOT EXISTS kv (k TEXT PRIMARY KEY, v TEXT NOT NULL)');
        }
      },
      onCreate: (d, v) async {
        await d.execute('CREATE TABLE kv (k TEXT PRIMARY KEY, v TEXT NOT NULL)');
        await d.execute(
            'CREATE TABLE messages (id TEXT PRIMARY KEY, conversation_id TEXT NOT NULL, created_at TEXT NOT NULL, json TEXT NOT NULL)');
        await d.execute('CREATE INDEX idx_messages_conv ON messages(conversation_id, created_at)');
        await d.execute(
            'CREATE TABLE chats (user_id TEXT NOT NULL, id TEXT NOT NULL, json TEXT NOT NULL, PRIMARY KEY (user_id, id))');
        await d.execute(
            'CREATE TABLE outbox (local_id TEXT PRIMARY KEY, conversation_id TEXT NOT NULL, created_at TEXT NOT NULL, json TEXT NOT NULL)');
        await d.execute('CREATE TABLE hidden (message_id TEXT PRIMARY KEY)');
      },
    );
  }

  // ------------------------------------------------------------ messages

  static Future<void> saveMessages(List<Map<String, dynamic>> rows) async {
    if (rows.isEmpty) return;
    try {
      final d = await _d;
      final batch = d.batch();
      for (final r in rows) {
        final id = r['id'] as String;
        if (r['deleted_at'] != null) {
          batch.delete('messages', where: 'id = ?', whereArgs: [id]);
        } else {
          batch.insert(
            'messages',
            {
              'id': id,
              'conversation_id': r['conversation_id'] as String,
              'created_at': r['created_at'] as String,
              'json': jsonEncode(r),
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }
      await batch.commit(noResult: true);
    } catch (_) {}
  }

  static Future<List<Map<String, dynamic>>> messagesFor(String conversationId) async {
    try {
      final d = await _d;
      final rows = await d.query('messages',
          where: 'conversation_id = ?',
          whereArgs: [conversationId],
          orderBy: 'created_at ASC');
      return rows
          .map((r) => Map<String, dynamic>.from(jsonDecode(r['json'] as String) as Map))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<int> messageCount() async {
    try {
      final d = await _d;
      return Sqflite.firstIntValue(await d.rawQuery('SELECT COUNT(*) FROM messages')) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  // --------------------------------------------------------------- chats

  static Future<void> saveChats(String userId, List<Map<String, dynamic>> chats) async {
    try {
      final d = await _d;
      final batch = d.batch();
      batch.delete('chats', where: 'user_id = ?', whereArgs: [userId]);
      for (final c in chats) {
        batch.insert('chats', {'user_id': userId, 'id': c['id'] as String, 'json': jsonEncode(c)});
      }
      await batch.commit(noResult: true);
    } catch (_) {}
  }

  static Future<List<Map<String, dynamic>>> loadChats(String userId) async {
    try {
      final d = await _d;
      final rows = await d.query('chats', where: 'user_id = ?', whereArgs: [userId]);
      final list = rows
          .map((r) => Map<String, dynamic>.from(jsonDecode(r['json'] as String) as Map))
          .toList();
      list.sort((a, b) {
        if (a['pinned'] != b['pinned']) return (a['pinned'] == true) ? -1 : 1;
        return ((b['sort'] as String?) ?? '').compareTo((a['sort'] as String?) ?? '');
      });
      return list;
    } catch (_) {
      return [];
    }
  }

  // -------------------------------------------------------------- outbox

  static Future<void> addPending(String conversationId, Map<String, dynamic> payload) async {
    final d = await _d;
    final localId = DateTime.now().microsecondsSinceEpoch.toString();
    await d.insert('outbox', {
      'local_id': localId,
      'conversation_id': conversationId,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'json': jsonEncode(payload),
    });
  }

  static Future<List<Map<String, dynamic>>> pendingFor(String? conversationId) async {
    try {
      final d = await _d;
      final rows = conversationId == null
          ? await d.query('outbox', orderBy: 'created_at ASC')
          : await d.query('outbox',
              where: 'conversation_id = ?', whereArgs: [conversationId], orderBy: 'created_at ASC');
      return rows
          .map((r) => {
                'local_id': r['local_id'],
                'conversation_id': r['conversation_id'],
                'created_at': r['created_at'],
                'payload': Map<String, dynamic>.from(jsonDecode(r['json'] as String) as Map),
              })
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> removePending(String localId) async {
    try {
      final d = await _d;
      await d.delete('outbox', where: 'local_id = ?', whereArgs: [localId]);
    } catch (_) {}
  }

  // ------------------------------------------------------- key / value

  static Future<void> putJson(String key, Object value) async {
    try {
      final d = await _d;
      await d.insert('kv', {'k': key, 'v': jsonEncode(value)},
          conflictAlgorithm: ConflictAlgorithm.replace);
    } catch (_) {}
  }

  static Future<dynamic> getJson(String key) async {
    try {
      final d = await _d;
      final rows = await d.query('kv', where: 'k = ?', whereArgs: [key]);
      if (rows.isEmpty) return null;
      return jsonDecode(rows.first['v'] as String);
    } catch (_) {
      return null;
    }
  }

  // -------------------------------------------------------------- hidden

  static Future<void> saveHidden(Set<String> ids) async {
    try {
      final d = await _d;
      final batch = d.batch();
      batch.delete('hidden');
      for (final id in ids) {
        batch.insert('hidden', {'message_id': id});
      }
      await batch.commit(noResult: true);
    } catch (_) {}
  }

  static Future<Set<String>> loadHidden() async {
    try {
      final d = await _d;
      final rows = await d.query('hidden');
      return rows.map((r) => r['message_id'] as String).toSet();
    } catch (_) {
      return {};
    }
  }

  static Future<void> clearAll() async {
    try {
      final d = await _d;
      await d.delete('messages');
      await d.delete('chats');
      await d.delete('outbox');
      await d.delete('hidden');
      await d.delete('kv');
    } catch (_) {}
  }
}
