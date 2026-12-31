import 'package:supabase_flutter/supabase_flutter.dart';

class FanbusBackend {
  static const url = String.fromEnvironment('FANBUS_SUPABASE_URL');
  static const publicKey = String.fromEnvironment('FANBUS_PUBLISHABLE_KEY');
  // Supporter auth is phone + SMS OTP, explicitly selected by the owner.
  // The separate administrator web login remains independently protected.
  static SupabaseClient? client;
  static String? setupError;

  static bool validConfiguration(String endpoint, String key) {
    final uri = Uri.tryParse(endpoint);
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty &&
      uri.userInfo.isEmpty && uri.query.isEmpty && uri.fragment.isEmpty &&
      (uri.path.isEmpty || uri.path == '/') &&
      RegExp(r'^sb_publishable_[A-Za-z0-9_-]{10,}$').hasMatch(key);
  }

  static Future<void> initialize() async {
    if (!validConfiguration(url, publicKey)) {
      setupError = 'لم يكتمل إعداد اتصال التطبيق بالخدمة بعد.';
      return;
    }
    try {
      await Supabase.initialize(
        url: url,
        publishableKey: publicKey,
        debug: false,
        authOptions: const FlutterAuthClientOptions(
          persistSession: false,
          detectSessionInUri: false,
          autoRefreshToken: true,
        ),
      );
      client = Supabase.instance.client;
    } catch (_) {
      setupError = 'تعذّر تهيئة الاتصال. لم يُسجّل الدخول ولم تُرسل بيانات.';
    }
  }
}

String friendlyError(Object error) {
  const tripMessages = {
    'ACTIVE_SUBSCRIPTION_REQUIRED': 'يلزم اشتراك سائق مفعّل قبل إرسال أو نشر الرحلة.',
    'DRIVER_NOT_APPROVED': 'لم يُقبل تسجيل صاحب الحافلة بعد.',
    'DRIVER_NOT_FOUND': 'أرسل طلب تسجيل صاحب الحافلة أولًا.',
    'DEPARTURE_MUST_BE_FUTURE': 'اختر تاريخًا وساعة انطلاق في المستقبل.',
    'INVALID_TRIP_REQUEST': 'تحقق من بيانات الرحلة والموعد والمقاعد والأجرة ونقطتي الخريطة.',
    'TRIP_REQUEST_CONFLICT': 'هذا الطلب لا يطابق بياناته السابقة. تحقق من عروضك قبل إرسال طلب جديد.',
    'PHONE_VERIFICATION_REQUIRED': 'يلزم التحقق من رقم الهاتف قبل هذا الإجراء.',
    'LOCATION_STATE_CHANGED': 'تغيرت جلسة مشاركة الموقع. تحقق من الحالة قبل البدء من جديد.',
  };
  for (final entry in tripMessages.entries) {
    if (error.toString().contains(entry.key)) return entry.value;
  }
  if (error is AuthException) {
    return 'تعذّر الدخول. تحقق من بيانات الحساب وتأكيده والاتصال.';
  }
  if (error is PostgrestException) {
    const bookingMessages = {
      'NOT_ENOUGH_SEATS': 'اكتمل العدد أو لم يبق مقعد متاح. لم يُسجّل حجز زائد.',
      'BOOKING_CLOSED': 'الحجز مغلق لهذه الرحلة.',
      'FARE_CHANGED': 'تغيّرت أجرة الرحلة. ارجع إلى العروض واختر الرحلة بالسعر الحالي قبل الحجز.',
      'BOOKING_REQUEST_CONFLICT': 'هذا الطلب لا يطابق حجزك السابق. تحقق من حجوزاتي قبل محاولة جديدة.',
      'INVALID_BOOKING_REQUEST': 'بيانات طلب الحجز غير صالحة. لم نؤكد تسجيل مقعد.',
      'TRIP_NOT_FOUND': 'لم تعد هذه الرحلة متاحة.',
    };
    for (final entry in bookingMessages.entries) {
      if (error.message.contains(entry.key)) return entry.value;
    }
    if (error.code == 'PGRST205' || error.code == '42P01' ||
        error.code == '42883' || error.code == 'PGRST202') {
      return 'تهيئة قاعدة بيانات FANBUS غير مكتملة. لم تُعرض بيانات تجريبية بديلة.';
    }
    if (error.code == '42501') return 'انتهت الجلسة أو ليس للحساب صلاحية هذا الإجراء.';
    if (error.code == '23505') return 'يوجد طلب سابق لهذا الحساب. تحقق من حالته قبل المحاولة مجددًا.';
  }
  if (error is ArgumentError) return 'تحقق من الحقول والصورة. الصور المقبولة JPEG وPNG وWebP، حتى 5 ميغابايت.';
  if (error is StateError && error.message == 'APPLICATION_ALREADY_EXISTS') {
    return 'يوجد طلب تسجيل سابق. راجع حالته بدل إرسال طلب جديد.';
  }
  return 'تعذّر تأكيد العملية. تحقق من حالتها قبل تكرار الإرسال.';
}
