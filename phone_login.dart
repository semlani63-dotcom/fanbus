import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../data/phone_auth.dart';

class PhoneLogin extends StatefulWidget {
  const PhoneLogin({super.key, required this.client});
  final SupabaseClient client;
  @override
  State<PhoneLogin> createState() => _PhoneLoginState();
}

class _PhoneLoginState extends State<PhoneLogin> {
  final phone = TextEditingController();
  final token = TextEditingController();
  String? pendingPhone;
  DateTime? lastRequest;
  bool busy = false;
  String? message;
  Timer? ticker;

  int get resendSeconds {
    final previous = lastRequest;
    if (previous == null) return 0;
    final elapsed = DateTime.now().difference(previous).inSeconds;
    return (60 - elapsed).clamp(0, 60).toInt();
  }

  @override
  void initState() {
    super.initState();
    ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && lastRequest != null) setState(() {});
    });
  }

  @override
  void dispose() {
    ticker?.cancel();
    phone.dispose();
    token.dispose();
    super.dispose();
  }

  Future<void> sendCode() async {
    if (busy || resendSeconds > 0) return;
    final number = pendingPhone ?? normalizedPhone(phone.text);
    if (number == null) {
      setState(() => message = 'أدخل رقم الهاتف، مثل 0550000000 أو بصيغة +213.');
      return;
    }
    setState(() {
      busy = true;
      pendingPhone = number;
      lastRequest = DateTime.now();
      message = null;
    });
    try {
      await widget.client.auth.signInWithOtp(
        phone: number, shouldCreateUser: true, channel: OtpChannel.sms,
      );
      if (mounted) setState(() => message = 'طُلب إرسال الرمز عبر SMS. أدخله عند وصوله.');
    } catch (_) {
      if (mounted) setState(() => message = 'تعذّر تأكيد إرسال الرمز. إن وصلك فأدخله، وإلا تحقق من الرقم والاتصال. يلزم إعداد خدمة SMS قبل تشغيل التسجيل.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> verifyCode() async {
    if (busy || pendingPhone == null) return;
    final code = normalizedOtp(token.text);
    if (code == null) {
      setState(() => message = 'أدخل رمز التحقق الرقمي الذي وصلك.');
      return;
    }
    setState(() { busy = true; message = null; });
    try {
      final response = await widget.client.auth.verifyOTP(
        phone: pendingPhone!, token: code, type: OtpType.sms,
      );
      if (mounted) {
        token.clear();
        if (response.session == null) setState(() => message = 'لم تكتمل جلسة الدخول. اطلب رمزًا جديدًا بعد انتهاء المهلة.');
      }
    } catch (_) {
      if (mounted) setState(() => message = 'تعذّر التحقق. قد يكون الرمز غير صحيح أو منتهيًا، أو الاتصال غير متاح.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(20), children: [
    const Text('الدخول برقم الهاتف', style: TextStyle(fontSize: 25, fontWeight: FontWeight.bold)),
    const SizedBox(height: 10),
    const Text('رقم الهاتف ورمز التحقق هما وسيلة إنشاء الحساب والدخول. لا تحتاج إلى بريد إلكتروني أو كلمة مرور.'),
    const SizedBox(height: 18),
    if (pendingPhone == null)
      TextField(controller: phone, enabled: !busy,
        keyboardType: TextInputType.phone, textDirection: TextDirection.ltr,
        autofillHints: const [AutofillHints.telephoneNumber],
        decoration: const InputDecoration(labelText: 'رقم الهاتف', hintText: '0550000000'),
      )
    else ...[
      Text(pendingPhone!, textDirection: TextDirection.ltr),
      const SizedBox(height: 12),
      TextField(controller: token, enabled: !busy,
        keyboardType: TextInputType.number, textDirection: TextDirection.ltr,
        autofillHints: const [AutofillHints.oneTimeCode],
        enableSuggestions: false, autocorrect: false,
        decoration: const InputDecoration(labelText: 'رمز التحقق عبر SMS'),
        onSubmitted: (_) { if (!busy) verifyCode(); },
      ),
      const SizedBox(height: 12),
      FilledButton(onPressed: busy ? null : verifyCode,
        child: Text(busy ? 'جارٍ التحقق…' : 'تأكيد الرمز والدخول')),
      TextButton(onPressed: busy ? null : () => setState(() {
        pendingPhone = null; token.clear(); message = null;
      }), child: const Text('تغيير الرقم')),
    ],
    const SizedBox(height: 12),
    OutlinedButton(onPressed: busy || resendSeconds > 0 ? null : sendCode,
      child: Text(resendSeconds > 0 ? 'يمكن طلب الرمز بعد $resendSeconds ثانية' : pendingPhone == null ? 'طلب رمز التحقق' : 'إعادة طلب الرمز')),
    if (message != null) Padding(padding: const EdgeInsets.only(top: 16), child: Text(message!, key: const Key('phone-auth-message'))),
  ]);
}
