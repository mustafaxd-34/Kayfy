import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app_preferences.dart';
import '../widgets/avatar.dart';
import '../widgets/glass.dart';

/// Contact info page (like WhatsApp): picture, name, username, bio, block.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.userId});
  final String userId;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  SupabaseClient get _client => Supabase.instance.client;
  String get _me => _client.auth.currentUser!.id;

  late final Future<Map<String, dynamic>?> _future = _client
      .from('profiles')
      .select('display_name, username, avatar_url, bio')
      .eq('id', widget.userId)
      .maybeSingle();
  bool _blocked = false;

  @override
  void initState() {
    super.initState();
    _loadBlocked();
  }

  Future<void> _loadBlocked() async {
    if (widget.userId == _me) return;
    try {
      final rows = await _client
          .from('blocks')
          .select('blocked_id')
          .eq('blocker_id', _me)
          .eq('blocked_id', widget.userId);
      if (mounted) setState(() => _blocked = rows.isNotEmpty);
    } catch (_) {}
  }

  Future<void> _toggleBlock() async {
    try {
      if (_blocked) {
        await _client.from('blocks').delete().eq('blocker_id', _me).eq('blocked_id', widget.userId);
      } else {
        await _client.from('blocks').insert({'blocked_id': widget.userId});
      }
      if (mounted) setState(() => _blocked = !_blocked);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tr('تعذر التنفيذ', 'Could not do that'))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return GlassScaffold(
      grouped: true,
      appBar: glassAppBar(context, title: Text(tr('معلومات جهة الاتصال', 'Contact info'))),
      body: FutureBuilder<Map<String, dynamic>?>(
        future: _future,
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
            padding: const EdgeInsets.symmetric(vertical: 18),
            children: [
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
                  child: KAvatar(url: avatar, name: shownName, radius: 64),
                ),
              ),
              const SizedBox(height: 14),
              Center(
                child: Text(shownName,
                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
              ),
              if (username.isNotEmpty)
                Center(child: Text('@$username', style: TextStyle(color: KColors.sub(context)))),
              const SizedBox(height: 22),
              KSection(title: tr('نبذة', 'About'), children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(bio.isEmpty ? tr('لا توجد نبذة', 'No bio yet') : bio,
                        style: const TextStyle(fontSize: 16)),
                  ),
                ),
              ]),
              if (widget.userId != _me)
                KSection(children: [
                  KRow(
                    icon: Icons.block,
                    title: _blocked ? tr('إلغاء الحظر', 'Unblock') : tr('حظر', 'Block'),
                    destructive: !_blocked,
                    onTap: _toggleBlock,
                  ),
                ]),
            ],
          );
        },
      ),
    );
  }
}
