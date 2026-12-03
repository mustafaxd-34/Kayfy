import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../app_preferences.dart';

const _green = Color(0xFF073B2E);

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  final _username = TextEditingController();
  final _otp = TextEditingController();

  bool _register = false;
  bool _phoneMode = false;
  bool _awaitingOtp = false;
  bool _busy = false;
  bool _hidePassword = true;
  String? _message;

  SupabaseClient get _client => Supabase.instance.client;

  String tr(String ar, String en) =>
      KayfyPreferences.instance.isArabic ? ar : en;

  @override
  void dispose() {
    _email.dispose();
    _phone.dispose();
    _password.dispose();
    _name.dispose();
    _username.dispose();
    _otp.dispose();
    super.dispose();
  }

  String _e164(String v) {
    var d = v.replaceAll(RegExp(r'[^0-9]'), '');
    if (d.startsWith('00')) d = d.substring(2);
    if (d.startsWith('0')) d = '20${d.substring(1)}';
    if (!d.startsWith('20') && d.length == 11) d = '20$d';
    return '+$d';
  }

  Map<String, dynamic> get _meta => {
        'display_name': _name.text.trim(),
        'username': _username.text.trim().toLowerCase(),
      };

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      if (_phoneMode) {
        final phone = _e164(_phone.text);
        if (_awaitingOtp) {
          await _client.auth.verifyOTP(
            phone: phone,
            token: _otp.text.trim(),
            type: OtpType.sms,
          );
          if (mounted) setState(() => _awaitingOtp = false);
        } else {
          await _client.auth.signInWithOtp(
            phone: phone,
            shouldCreateUser: true,
            data: _register ? _meta : null,
          );
          if (mounted) setState(() => _awaitingOtp = true);
        }
      } else if (_register) {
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
      if (mounted) setState(() => _message = e.message);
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
    final title = _awaitingOtp
        ? tr('تأكيد رقم الهاتف', 'Verify phone number')
        : _register
            ? tr('أنشئ حسابك وابدأ التواصل',
                'Create your account and start chatting')
            : tr('أهلاً بعودتك', 'Welcome back');
    final buttonText = _awaitingOtp
        ? tr('تأكيد الكود', 'Verify code')
        : _phoneMode
            ? tr('إرسال كود SMS', 'Send SMS code')
            : _register
                ? tr('إنشاء حساب', 'Create account')
                : tr('تسجيل الدخول', 'Sign in');

    return Scaffold(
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
                    const Text(
                      'Kayfy',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w800,
                        color: _green,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(title, textAlign: TextAlign.center),
                    const SizedBox(height: 24),
                    if (!_awaitingOtp) ...[
                      SegmentedButton<bool>(
                        segments: [
                          ButtonSegment(
                            value: false,
                            label: Text(tr('البريد الإلكتروني', 'Email')),
                            icon: const Icon(Icons.email_outlined),
                          ),
                          ButtonSegment(
                            value: true,
                            label: Text(tr('رقم الهاتف', 'Phone')),
                            icon: const Icon(Icons.phone_android),
                          ),
                        ],
                        selected: {_phoneMode},
                        onSelectionChanged: (v) =>
                            setState(() => _phoneMode = v.first),
                      ),
                      const SizedBox(height: 16),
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
                      if (_phoneMode)
                        _input(
                          _phone,
                          tr('رقم الهاتف', 'Phone number'),
                          (v) => (v == null ||
                                  v.replaceAll(RegExp(r'\D'), '').length < 10)
                              ? tr('اكتب رقم هاتف صحيح',
                                  'Enter a valid phone number')
                              : null,
                          type: TextInputType.phone,
                          hint: '01xxxxxxxxx',
                        )
                      else ...[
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
                    if (_awaitingOtp)
                      _input(
                        _otp,
                        tr('كود التحقق المرسل SMS', 'SMS verification code'),
                        (v) => (v == null || v.trim().length != 6)
                            ? tr('أدخل كود التحقق المكوّن من 6 أرقام',
                                'Enter the 6-digit code')
                            : null,
                        type: TextInputType.number,
                        maxLength: 6,
                      ),
                    if (_message != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          _message!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: _green),
                        ),
                      ),
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: _busy ? null : _submit,
                      style: FilledButton.styleFrom(
                        backgroundColor: _green,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                      child: _busy
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(buttonText),
                    ),
                    if (_awaitingOtp)
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() => _awaitingOtp = false),
                        child: Text(
                            tr('تغيير رقم الهاتف', 'Change phone number')),
                      )
                    else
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
