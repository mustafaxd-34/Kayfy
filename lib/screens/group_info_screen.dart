import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app_preferences.dart';
import '../services/local_db.dart';
import '../widgets/avatar.dart';
import '../widgets/chat_details.dart';
import '../widgets/glass.dart';
import 'profile_screen.dart';

class GroupInfoScreen extends StatefulWidget {
  const GroupInfoScreen({super.key, required this.conversationId, required this.title});
  final String conversationId;
  final String title;

  @override
  State<GroupInfoScreen> createState() => _GroupInfoScreenState();
}

class _GroupInfoScreenState extends State<GroupInfoScreen> {
  SupabaseClient get _client => Supabase.instance.client;
  String get _me => _client.auth.currentUser!.id;
  String get _cid => widget.conversationId;

  String _title = '';
  String? _avatar;
  String? _owner;
  List<Map<String, dynamic>> _members = [];
  bool _loading = true;
  bool _busy = false;

  bool get _isOwner => _owner == _me;

  @override
  void initState() {
    super.initState();
    _title = widget.title;
    _loadCached().then((_) => _load());
  }

  Future<void> _loadCached() async {
    final c = await LocalDb.getJson('group:$_cid');
    if (c is! Map || !mounted) return;
    setState(() {
      _title = (c['title'] as String?) ?? _title;
      _avatar = c['avatar'] as String?;
      _owner = c['owner'] as String?;
      _members = (c['members'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      _loading = false;
    });
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _load() async {
    try {
      final conv = await _client
          .from('conversations')
          .select('title, avatar_url, created_by')
          .eq('id', _cid)
          .maybeSingle();
      final mem = await _client
          .from('conversation_members')
          .select('user_id, role')
          .eq('conversation_id', _cid);
      final ids = mem.map((e) => e['user_id'] as String).toList();
      final profiles = ids.isEmpty
          ? <Map<String, dynamic>>[]
          : await _client
              .from('profiles')
              .select('id, display_name, username, avatar_url, bio')
              .inFilter('id', ids);
      final byId = {for (final p in profiles) p['id'] as String: p};
      final members = mem.map((m) {
        final p = byId[m['user_id']] ?? const <String, dynamic>{};
        final n = (p['display_name'] as String?)?.trim() ?? '';
        return {
          'id': m['user_id'],
          'role': m['role'],
          'name': n.isNotEmpty ? n : '@${p['username'] ?? 'user'}',
          'avatar': p['avatar_url'],
          'bio': p['bio'],
        };
      }).toList();
      await LocalDb.putJson('group:$_cid', {
        'title': conv?['title'],
        'avatar': conv?['avatar_url'],
        'owner': conv?['created_by'],
        'members': members,
      });
      if (!mounted) return;
      setState(() {
        _title = (conv?['title'] as String?) ?? _title;
        _avatar = conv?['avatar_url'] as String?;
        _owner = conv?['created_by'] as String?;
        _members = members;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _rename() async {
    final c = TextEditingController(text: _title);
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('اسم المجموعة', 'Group name')),
        content: TextField(controller: c, autofocus: true, maxLength: 80),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: Text(tr('حفظ', 'Save'))),
        ],
      ),
    );
    c.dispose();
    if (v == null || v.length < 2 || v == _title) return;
    try {
      await _client.from('conversations').update({'title': v}).eq('id', _cid);
      if (mounted) setState(() => _title = v);
    } catch (_) {
      _toast(tr('تعذر التغيير', 'Could not change'));
    }
  }

  Future<void> _pickAvatar() async {
    final x = await ImagePicker().pickImage(
        source: ImageSource.gallery, imageQuality: 80, maxWidth: 800, maxHeight: 800);
    if (x == null) return;
    setState(() => _busy = true);
    try {
      final path = '$_me/group_${DateTime.now().microsecondsSinceEpoch}.jpg';
      await _client.storage.from('avatars').upload(path, File(x.path),
          fileOptions: const FileOptions(contentType: 'image/jpeg'));
      final url = _client.storage.from('avatars').getPublicUrl(path);
      await _client.from('conversations').update({'avatar_url': url}).eq('id', _cid);
      if (mounted) setState(() => _avatar = url);
    } catch (_) {
      _toast(tr('تعذر رفع الصورة', 'Could not upload the photo'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(Map<String, dynamic> m) async {
    try {
      await _client
          .from('conversation_members')
          .delete()
          .eq('conversation_id', _cid)
          .eq('user_id', m['id'] as String);
      await _load();
    } catch (_) {
      _toast(tr('تعذر الإزالة', 'Could not remove'));
    }
  }

  Future<void> _leave() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('الخروج من المجموعة؟', 'Leave this group?')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('خروج', 'Leave'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _client.from('conversation_members').delete().eq('conversation_id', _cid).eq('user_id', _me);
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    } catch (_) {
      _toast(tr('تعذر الخروج', 'Could not leave'));
    }
  }

  Future<void> _addMembers() async {
    final existing = _members.map((m) => m['id'] as String).toSet();
    final added = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => _AddMembersScreen(conversationId: _cid, existing: existing),
    ));
    if (added == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return GlassScaffold(
      grouped: true,
      appBar: glassAppBar(context, title: Text(tr('معلومات المجموعة', 'Group info'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.symmetric(vertical: 16), children: [
              Center(
                child: GestureDetector(
                  onTap: _isOwner && !_busy ? _pickAvatar : null,
                  child: Stack(children: [
                    KAvatar(url: _avatar, name: _title, radius: 56, group: true, framed: true),
                    if (_isOwner)
                      Positioned(
                        bottom: 0,
                        right: 0,
                        child: CircleAvatar(
                          radius: 16,
                          backgroundColor: accent,
                          child: _busy
                              ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                              : const Icon(Icons.camera_alt, size: 16, color: Colors.white),
                        ),
                      ),
                  ]),
                ),
              ),
              const SizedBox(height: 12),
              Center(
                child: InkWell(
                  onTap: _isOwner ? _rename : null,
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Flexible(
                        child: Text(_title,
                            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                      ),
                      if (_isOwner) const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 6),
                          child: Icon(Icons.edit_outlined, size: 18)),
                    ]),
                  ),
                ),
              ),
              Center(
                child: Text(tr('${_members.length} أعضاء', '${_members.length} members'),
                    style: TextStyle(color: KColors.sub(context))),
              ),
              const SizedBox(height: 20),
              KSection(title: tr('الأعضاء', 'Members'), children: [
                if (_isOwner)
                  ListTile(
                    onTap: _addMembers,
                    leading: CircleAvatar(
                        backgroundColor: accent, child: const Icon(Icons.person_add, color: Colors.white)),
                    title: Text(tr('إضافة أعضاء', 'Add members'),
                        style: TextStyle(color: accent, fontWeight: FontWeight.w600)),
                  ),
                for (final m in _members)
                  ListTile(
                    onTap: m['id'] == _me
                        ? null
                        : () => Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) => ProfileScreen(userId: m['id'] as String))),
                    leading: KAvatar(url: m['avatar'] as String?, name: m['name'] as String, radius: 20),
                    title: Text(m['id'] == _me ? tr('أنت', 'You') : m['name'] as String),
                    subtitle: (m['bio'] as String?)?.isNotEmpty ?? false
                        ? Text(m['bio'] as String, maxLines: 1, overflow: TextOverflow.ellipsis)
                        : null,
                    trailing: m['id'] == _owner
                        ? Text(tr('المشرف', 'Admin'),
                            style: TextStyle(fontSize: 12, color: accent))
                        : (_isOwner
                            ? IconButton(
                                icon: const Icon(Icons.remove_circle_outline, color: Colors.red),
                                onPressed: () => _remove(m),
                              )
                            : null),
                  ),
              ]),
              ChatDetails(
                conversationId: _cid,
                title: _title,
                onSearch: () => Navigator.of(context).pop('search'),
              ),
              KSection(children: [
                KRow(
                  icon: Icons.exit_to_app,
                  title: tr('الخروج من المجموعة', 'Leave group'),
                  destructive: true,
                  onTap: _leave,
                ),
              ]),
            ]),
    );
  }
}

