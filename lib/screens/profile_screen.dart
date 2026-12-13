import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app_preferences.dart';
import '../services/local_db.dart';
import '../widgets/avatar.dart';
import '../widgets/chat_details.dart';
import '../widgets/glass.dart';

/// Contact info page: framed picture, name, username, bio, shared media,
/// starred messages, search and block. Works offline from the saved copy.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.userId, this.conversationId});
  final String userId;
  final String? conversationId;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  SupabaseClient get _client => Supabase.instance.client;
  String get _me => _client.auth.currentUser!.id;

  Map<String, dynamic>? _p;
  bool _failed = false;
  bool _blocked = false;

  @override
  void initState() {
    super.initState();
    _load();
    _loadBlocked();
  }

  Future<void> _load() async {
    final cached = await LocalDb.getJson('profile:${widget.userId}');
    if (cached is Map && mounted && _p == null) {
      setState(() => _p = Map<String, dynamic>.from(cached));
    }
    try {
      final fresh = await _client
          .from('profiles')
          .select('id, display_name, username, avatar_url, bio')
          .eq('id', widget.userId)
          .maybeSingle();
      if (fresh != null) {
        await LocalDb.putJson('profile:${widget.userId}', fresh);
        if (mounted) setState(() => _p = fresh);
      }
    } catch (_) {
      if (mounted && _p == null) setState(() => _failed = true);
    }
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

  void _showPhoto(String url) {
    showDialog(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: Colors.transparent,
        child: InteractiveViewer(child: Image(image: CachedNetworkImageProvider(url))),
      ),
    );
  }

  Widget _infoRow(IconData icon, String label, String value, {Color? color}) {
    return ListTile(
      leading: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
            color: color ?? Theme.of(context).colorScheme.primary, borderRadius: BorderRadius.circular(7)),
        child: Icon(icon, size: 18, color: Colors.white),
      ),
      title: Text(label, style: TextStyle(fontSize: 12.5, color: KColors.sub(context))),
      subtitle: Text(value, style: TextStyle(fontSize: 16, color: Theme.of(context).colorScheme.onSurface)),
      minLeadingWidth: 30,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    return GlassScaffold(
      grouped: true,
      appBar: glassAppBar(context, title: Text(tr('معلومات جهة الاتصال', 'Contact info'))),
      body: p == null
          ? Center(
              child: _failed
                  ? Text(tr('تعذر تحميل الملف الشخصي', 'Could not load profile'))
                  : const CircularProgressIndicator())
          : _content(p),
    );
  }

  Widget _content(Map<String, dynamic> p) {
    final name = (p['display_name'] as String?)?.trim() ?? '';
    final username = p['username'] as String? ?? '';
    final bio = (p['bio'] as String?)?.trim() ?? '';
    final avatar = p['avatar_url'] as String?;
    final shownName = name.isNotEmpty ? name : '@$username';
    final cid = widget.conversationId;
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 18),
      children: [
        Center(
          child: GestureDetector(
            onTap: (avatar == null || avatar.isEmpty) ? null : () => _showPhoto(avatar),
            child: KAvatar(url: avatar, name: shownName, radius: 62, framed: true),
          ),
        ),
        const SizedBox(height: 16),
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(shownName,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w700)),
          ),
        ),
        if (username.isNotEmpty)
          Center(child: Text('@$username', style: TextStyle(fontSize: 15, color: KColors.sub(context)))),
        if (bio.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 10, 32, 0),
            child: Text(bio, textAlign: TextAlign.center, style: TextStyle(color: KColors.sub(context))),
          ),
        const SizedBox(height: 22),
        KSection(title: tr('المعلومات', 'Info'), children: [
          _infoRow(Icons.person_outline, tr('الاسم', 'Name'), name.isNotEmpty ? name : '-'),
          _infoRow(Icons.alternate_email, tr('اسم المستخدم', 'Username'), username.isNotEmpty ? '@$username' : '-',
              color: const Color(0xFF2F7DF6)),
          _infoRow(Icons.info_outline, tr('نبذة', 'About'), bio.isNotEmpty ? bio : tr('لا توجد نبذة', 'No bio yet'),
              color: const Color(0xFFF08A24)),
        ]),
        if (cid != null)
          ChatDetails(
            conversationId: cid,
            title: shownName,
            onSearch: () => Navigator.of(context).pop('search'),
          ),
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
  }
}
