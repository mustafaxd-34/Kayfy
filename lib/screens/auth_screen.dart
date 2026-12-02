import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  final _username = TextEditingController();
  bool _register = false;
  bool _busy = false;
  bool _hidePassword = true;
  String? _message;

  SupabaseClient get _client => Supabase.instance.client;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _name.dispose();
    _username.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() { _busy = true; _message = null; });
    try {
      if (_register) {
        final response = await _client.auth.signUp(
          email: _email.text.trim(),
          password: _password.text,
          data: {
            'display_name': _name.text.trim(),
            'username': _username.text.trim().toLowerCase(),
          },
          emailRedirectTo: 'kayfy://login-callback',
        );
        if (!mounted) return;
        setState(() {
          _message = response.session == null
              ? 'تم إنشاء الحساب. افتح رسالة تأكيد البريد الإلكتروني ثم سجّل الدخول.'
              : 'تم إنشاء حسابك بنجاح. أهلاً بك في Kayfy!';
          _register = false;
        });
      } else {
        await _client.auth.signInWithPassword(
          email: _email.text.trim(),
          password: _password.text,
        );
      }
    } on AuthException catch (e) {
      if (mounted) {
        final text = e.message.toLowerCase().contains('invalid login')
            ? 'البريد الإلكتروني أو كلمة المرور غير صحيحة.'
            : e.message.toLowerCase().contains('already registered')
                ? 'هذا البريد مسجل بالفعل. سجّل الدخول بدلًا من ذلك.'
                : e.message;
        setState(() => _message = text);
      }
    } catch (_) {
      if (mounted) setState(() => _message = 'حدث خطأ. تأكد من اتصال الإنترنت وحاول مرة أخرى.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const forest = Color(0xFF073B2E);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: SizedBox(
                          width: 104,
                          height: 104,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(26),
                            child: SvgPicture.asset('assets/brand/kayfy_mark.svg'),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      const Text('Kayfy', textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: forest)),
                      const SizedBox(height: 8),
                      Text(_register ? 'أنشئ حسابك وابدأ التواصل' : 'أهلاً بعودتك',
                        textAlign: TextAlign.center, style: const TextStyle(color: Colors.black54)),
                      const SizedBox(height: 28),
                      if (_register) ...[
                        TextFormField(
                          controller: _name,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(labelText: 'الاسم الظاهر'),
                          validator: (v) => (v == null || v.trim().length < 2) ? 'اكتب اسمك' : null,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _username,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(labelText: 'اسم المستخدم', prefixText: '@'),
                          validator: (v) => RegExp(r'^[a-zA-Z0-9_]{3,30}$').hasMatch((v ?? '').trim())
                              ? null : 'استخدم 3 إلى 30 حرفًا أو رقمًا أو _',
                        ),
                        const SizedBox(height: 12),
                      ],
                      TextFormField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(labelText: 'البريد الإلكتروني'),
                        validator: (v) => (v == null || !v.contains('@') || !v.contains('.'))
                            ? 'اكتب بريدًا إلكترونيًا صحيحًا' : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _password,
                        obscureText: _hidePassword,
                        decoration: InputDecoration(
                          labelText: 'كلمة المرور',
                          suffixIcon: IconButton(
                            onPressed: () => setState(() => _hidePassword = !_hidePassword),
                            icon: Icon(_hidePassword ? Icons.visibility : Icons.visibility_off),
                          ),
                        ),
                        validator: (v) => (v == null || v.length < 6)
                            ? 'كلمة المرور 6 أحرف على الأقل' : null,
                      ),
                      const SizedBox(height: 18),
                      if (_message != null) ...[
                        Text(_message!, textAlign: TextAlign.center,
                          style: const TextStyle(color: forest, height: 1.5)),
                        const SizedBox(height: 12),
                      ],
                      FilledButton(
                        onPressed: _busy ? null : _submit,
                        style: FilledButton.styleFrom(
                          backgroundColor: forest,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                        ),
                        child: _busy
                            ? const SizedBox(height: 20, width: 20,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : Text(_register ? 'إنشاء حساب' : 'تسجيل الدخول'),
                      ),
                      TextButton(
                        onPressed: _busy ? null : () => setState(() { _register = !_register; _message = null; }),
                        child: Text(_register ? 'لديك حساب؟ سجّل الدخول' : 'ليس لديك حساب؟ أنشئ حسابًا'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
