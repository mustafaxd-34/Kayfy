import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../widgets/avatar.dart';
import '../app_preferences.dart';
import '../widgets/glass.dart';

class SettingsScreen extends StatelessWidget {
 const SettingsScreen({super.key});
 static const colors=[Color(0xFF073B2E),Color(0xFF2457A6),Color(0xFF6D3FA0),Color(0xFFB34B65),Color(0xFFB36A20),Color(0xFF247D83)];
 @override Widget build(BuildContext context) {
  final p=KayfyPreferences.instance;
  return AnimatedBuilder(animation:p,builder:(context,_)=>GlassScaffold(
   appBar:AppBar(title:Text(KayfyText.settings)),
   body:ListView(padding:const EdgeInsets.all(18),children:[
    const _ProfileCard(),const SizedBox(height:28),
    Text(KayfyText.language,style:Theme.of(context).textTheme.titleMedium),const SizedBox(height:10),
    SegmentedButton<String>(segments:const [ButtonSegment(value:'ar',label:Text('العربية')),ButtonSegment(value:'en',label:Text('English'))],selected:{p.locale.languageCode},onSelectionChanged:(v)=>p.setLanguage(v.first)),
    const SizedBox(height:28),Text(KayfyText.appearance,style:Theme.of(context).textTheme.titleMedium),const SizedBox(height:10),
    SegmentedButton<ThemeMode>(segments:[ButtonSegment(value:ThemeMode.light,label:Text(KayfyText.light),icon:const Icon(Icons.light_mode_outlined)),ButtonSegment(value:ThemeMode.dark,label:Text(KayfyText.dark),icon:const Icon(Icons.dark_mode_outlined))],selected:{p.themeMode},onSelectionChanged:(v)=>p.setTheme(v.first)),
    const SizedBox(height:28),Text(KayfyText.themeColor,style:Theme.of(context).textTheme.titleMedium),const SizedBox(height:14),
    Wrap(spacing:14,runSpacing:14,children:colors.map((c)=>InkWell(onTap:()=>p.setSeedColor(c),borderRadius:BorderRadius.circular(30),child:CircleAvatar(radius:23,backgroundColor:c,child:p.seedColor.toARGB32()==c.toARGB32()?const Icon(Icons.check,color:Colors.white):null))).toList()),
    const SizedBox(height:28),ListTile(leading:const Icon(Icons.lock_outline),title:Text(KayfyText.account),subtitle:const Text('Kayfy')),
   ])
  ));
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
    try {
      final p = await _client
          .from('profiles')
          .select('display_name, username, avatar_url, bio')
          .eq('id', _myId)
          .maybeSingle();
      if (mounted) setState(() => _profile = p ?? {});
    } catch (_) {
      if (mounted) setState(() => _profile = {});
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
            KAvatar(url: p['avatar_url'] as String?, name: name, radius: 52),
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
