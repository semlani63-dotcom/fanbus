import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../data/backend.dart';
import '../data/driver_application.dart';
import '../data/fanbus_repository.dart';
import 'subscription_screen.dart';
import 'driver_trips_screen.dart';
import 'session_guard.dart';

class DriverScreen extends StatefulWidget {
  const DriverScreen({super.key, required this.client});
  final SupabaseClient client;
  @override
  State<DriverScreen> createState() => _DriverScreenState();
}

class _DriverScreenState extends State<DriverScreen> {
  final firstName = TextEditingController();
  final lastName = TextEditingController();
  final phone = TextEditingController();
  final whatsapp = TextEditingController();
  final year = TextEditingController();
  final picker = ImagePicker();
  static String? pendingPhotoOwnerId;
  late final repository = FanbusRepository(widget.client);
  late Future<Map<String, dynamic>?> current;
  late final String? ownerId;
  Uint8List? photo;
  bool busy = false;
  String? message;

  @override
  void initState() {
    super.initState();
    ownerId = widget.client.auth.currentUser?.id;
    current = ownerId == null ? Future.value(null) : repository.myDriverApplication();
    current.ignore();
    recoverPhoto();
  }

  Future<void> recoverPhoto() async {
    try {
      final response = await picker.retrieveLostData();
      final files = response.files;
      if (mounted && files != null && files.isNotEmpty) {
        if (ownerId == null || pendingPhotoOwnerId != ownerId ||
            widget.client.auth.currentUser?.id != ownerId) {
          setState(() => message = 'أعد اختيار الصورة بعد تسجيل الدخول؛ لا نستعيد صورة من جلسة سابقة غير مؤكدة.');
          return;
        }
        await acceptPhoto(files.first);
      }
    } catch (_) {
      if (mounted) setState(() => message = 'تعذّر استرجاع الصورة. يمكنك اختيارها مجددًا.');
    }
  }

  Future<void> acceptPhoto(XFile file) async {
    if (await file.length() > 5 * 1024 * 1024) {
      if (mounted) setState(() => message = 'اختر صورة لا تتجاوز 5 ميغابايت.');
      return;
    }
    final bytes = await file.readAsBytes();
    if (FanbusRepository.photoFormat(bytes) == null) {
      if (mounted) setState(() => message = 'اختر صورة JPEG أو PNG أو WebP.');
      return;
    }
    if (mounted) setState(() { photo = bytes; message = null; });
  }

  Future<void> pickPhoto() async {
    if (busy) return;
    setState(() { busy = true; message = null; });
    try {
      pendingPhotoOwnerId = ownerId;
      final file = await picker.pickImage(source: ImageSource.gallery, requestFullMetadata: false);
      if (file != null && mounted && ownerId != null &&
          widget.client.auth.currentUser?.id == ownerId) await acceptPhoto(file);
    } catch (_) {
      if (mounted) setState(() => message = 'تعذّر فتح الصور. تحقق من صلاحية الوصول.');
    } finally {
      pendingPhotoOwnerId = null;
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> send() async {
    if (busy) return;
    final application = DriverApplication(
      firstName: firstName.text, lastName: lastName.text,
      phone: phone.text, whatsapp: whatsapp.text,
      busYear: int.tryParse(year.text.trim()) ?? 0,
    );
    final error = application.validate(DateTime.now().year);
    if (error != null || photo == null) {
      setState(() => message = error ?? 'اختر صورة الحافلة.');
      return;
    }
    setState(() { busy = true; message = null; });
    try {
      await repository.submitDriver(application: application, photo: photo!);
      if (mounted) setState(() {
        message = 'تم إرسال طلب التسجيل. القبول أو الرفض من صلاحية الإدارة وحدها.';
        photo = null;
        current = repository.myDriverApplication();
      });
    } catch (error) {
      // Read committed state after any uncertain failure. Do not auto-resubmit.
      if (mounted) setState(() {
        message = friendlyError(error);
        current = repository.myDriverApplication();
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    for (final controller in [firstName, lastName, phone, whatsapp, year]) {
      controller.dispose();
    }
    super.dispose();
  }

  Widget field(TextEditingController controller, String label,
      {TextInputType keyboard = TextInputType.text}) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(controller: controller, enabled: !busy,
      keyboardType: keyboard, decoration: InputDecoration(labelText: label)),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('صاحب الحافلة')),
    body: SessionGuard(client: widget.client, expectedUserId: ownerId,
      builder: (context) => FutureBuilder<Map<String, dynamic>?>(
      future: current,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(
            mainAxisSize: MainAxisSize.min, children: [
              Text(friendlyError(snapshot.error!)),
              TextButton(onPressed: busy ? null : () => setState(() => current = repository.myDriverApplication()),
                child: const Text('تحقق من حالة الطلب')),
            ],
          )));
        }
        final existing = snapshot.data;
        if (existing != null) {
          const labels = {'pending': 'قيد المراجعة', 'approved': 'مقبول', 'rejected': 'مرفوض'};
          return ListView(padding: const EdgeInsets.all(20), children: [
            Text('${existing['first_name']} ${existing['last_name']}',
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            Text('حالة التسجيل: ${labels[existing['status']] ?? 'غير معروفة'}'),
            Text('سنة صنع الحافلة: ${existing['bus_year']}'),
            Text('الهاتف: ${existing['phone']}'),
            Text('واتساب: ${existing['whatsapp']}'),
            if ((existing['review_note'] as String? ?? '').isNotEmpty)
              Text('ملاحظة الإدارة: ${existing['review_note']}'),
            const SizedBox(height: 16),
            FilledButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => SubscriptionScreen(repository: repository),
            )), child: const Text('الاشتراك الشهري والسنوي')),
            if (existing['status'] == 'approved' && ownerId != null)
              FilledButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => DriverTripsScreen(client: widget.client, ownerId: ownerId!),
              )), child: const Text('عروضي وجدولة رحلة')),
            TextButton(onPressed: () => setState(() => current = repository.myDriverApplication()),
              child: const Text('تحقق من حالة المراجعة')),
            if (message != null) Text(message!),
          ]);
        }
        return ListView(padding: const EdgeInsets.all(20), children: [
          const Text('طلب تسجيل صاحب حافلة', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Text('الحافلة من صنع 2010 فما فوق. إرسال الطلب لا يمنح القبول أو صلاحيات الإدارة.'),
          const SizedBox(height: 16),
          field(firstName, 'الاسم'), field(lastName, 'اللقب'),
          field(phone, 'الهاتف', keyboard: TextInputType.phone),
          field(whatsapp, 'واتساب', keyboard: TextInputType.phone),
          field(year, 'سنة صنع الحافلة', keyboard: TextInputType.number),
          OutlinedButton.icon(onPressed: busy ? null : pickPhoto,
            icon: const Icon(Icons.photo_library_outlined), label: const Text('اختيار صورة الحافلة')),
          if (photo != null) Padding(padding: const EdgeInsets.symmetric(vertical: 12),
            child: Image.memory(photo!, height: 180, cacheWidth: 800,
              fit: BoxFit.contain,
              errorBuilder: (_, error, stackTrace) => const Text('تعذّر عرض معاينة الصورة.'),
            )),
          const SizedBox(height: 12),
          FilledButton(onPressed: busy ? null : send,
            child: Text(busy ? 'جارٍ التنفيذ…' : 'إرسال الطلب للمراجعة')),
          if (message != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(message!)),
        ]);
      },
    ),
    ),
  );
}
