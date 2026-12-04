import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app_preferences.dart';
import '../widgets/avatar.dart';
import '../widgets/glass.dart';

/// Contact info page (like WhatsApp): picture, name, username and bio.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key, required this.userId});
  final String userId;

  @override
  Widget build(BuildContext context) {
    return GlassScaffold(
      appBar: glassAppBar(context, title: Text(tr('معلومات جهة الاتصال', 'Contact info'))),
      body: FutureBuilder<Map<String, dynamic>?>(
        future: Supabase.instance.client
            .from('profiles')
            .select('display_name, username, avatar_url, bio')
            .eq('id', userId)
            .maybeSingle(),
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final p = snap.data;
          if (p == null) {
            return Center(child: Text(tr('تعذر تحميل الملف الشخصي', 'Could not load profile')));
          }
          final name = (p['display_name'] as String?)?.trim() ?? '';
          final username = p['username'] as String? ?? '';
          final bio = (p['bio'] as String?)?.trim() ?? '';
          final avatar = p['avatar_url'] as String?;
          final shownName = name.isNotEmpty ? name : '@$username';
          return ListView(
            padding: const EdgeInsets.all(18),
            children: [
              const SizedBox(height: 10),
              Center(
                child: GestureDetector(
                  onTap: (avatar == null || avatar.isEmpty)
                      ? null
                      : () => showDialog(
                            context: context,
                            builder: (_) => Dialog(
                              backgroundColor: Colors.transparent,
                              child: InteractiveViewer(child: Image.network(avatar)),
                            ),
                          ),
                  child: KAvatar(url: avatar, name: shownName, radius: 70),
                ),
              ),
              const SizedBox(height: 16),
              Center(
                child: Text(shownName,
                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
              ),
              if (username.isNotEmpty)
                Center(child: Text('@$username', style: const TextStyle(fontSize: 15))),
              const SizedBox(height: 24),
              Glass(
                radius: 20,
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr('نبذة', 'About'),
                      style: TextStyle(
                          fontSize: 13, color: Theme.of(context).colorScheme.primary)),
                  const SizedBox(height: 6),
                  Text(bio.isEmpty ? tr('لا توجد نبذة', 'No bio yet') : bio,
                      style: const TextStyle(fontSize: 16)),
                ]),
              ),
            ],
          );
        },
      ),
    );
  }
}
