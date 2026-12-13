import 'package:supabase_flutter/supabase_flutter.dart';

/// Signed links for private chat media. When offline we still return a stable
/// placeholder link so images that were already downloaded show from the device cache.
class MediaService {
  static final Map<String, ({DateTime at, Future<String> url})> _urls = {};

  static Future<String> url(String path) {
    final hit = _urls[path];
    if (hit != null && DateTime.now().difference(hit.at).inMinutes < 50) return hit.url;
    final f = () async {
      try {
        return await Supabase.instance.client.storage
            .from('chat-media')
            .createSignedUrl(path, 3600);
      } catch (_) {
        _urls.remove(path);
        return 'https://kayfy.offline/$path';
      }
    }();
    _urls[path] = (at: DateTime.now(), url: f);
    return f;
  }
}
