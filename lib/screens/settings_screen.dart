import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app_preferences.dart';
import '../services/backup_service.dart';
import '../services/errors.dart';
import '../services/local_db.dart';
import '../services/push_service.dart';
import '../widgets/avatar.dart';
import '../widgets/glass.dart';
import 'settings_extras.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  SupabaseClient get _client => Supabase.instance.client;

  void _toast(BuildContext context, String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _logout(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('تسجيل الخروج؟', 'Log out?')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('خروج', 'Log out'))),
        ],
      ),
    );
    if (ok != true) return;
    await PushService.unregister();
    await LocalDb.clearAll();
    await _client.auth.signOut();
  }

  Future<void> _changePassword(BuildContext context) async {
    final a = TextEditingController();
    final b = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('تغيير كلمة المرور', 'Change password')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: a,
              obscureText: true,
              decoration: InputDecoration(hintText: tr('كلمة المرور الجديدة', 'New password'))),
          const SizedBox(height: 10),
          TextField(
              controller: b,
              obscureText: true,
              decoration: InputDecoration(hintText: tr('أعد كتابتها', 'Repeat it'))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('حفظ', 'Save'))),
        ],
      ),
    );
    final p1 = a.text;
    final p2 = b.text;
    a.dispose();
    b.dispose();
    if (ok != true || !context.mounted) return;
    if (p1.length < 6) {
      _toast(context, tr('كلمة المرور 6 أحرف على الأقل', 'Password must be at least 6 characters'));
      return;
    }
    if (p1 != p2) {
      _toast(context, tr('كلمتا المرور غير متطابقتين', 'Passwords do not match'));
      return;
    }
    try {
      await _client.auth.updateUser(UserAttributes(password: p1));
      if (context.mounted) _toast(context, tr('تم تغيير كلمة المرور', 'Password changed'));
    } catch (_) {
      if (context.mounted) _toast(context, tr('تعذر تغيير كلمة المرور', 'Could not change the password'));
    }
  }

  Future<void> _backup(BuildContext context) async {
    _toast(context, tr('جارٍ تجهيز النسخة الاحتياطية...', 'Preparing your backup...'));
    try {
      final path = await BackupService.exportToDevice();
      if (!context.mounted) return;
      _toast(context, path == null
          ? tr('تم الإلغاء', 'Cancelled')
          : tr('تم حفظ النسخة الاحتياطية على الجهاز', 'Backup saved to your device'));
    } catch (e) {
      if (context.mounted) {
        _toast(context, friendlyError(e,
            fallbackAr: 'تعذر إنشاء النسخة الاحتياطية', fallbackEn: 'Could not create the backup'));
      }
    }
  }

  Future<void> _setLastSeen(bool v) async {
    await KayfyPreferences.instance.setShowLastSeen(v);
    try {
      await _client.from('profiles').update({
        'show_last_seen': v,
        'last_seen_at': v ? DateTime.now().toUtc().toIso8601String() : null,
      }).eq('id', _client.auth.currentUser!.id);
    } catch (_) {}
  }

  static const _accents = [
    Color(0xFF00A884), Color(0xFF2F7DF6), Color(0xFF8E5BD6),
    Color(0xFFE5484D), Color(0xFFF08A24), Color(0xFF0EA5A4),
  ];

  Widget _segmented(BuildContext context, List<String> labels, int selected, void Function(int) onTap) {
    final accent = Theme.of(context).colorScheme.primary;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: KColors.field(context), borderRadius: BorderRadius.circular(10)),
      child: Row(children: [
        for (var i = 0; i < labels.length; i++)
          Expanded(
            child: GestureDetector(
              onTap: () => onTap(i),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: i == selected ? accent : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                alignment: Alignment.center,
                child: Text(labels[i],
                    style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: i == selected ? Colors.white : KColors.sub(context))),
              ),
            ),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = KayfyPreferences.instance;
    return ColoredBox(
      color: KColors.grouped(context),
      child: SafeArea(
        bottom: false,
        child: AnimatedBuilder(
          animation: p,
          builder: (context, _) {
            final email = _client.auth.currentUser?.email ?? '';
            return ListView(padding: const EdgeInsets.only(bottom: 30), children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                child: Text(tr('الإعدادات', 'Settings'),
                    style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700)),
              ),
              const Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 22), child: _ProfileCard()),
              KSection(title: tr('الحساب', 'Account'), children: [
                KRow(icon: Icons.mail_outline, title: tr('البريد الإلكتروني', 'Email'), subtitle: email),
                KRow(
                  icon: Icons.lock_outline,
                  title: tr('تغيير كلمة المرور', 'Change password'),
                  color: const Color(0xFF8E5BD6),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _changePassword(context),
                ),
                KRow(
                  icon: Icons.logout,
                  title: tr('تسجيل الخروج', 'Log out'),
                  destructive: true,
                  onTap: () => _logout(context),
                ),
              ]),
              KSection(
                title: tr('الخصوصية', 'Privacy'),
                footer: tr('إذا أخفيت آخر ظهور فلن ترى آخر ظهور الآخرين أيضًا.',
                    'If you hide your last seen, you will not see others\' either.'),
                children: [
                  KRow(
                    icon: Icons.visibility_outlined,
                    title: tr('إظهار آخر ظهور', 'Show last seen'),
                    color: const Color(0xFF2F7DF6),
                    trailing: Switch(value: p.showLastSeen, onChanged: _setLastSeen),
                  ),
                  KRow(
                    icon: Icons.block,
                    title: tr('جهات الاتصال المحظورة', 'Blocked contacts'),
                    color: const Color(0xFFE5484D),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context)
                        .push(MaterialPageRoute(builder: (_) => const BlockedScreen())),
                  ),
                ],
              ),
              KSection(title: tr('المحادثات', 'Chats'), children: [
                KRow(
                  icon: Icons.wallpaper,
                  title: tr('خلفية المحادثة', 'Chat wallpaper'),
                  color: const Color(0xFF0EA5A4),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context)
                      .push(MaterialPageRoute(builder: (_) => const WallpaperScreen())),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr('حجم الخط', 'Text size')),
                    Row(children: [
                      const Text('A', style: TextStyle(fontSize: 13)),
                      Expanded(
                        child: Slider(
                          value: p.textScale,
                          min: .85,
                          max: 1.3,
                          divisions: 9,
                          onChanged: (v) => p.setTextScale(v),
                        ),
                      ),
                      const Text('A', style: TextStyle(fontSize: 22)),
                    ]),
                  ]),
                ),
              ]),
              KSection(
                title: tr('البيانات والتخزين', 'Data & storage'),
                footer: tr('الرسائل محفوظة على جهازك وتظهر بدون إنترنت. النسخة الاحتياطية ملف JSON يحفظ كل محادثاتك.',
                    'Messages are saved on your device and work offline. The backup is a JSON file with all your chats.'),
                children: [
                  KRow(
                    icon: Icons.download_for_offline_outlined,
                    title: tr('نسخة احتياطية للمحادثات', 'Back up chats to this device'),
                    color: const Color(0xFF1FA855),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _backup(context),
                  ),
                ],
              ),
              KSection(
                title: tr('الإشعارات', 'Notifications'),
                footer: tr('الإشعارات خارج التطبيق تحتاج إعداد Firebase (انظر الدليل).',
                    'Notifications while the app is closed need Firebase setup (see the guide).'),
                children: [
                  KRow(
                    icon: Icons.notifications_none,
                    title: tr('إشعارات داخل التطبيق', 'In-app banners'),
                    color: const Color(0xFFF08A24),
                    trailing: Switch(value: p.banners, onChanged: p.setBanners),
                  ),
                ],
              ),
              KSection(title: tr('المظهر', 'Appearance'), children: [
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: _segmented(
                    context,
                    [tr('فاتح', 'Light'), tr('داكن', 'Dark')],
                    p.themeMode == ThemeMode.dark ? 1 : 0,
                    (i) => p.setTheme(i == 1 ? ThemeMode.dark : ThemeMode.light),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    for (final c in _accents)
                      GestureDetector(
                        onTap: () => p.setSeedColor(c),
                        child: CircleAvatar(
                          radius: 17,
                          backgroundColor: c,
                          child: p.seedColor.toARGB32() == c.toARGB32()
                              ? const Icon(Icons.check, color: Colors.white, size: 18)
                              : null,
                        ),
                      ),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: _segmented(
                    context,
                    const ['العربية', 'English'],
                    p.isArabic ? 0 : 1,
                    (i) => p.setLanguage(i == 0 ? 'ar' : 'en'),
                  ),
                ),
              ]),
              KSection(title: tr('حول', 'About'), children: [
                KRow(
                  icon: Icons.info_outline,
                  title: 'Kayfy',
                  subtitle: tr('الإصدار 2.0', 'Version 2.0'),
                  color: const Color(0xFF667781),
                ),
              ]),
            ]);
          },
        ),
      ),
    );
  }
}

