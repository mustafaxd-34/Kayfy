import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Push notifications through Firebase Cloud Messaging.
/// If Firebase is not configured (no google-services.json) everything is skipped silently.
class PushService {
  static bool _ready = false;
  static String? _token;

  static Future<void> init() async {
    try {
      await Firebase.initializeApp();
      _ready = true;
    } catch (_) {
      _ready = false;
    }
  }

  static Future<void> registerForUser() async {
    if (!_ready) return;
    try {
      final m = FirebaseMessaging.instance;
      await m.requestPermission();
      final token = await m.getToken();
      if (token != null) await _save(token);
      m.onTokenRefresh.listen(_save);
    } catch (_) {}
  }

  static Future<void> _save(String token) async {
    final c = Supabase.instance.client;
    final u = c.auth.currentUser;
    if (u == null) return;
    _token = token;
    try {
      await c.from('device_tokens').upsert({
        'token': token,
        'user_id': u.id,
        'platform': 'android',
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'token');
    } catch (_) {}
  }

  static Future<void> unregister() async {
    final t = _token;
    if (!_ready || t == null) return;
    try {
      await Supabase.instance.client.from('device_tokens').delete().eq('token', t);
    } catch (_) {}
  }
}
