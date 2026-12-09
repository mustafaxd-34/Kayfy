import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../app_preferences.dart';
import '../widgets/glass.dart';
import '../services/errors.dart';
import 'forgot_password_screen.dart';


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

  String tr(String ar, String en) =>
      KayfyPreferences.instance.isArabic ? ar : en;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _name.dispose();
    _username.dispose();
    super.dispose();
  }

  Map<String, dynamic> get _meta => {
        'display_name': _name.text.trim(),
        'username': _username.text.trim().toLowerCase(),
      };

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      if (_register) {
        final r = await _client.auth.signUp(
          email: _email.text.trim(),
          password: _password.text,
          data: _meta,
          emailRedirectTo: 'kayfy://login-callback',
        );
        if (mounted) setState(() => _register = false);
        if (r.session == null && mounted) {
          setState(() => _message = tr(
                'تم إنشاء الحساب. افتح رسالة تأكيد البريد الإلكتروني ثم سجّل الدخول.',
                'Account created. Confirm your email, then sign in.',
              ));
        }
      } else {
        await _client.auth.signInWithPassword(
          email: _email.text.trim(),
          password: _password.text,
        );
      }
    } on AuthException catch (e) {
      if (mounted) {
        setState(() => _message = isNetworkError(e)
            ? friendlyError(e)
            : tr('بيانات الدخول غير صحيحة أو الحساب غير مؤكد. تحقق وحاول مرة أخرى.',
                'Incorrect details or the account is not confirmed. Check and try again.'));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _message = tr(
              'حدث خطأ. تأكد من البيانات والاتصال ثم حاول مرة أخرى.',
              'Something went wrong. Check your details and connection.',
            ));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _input(
    TextEditingController c,
    String label,
    String? Function(String?) validator, {
    TextInputType? type,
    String? prefix,
    String? hint,
    int? maxLength,
  }) {
    return TextFormField(
      controller: c,
      keyboardType: type,
      maxLength: maxLength,
      decoration: InputDecoration(
        labelText: label,
        prefixText: prefix,
        hintText: hint,
      ),
      validator: validator,
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = _register
        ? tr('أنشئ حسابك وابدأ التواصل', 'Create your account and start chatting')
        : tr('أهلاً بعودتك', 'Welcome back');
    final buttonText =
        _register ? tr('إنشاء حساب', 'Create account') : tr('تسجيل الدخول', 'Sign in');

    return GlassScaffold(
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
                        width: 100,
                        height: 100,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(25),
                          child: SvgPicture.asset(
                              'assets/brand/kayfy_mark.svg'),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Kayfy',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w800,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(title, textAlign: TextAlign.center),
                    const SizedBox(height: 24),
                    ...[
                      if (_register) ...[
                        _input(
                          _name,
                          tr('الاسم الظاهر', 'Display name'),
                          (v) => (v == null || v.trim().length < 2)
                              ? tr('اكتب اسمك', 'Enter your name')
                              : null,
                        ),
                        const SizedBox(height: 12),
                        _input(
                          _username,
                          tr('اسم المستخدم', 'Username'),
                          (v) => RegExp(r'^[a-zA-Z0-9_]{3,30}$')
                                  .hasMatch((v ?? '').trim())
                              ? null
                              : tr('استخدم 3 إلى 30 حرفًا أو رقمًا أو _',
                                  'Use 3-30 letters, numbers or _'),
                          prefix: '@',
                        ),
                        const SizedBox(height: 12),
                      ],
                      ...[
                        _input(
                          _email,
                          tr('البريد الإلكتروني', 'Email address'),
                          (v) => (v == null ||
                                  !v.contains('@') ||
                                  !v.contains('.'))
                              ? tr('اكتب بريدًا صحيحًا',
                                  'Enter a valid email')
                              : null,
                          type: TextInputType.emailAddress,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _password,
                          obscureText: _hidePassword,
                          decoration: InputDecoration(
                            labelText: tr('كلمة المرور', 'Password'),
                            suffixIcon: IconButton(
                              onPressed: () => setState(
                                  () => _hidePassword = !_hidePassword),
                              icon: Icon(_hidePassword
                                  ? Icons.visibility
                                  : Icons.visibility_off),
                            ),
                          ),
                          validator: (v) => (v == null || v.length < 6)
                              ? tr('كلمة المرور 6 أحرف على الأقل',
                                  'Password must be at least 6 characters')
                              : null,
                        ),
                      ],
                    ],
                    if (_message != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          _message!,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Theme.of(context).colorScheme.primary),
                        ),
                      ),
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: _busy ? null : _submit,
                      style: FilledButton.styleFrom(
                                                padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                      child: _busy
                          ? SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Theme.of(context).colorScheme.onPrimary,
                              ),
                            )
                          : Text(buttonText),
                    ),
                    if (!_register)
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => Navigator.of(context).push(MaterialPageRoute(
                                builder: (_) => ForgotPasswordScreen(initialEmail: _email.text.trim()))),
                        child: Text(tr('نسيت كلمة المرور؟', 'Forgot password?')),
                      ),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() => _register = !_register),
                        child: Text(_register
                            ? tr('لديك حساب؟ سجّل الدخول',
                                'Already have an account? Sign in')
                            : tr('ليس لديك حساب؟ أنشئ حسابًا',
                                'New to Kayfy? Create account')),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
