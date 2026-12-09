import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app_preferences.dart';
import '../services/errors.dart';
import '../widgets/glass.dart';

/// Password reset with a code sent by email (no deep links needed).
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, this.initialEmail = ''});
  final String initialEmail;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  SupabaseClient get _client => Supabase.instance.client;
  late final _email = TextEditingController(text: widget.initialEmail);
  final _code = TextEditingController();
  final _password = TextEditingController();
  bool _codeSent = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _sendCode() async {
    final email = _email.text.trim();
    if (!email.contains('@')) {
      setState(() => _error = tr('اكتب بريدًا إلكترونيًا صحيحًا', 'Enter a valid email'));
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      await _client.auth.resetPasswordForEmail(email);
      if (mounted) setState(() => _codeSent = true);
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = friendlyError(e, fallbackAr: 'تعذر إرسال الرمز', fallbackEn: 'Could not send the code'));
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e, fallbackAr: 'تعذر إرسال الرمز', fallbackEn: 'Could not send the code'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reset() async {
    final code = _code.text.trim();
    final pass = _password.text;
    if (code.length < 4 || pass.length < 6) {
      setState(() => _error = tr('أدخل الرمز وكلمة مرور من 6 أحرف على الأقل',
          'Enter the code and a password of at least 6 characters'));
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      await _client.auth.verifyOTP(type: OtpType.recovery, email: _email.text.trim(), token: code);
      await _client.auth.updateUser(UserAttributes(password: pass));
      if (!mounted) return;
      Navigator.of(context).popUntil((r) => r.isFirst);
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = friendlyError(e, fallbackAr: 'الرمز غير صحيح أو انتهت صلاحيته', fallbackEn: 'The code is wrong or expired'));
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e, fallbackAr: 'تعذر تغيير كلمة المرور', fallbackEn: 'Could not reset the password'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GlassScaffold(
      appBar: glassAppBar(context, title: Text(tr('استعادة كلمة المرور', 'Reset password'))),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Text(
          _codeSent
              ? tr('أرسلنا رمزًا إلى بريدك. اكتبه مع كلمة المرور الجديدة.',
                  'We emailed you a code. Enter it with your new password.')
              : tr('اكتب بريدك وسنرسل لك رمز استعادة.', 'Enter your email and we will send you a reset code.'),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _email,
          enabled: !_codeSent,
          keyboardType: TextInputType.emailAddress,
          decoration: InputDecoration(labelText: tr('البريد الإلكتروني', 'Email')),
        ),
        if (_codeSent) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _code,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: tr('الرمز', 'Code')),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _password,
            obscureText: true,
            decoration: InputDecoration(labelText: tr('كلمة المرور الجديدة', 'New password')),
          ),
        ],
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(_error!, style: const TextStyle(color: Colors.red)),
          ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _busy ? null : (_codeSent ? _reset : _sendCode),
          style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
          child: _busy
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : Text(_codeSent ? tr('تغيير كلمة المرور', 'Reset password') : tr('إرسال الرمز', 'Send code')),
        ),
        if (_codeSent)
          TextButton(
            onPressed: _busy ? null : _sendCode,
            child: Text(tr('إعادة إرسال الرمز', 'Resend code')),
          ),
      ]),
    );
  }
}