class _ProfileCard extends StatefulWidget {
  const _ProfileCard();
  @override
  State<_ProfileCard> createState() => _ProfileCardState();
}

class _ProfileCardState extends State<_ProfileCard> {
  SupabaseClient get _client => Supabase.instance.client;
  String get _myId => _client.auth.currentUser!.id;
  Map<String, dynamic>? _profile;
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // Saved copy first (works without internet), then refresh from the server.
    final cached = await LocalDb.getJson('profile:$_myId');
    if (cached is Map && mounted && _profile == null) {
      setState(() => _profile = Map<String, dynamic>.from(cached));
    }
    try {
      final p = await _client
          .from('profiles')
          .select('display_name, username, avatar_url, bio')
          .eq('id', _myId)
          .maybeSingle();
      if (p != null) await LocalDb.putJson('profile:$_myId', p);
      if (mounted) setState(() => _profile = p ?? _profile ?? {});
    } catch (_) {
      if (mounted && _profile == null) setState(() => _profile = {});
    }
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _pickAvatar() async {
    final x = await ImagePicker().pickImage(
        source: ImageSource.gallery, imageQuality: 80, maxWidth: 800, maxHeight: 800);
    if (x == null) return;
    setState(() => _uploading = true);
    try {
      final path = '$_myId/${DateTime.now().microsecondsSinceEpoch}.jpg';
      await _client.storage.from('avatars').upload(path, File(x.path),
          fileOptions: const FileOptions(contentType: 'image/jpeg'));
      final url = _client.storage.from('avatars').getPublicUrl(path);
      await _client.from('profiles').update({'avatar_url': url}).eq('id', _myId);
      await _load();
    } catch (_) {
      _toast(tr('تعذر رفع الصورة', 'Could not upload the photo'));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _edit({
    required String title,
    required String column,
    required String initial,
    required int maxLength,
    required bool mustFill,
    int maxLines = 1,
  }) async {
    final controller = TextEditingController(text: initial);
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: maxLength,
          minLines: 1,
          maxLines: maxLines,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('إلغاء', 'Cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, controller.text.trim()),
              child: Text(tr('حفظ', 'Save'))),
        ],
      ),
    );
    controller.dispose();
    if (value == null || value == initial) return;
    if (mustFill && value.length < 2) {
      _toast(tr('الاسم قصير جدًا', 'Name is too short'));
      return;
    }
    try {
      await _client.from('profiles').update({column: value}).eq('id', _myId);
      await _load();
    } catch (_) {
      _toast(tr('تعذر الحفظ', 'Could not save'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _profile;
    if (p == null) {
      return const Padding(
          padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
    }
    final scheme = Theme.of(context).colorScheme;
    final name = (p['display_name'] as String?)?.trim() ?? '';
    final username = p['username'] as String? ?? '';
    final bio = (p['bio'] as String?)?.trim() ?? '';
    return Glass(
      radius: 24,
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(children: [
        GestureDetector(
          onTap: _uploading ? null : _pickAvatar,
          child: Stack(children: [
            KAvatar(url: p['avatar_url'] as String?, name: name, radius: 52, framed: true),
            Positioned(
              bottom: 0,
              right: 0,
              child: CircleAvatar(
                radius: 16,
                backgroundColor: scheme.primary,
                child: _uploading
                    ? SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2, color: scheme.onPrimary))
                    : Icon(Icons.camera_alt, size: 16, color: scheme.onPrimary),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        ListTile(
          leading: const Icon(Icons.person_outline),
          title: Text(tr('الاسم', 'Name')),
          subtitle: Text(name.isEmpty ? tr('أضف اسمك', 'Add your name') : name),
          trailing: const Icon(Icons.edit_outlined, size: 20),
          onTap: () => _edit(
              title: tr('تعديل الاسم', 'Edit name'),
              column: 'display_name',
              initial: name,
              maxLength: 80,
              mustFill: true),
        ),
        ListTile(
          leading: const Icon(Icons.info_outline),
          title: Text(tr('نبذة', 'About')),
          subtitle: Text(bio.isEmpty ? tr('أضف نبذة عنك', 'Add something about you') : bio),
          trailing: const Icon(Icons.edit_outlined, size: 20),
          onTap: () => _edit(
              title: tr('تعديل النبذة', 'Edit about'),
              column: 'bio',
              initial: bio,
              maxLength: 160,
              mustFill: false,
              maxLines: 3),
        ),
        ListTile(
          leading: const Icon(Icons.alternate_email),
          title: Text(tr('اسم المستخدم', 'Username')),
          subtitle: Text(username.isEmpty ? '-' : '@$username'),
        ),
      ]),
    );
  }
}
