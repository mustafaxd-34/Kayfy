import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app_preferences.dart';
import '../widgets/avatar.dart';
import '../widgets/glass.dart';

class BlockedScreen extends StatefulWidget {
  const BlockedScreen({super.key});

  @override
  State<BlockedScreen> createState() => _BlockedScreenState();
}

class _BlockedScreenState extends State<BlockedScreen> {
  SupabaseClient get _client => Supabase.instance.client;
  late Future<List<Map<String, dynamic>>> _future = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    final me = _client.auth.currentUser!.id;
    final rows = await _client.from('blocks').select('blocked_id').eq('blocker_id', me);
    final ids = rows.map((e) => e['blocked_id'] as String).toList();
    if (ids.isEmpty) return [];
    return await _client
        .from('profiles')
        .select('id, display_name, username, avatar_url')
        .inFilter('id', ids);
  }

  Future<void> _unblock(String id) async {
    try {
      await _client
          .from('blocks')
          .delete()
          .eq('blocker_id', _client.auth.currentUser!.id)
          .eq('blocked_id', id);
    } catch (_) {}
    if (mounted) setState(() => _future = _load());
  }

  @override
  Widget build(BuildContext context) {
    return GlassScaffold(
      appBar: glassAppBar(context, title: Text(tr('جهات الاتصال المحظورة', 'Blocked contacts'))),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _future,
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final items = snap.data!;
          if (items.isEmpty) return Center(child: Text(tr('لا يوجد محظورون', 'No blocked contacts')));
          return ListView(children: [
            for (final p in items)
              ListTile(
                leading: KAvatar(
                    url: p['avatar_url'] as String?,
                    name: ((p['display_name'] as String?) ?? '').isNotEmpty
                        ? p['display_name'] as String
                        : (p['username'] as String? ?? '')),
                title: Text(((p['display_name'] as String?) ?? '').isNotEmpty
                    ? p['display_name'] as String
                    : '@${p['username']}'),
                trailing: TextButton(
                  onPressed: () => _unblock(p['id'] as String),
                  child: Text(tr('إلغاء الحظر', 'Unblock')),
                ),
              ),
          ]);
        },
      ),
    );
  }
}

class WallpaperScreen extends StatelessWidget {
  const WallpaperScreen({super.key});

  Future<void> _pickPhoto(BuildContext context) async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85, maxWidth: 1600);
    if (x == null) return;
    try {
      final dir = await getApplicationDocumentsDirectory();
      final dest = '${dir.path}/wallpaper_${DateTime.now().millisecondsSinceEpoch}.jpg';
      await File(x.path).copy(dest);
      await KayfyPreferences.instance.setWallpaper(dest);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tr('تعذر حفظ الصورة', 'Could not save the photo'))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = KayfyPreferences.instance;
    final accent = Theme.of(context).colorScheme.primary;
    return GlassScaffold(
      grouped: true,
      appBar: glassAppBar(context, title: Text(tr('خلفية المحادثة', 'Chat wallpaper'))),
      body: AnimatedBuilder(
        animation: p,
        builder: (context, _) {
          Widget sample(bool mine, String text) => Align(
                alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  margin: const EdgeInsets.symmetric(vertical: 3, horizontal: 10),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: mine ? KColors.bubbleOut(context) : KColors.bubbleIn(context),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(text, style: TextStyle(color: KColors.bubbleText(context))),
                ),
              );
          Widget tile(String value, Widget preview, String label) {
            final sel = p.wallpaper == value;
            return GestureDetector(
              onTap: () => p.setWallpaper(value),
              child: Column(children: [
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: sel ? accent : KColors.sep(context), width: sel ? 3 : 1),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: SizedBox.expand(child: preview),
                  ),
                ),
                const SizedBox(height: 4),
                Text(label, style: const TextStyle(fontSize: 12)),
              ]),
            );
          }

          final hasPhoto = p.wallpaper.isNotEmpty && !p.wallpaper.startsWith('preset:');
          return ListView(padding: const EdgeInsets.all(16), children: [
            SizedBox(
              height: 190,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: ChatWallpaper(
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    sample(false, tr('مرحبا 👋', 'Hello 👋')),
                    sample(true, tr('هذه خلفية المحادثة', 'This is your chat wallpaper')),
                  ]),
                ),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 330,
              child: GridView.count(
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: 4,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: .62,
                children: [
                  tile('', ColoredBox(color: KColors.chatBg(context)), tr('افتراضي', 'Default')),
                  for (var i = 0; i < kWallpaperPresets.length; i++)
                    tile(
                      'preset:$i',
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: kWallpaperPresets[i]),
                        ),
                      ),
                      '${i + 1}',
                    ),
                  if (hasPhoto && File(p.wallpaper).existsSync())
                    tile(p.wallpaper, Image.file(File(p.wallpaper), fit: BoxFit.cover), tr('صورتي', 'My photo')),
                ],
              ),
            ),
            const SizedBox(height: 10),
            KSection(children: [
              KRow(
                icon: Icons.photo_library,
                title: tr('اختر من المعرض', 'Choose from gallery'),
                color: const Color(0xFF7F66FF),
                onTap: () => _pickPhoto(context),
              ),
            ]),
          ]);
        },
      ),
    );
  }
}
