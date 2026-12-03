import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../app_preferences.dart';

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
    if (d.startsWith('00')) {
      d = d.substring(2);
    }
    if (d.startsWith('0')) {
      d = '20${d.substring(1)}';
    }
    if (!d.startsWith('20') && d.length == 11) {
      d = '20$d';
    }
    return '+$d';
  }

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
            data: _register
                ? {
                    'display_name': _name.text.trim(),
                    'username': _username.text.trim().toLowerCase(),
                  }
                : null,
          );
          if (mounted) setState(() => _awaitingOtp = true);
        }
      } else if (_register) {
        final r = await _client.auth.signUp(
          email: _email.text.trim(),
          password: _password.text,
          data: {
            'display_name': _name.text.trim(),
            'username': _username.text.trim().toLowerCase(),
          },
          emailRedirectTo: 'kayfy://login-callback',
        );
        if (mounted) setState(() => _register = false);
        if (r.session == null && mounted) {
          setState(
            () => _message = tr(
              'تم إنشاء الحساب. افتح رسالة تأكيد البريد الإلكتروني ثم سجّل الدخول.',
              'Account created. Confirm your email, then sign in.',
            ),
          );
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
        setState(
          () => _message = tr(
            'حدث خطأ. تأكد من البيانات والاتصال ثم حاول مرة أخرى.',
            'Something went wrong. Check your details and connection.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const green = Color(0xFF073B2E);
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
                            'assets/brand/kayfy_mark.svg',
                          ),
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
                        color: green,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _awaitingOtp
                          ? tr('تأكيد رقم الهاتف', 'Verify phone number')
                          : (_register
                              ? tr('أنشئ حسابك وابدأ التواصل',
                                  'Create your account and start chatting')
                              : tr('أهلاً بعودتك', 'Welcome back')),
                      textAlign: TextAlign.center,
                    ),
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
                        TextFormField(
                          controller: _name,
                          decoration: InputDecoration(
                            labelText: tr('الاسم الظاهر', 'Display name'),
                          ),
                          validator: (v) =>
                              (v == null || v.trim().length < 2)
                                  ? tr('اكتب اسمك', 'Enter your name')
                                  : null,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _username,
                          decoration: InputDecoration(
                            labelText: tr('اسم المستخدم', 'Username'),
                            prefixText: '@',
                          ),
                          validator: (v) =>
                              RegExp(r'^[a-zA-Z0-9_]{3,30}$')
                                      .hasMatch((v ?? '').trim())
                                  ? null
                                  : tr('استخدم 3 إلى 30 حرفًا أو رقمًا أو _',
                                      'Use 3–30 letters, numbers or _'),
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (_phoneMode)
                        TextFormField(
                          controller: _phone,
                          keyboardType: TextInputType.phone,
                          decoration: InputDecoration(
                            labelText: tr('رقم الهاتف', 'Phone number'),
                            hintText: '01xxxxxxxxx',
                          ),
                          validator: (v) =>
                              (v == null ||
                                      v.replaceAll(RegExp(r'\D'), '').length <
                                          10)
                                  ? tr('اكتب رقم هاتف صحيح',
                                      'Enter a valid phone number')
                                  : null,
                        )
                      else ...[
                        TextFormField(
                          controller: _email,
                          keyboardType: TextInputType.emailAddress,
                          decoration: InputDecoration(
                            labelText: tr('البريد الإلكتروني', 'Email address'),
                          ),
                          validator: (v) =>
                              (v == null