class _AddMembersScreen extends StatefulWidget {
  const _AddMembersScreen({required this.conversationId, required this.existing});
  final String conversationId;
  final Set<String> existing;

  @override
  State<_AddMembersScreen> createState() => _AddMembersScreenState();
}

class _AddMembersScreenState extends State<_AddMembersScreen> {
  SupabaseClient get _client => Supabase.instance.client;
  List<Map<String, dynamic>> _results = [];
  final Set<String> _selected = {};
  bool _busy = false;

  Future<void> _search(String q) async {
    final query = q.trim();
    if (query.length < 2) {
      setState(() => _results = []);
      return;
    }
    try {
      final rows = await _client
          .from('profiles')
          .select('id, username, display_name, avatar_url')
          .or('username.ilike.%$query%,display_name.ilike.%$query%')
          .limit(30);
      if (mounted) {
        setState(() => _results = rows.where((r) => !widget.existing.contains(r['id'])).toList());
      }
    } catch (_) {}
  }

  Future<void> _add() async {
    if (_selected.isEmpty) return;
    setState(() => _busy = true);
    try {
      await _client.from('conversation_members').insert([
        for (final id in _selected)
          {'conversation_id': widget.conversationId, 'user_id': id, 'role': 'member'},
      ]);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tr('تعذرت الإضافة', 'Could not add'))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return GlassScaffold(
      appBar: glassAppBar(context, title: Text(tr('إضافة أعضاء', 'Add members')), actions: [
        TextButton(
          onPressed: _busy || _selected.isEmpty ? null : _add,
          child: Text(tr('إضافة', 'Add')),
        ),
      ]),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: TextField(
            autofocus: true,
            onChanged: _search,
            decoration: InputDecoration(
              isDense: true,
              hintText: tr('ابحث بالاسم أو اليوزر', 'Search name or username'),
              prefixIcon: const Icon(Icons.search),
            ),
          ),
        ),
        Expanded(
          child: ListView(children: [
            for (final p in _results)
              CheckboxListTile(
                value: _selected.contains(p['id']),
                onChanged: (v) => setState(() {
                  if (v == true) {
                    _selected.add(p['id'] as String);
                  } else {
                    _selected.remove(p['id']);
                  }
                }),
                secondary: KAvatar(
                    url: p['avatar_url'] as String?,
                    name: ((p['display_name'] as String?) ?? '').isNotEmpty
                        ? p['display_name'] as String
                        : (p['username'] as String? ?? '')),
                title: Text(((p['display_name'] as String?) ?? '').isNotEmpty
                    ? p['display_name'] as String
                    : '@${p['username']}'),
                subtitle: Text('@${p['username']}'),
              ),
          ]),
        ),
      ]),
    );
  }
}
