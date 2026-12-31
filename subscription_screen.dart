import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data/backend.dart';
import '../data/fanbus_repository.dart';
import 'session_guard.dart';

class SubscriptionData {
  const SubscriptionData(this.prices, this.history, [this.paymentSettings]);
  final Map<String, dynamic>? paymentSettings;
  final List<Map<String, dynamic>> prices;
  final List<Map<String, dynamic>> history;
}

class SubscriptionScreen extends StatefulWidget {
  const SubscriptionScreen({super.key, required this.repository});
  final FanbusRepository repository;
  @override
  State<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends State<SubscriptionScreen> {
  late Future<SubscriptionData> data;
  late final String? ownerId;
  String selectedPlan = 'monthly';
  String? copyMessage;

  @override
  void initState() {
    super.initState();
    ownerId = widget.repository.client.auth.currentUser?.id;
    data = ownerId == null ? Future.value(const SubscriptionData([], [])) : load();
    data.ignore();
  }

  Future<SubscriptionData> load() async {
    final values = await Future.wait<Object?>([
      widget.repository.subscriptionPrices(),
      widget.repository.mySubscriptions(),
      widget.repository.paymentSettings(),
    ]);
    return SubscriptionData(values[0] as List<Map<String, dynamic>>,
      values[1] as List<Map<String, dynamic>>, values[2] as Map<String, dynamic>?);
  }

  Future<void> copyPaymentText(String value) async {
    if (widget.repository.client.auth.currentUser?.id != ownerId) return;
    try {
      await Clipboard.setData(ClipboardData(text: value));
      if (mounted && widget.repository.client.auth.currentUser?.id == ownerId) {
        setState(() => copyMessage = 'نُسخ النص فقط. افتح التطبيق المطلوب وأرفق الإيصال يدويًا؛ لم يُرسل ملف أو يُنفذ تحويل من FANBUS.');
      }
    } catch (_) {
      if (mounted) setState(() => copyMessage = 'تعذّر النسخ. يمكنك تحديد النص ونسخه يدويًا.');
    }
  }

  String planName(Object? value) => switch (value) {
    'monthly' => 'اشتراك شهري', 'annual' => 'اشتراك سنوي', _ => 'خطة غير معروفة',
  };

  String priceText(Map<String, dynamic> row) {
    final amount = row['amount'];
    if (amount == null) return 'لم يحدد الأدمن السعر بعد';
    return '$amount ${row['currency'] ?? ''}';
  }

  String dateText(Object? value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    if (parsed == null) return 'غير متاح';
    final date = parsed.toUtc().add(const Duration(hours: 1));
    String pad(int part) => part.toString().padLeft(2, '0');
    return '${date.year}-${pad(date.month)}-${pad(date.day)} ${pad(date.hour)}:${pad(date.minute)} (توقيت الجزائر)';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('اشتراك صاحب الحافلة')),
    body: SessionGuard(client: widget.repository.client, expectedUserId: ownerId,
      builder: (context) => FutureBuilder<SubscriptionData>(future: data, builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.hasError) {
        return Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(
          mainAxisSize: MainAxisSize.min, children: [
            Text(friendlyError(snapshot.error!)),
            TextButton(onPressed: () => setState(() => data = load()), child: const Text('تحقق من الاشتراك')),
          ],
        )));
      }
      final result = snapshot.data!;
      final settings = result.paymentSettings;
      final instructions = settings?['baridimob_instructions'] as String? ?? '';
      final whatsapp = settings?['whatsapp_phone'] as String? ?? '';
      final selectedRows = result.prices.where((row) => row['plan'] == selectedPlan);
      final currentPrice = selectedRows.isEmpty ? null : num.tryParse(selectedRows.first['amount']?.toString() ?? '');
      final canShowPayment = instructions.trim().isNotEmpty &&
        RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(whatsapp) && currentPrice != null && currentPrice.isFinite && currentPrice > 0;
      return ListView(padding: const EdgeInsets.all(20), children: [
        const Text('أسعار الاشتراك', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        for (final plan in ['monthly', 'annual'])
          Card(child: ListTile(
            title: Text(planName(plan)),
            leading: Icon(selectedPlan == plan ? Icons.check_circle : Icons.circle_outlined),
            onTap: () => setState(() { selectedPlan = plan; copyMessage = null; }),
            subtitle: Text(result.prices.any((row) => row['plan'] == plan)
              ? priceText(result.prices.firstWhere((row) => row['plan'] == plan))
              : 'الخطة لم تجهز في قاعدة البيانات'),
          )),
        const SizedBox(height: 16),
        const Text('الدفع عبر BaridiMob. ترسل وصل التحويل إلى الإدارة عبر واتساب، ثم يتحقق الأدمن من وصول المال ويُفعّل الاشتراك يدويًا. إرسال الوصل وحده لا يفعّل الاشتراك.'),
        const SizedBox(height: 12),
        Text('الخطة المحددة: ${planName(selectedPlan)}'),
        if (!canShowPayment)
          const Text('لم يكتمل السعر أو تعليمات التحويل ورقم واتساب الإدارة. لا تحوّل إلى بيانات غير معتمدة.')
        else ...[
          const Text('تعليمات BaridiMob التي نشرها الأدمن:'),
          SelectableText(instructions),
          Text('آخر تحديث للتعليمات: ${dateText(settings?['updated_at'])}'),
          OutlinedButton(onPressed: () => copyPaymentText(instructions), child: const Text('نسخ تعليمات التحويل')),
          const Text('واتساب الإدارة لاستلام الإيصال:'),
          SelectableText(whatsapp, textDirection: TextDirection.ltr),
          OutlinedButton(onPressed: () => copyPaymentText(whatsapp), child: const Text('نسخ رقم واتساب الإدارة')),
          const Text('افتح واتساب وأرفق إيصال التحويل يدويًا، واذكر رقم حسابك الهاتفي والخطة المختارة. تحقق من السعر والجهة قبل التحويل. لا يرسل FANBUS الإيصال أو يحوّل المال تلقائيًا.'),
        ],
        if (copyMessage != null) Text(copyMessage!),
        const SizedBox(height: 24),
        const Text('سجل التفعيل', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        if (result.history.isEmpty)
          const Padding(padding: EdgeInsets.only(top: 12), child: Text('لا يوجد تفعيل مسجل لهذا الحساب.')),
        for (final row in result.history)
          Card(child: ListTile(
            title: Text(planName(row['plan'])),
            subtitle: Text('المبلغ المسجل: ${row['amount_paid']} ${row['currency']}\nمن: ${dateText(row['starts_at'])}\nإلى: ${dateText(row['ends_at'])}'),
          )),
        TextButton(onPressed: () => setState(() => data = load()), child: const Text('تحقق من التفعيل')),
      ]);
    }),
    ),
  );
}
