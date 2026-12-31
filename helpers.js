export function validConfig(value) {
  try {
    const url = new URL(value.supabaseUrl);
    if (url.protocol !== 'https:' || url.username || url.password || url.search || url.hash || url.pathname !== '/') return false;
    // This build accepts Supabase's public publishable key format only.
    return /^sb_publishable_[A-Za-z0-9_-]{10,}$/.test(value.publishableKey);
  } catch { return false; }
}
export function amount(value) {
  if (value === null || value === '' || value === undefined) return null;
  const result = Number(value);
  if (!Number.isFinite(result) || result <= 0 || result >= 10000000000 || Math.abs(result * 100 - Math.round(result * 100)) > 0.0001) return null;
  return result;
}
export function money(value) {
  const parsed = amount(value);
  return parsed === null ? 'لم يُحدّد السعر' : new Intl.NumberFormat('ar-DZ', { style: 'currency', currency: 'DZD' }).format(parsed);
}
export function dateText(value) {
  if (!value) return 'لا يوجد';
  const date = new Date(value);
  if (!Number.isFinite(date.getTime())) return 'تاريخ غير صالح';
  return new Intl.DateTimeFormat('ar-DZ', { dateStyle: 'medium', timeStyle: 'short', timeZone: 'Africa/Algiers' }).format(date);
}
export function storagePath(value) {
  const parts = String(value || '').split('/');
  if (parts.length < 2 || parts.some(part => !part || part === '.' || part === '..')) throw new Error('INVALID_BUS_PHOTO');
  return parts.map(encodeURIComponent).join('/');
}
export function messageFor(error) {
  const text = String(error?.message || '');
  const messages = {
    ADMIN_REQUIRED: 'هذا الحساب لا يملك صلاحية إدارة FANBUS.',
    LOGIN_REQUIRED: 'انتهت الجلسة. سجّل الدخول من جديد.',
    DRIVER_NOT_APPROVED: 'يجب قبول تسجيل السائق قبل تفعيل اشتراكه.',
    PRICE_NOT_CONFIGURED: 'حدّد سعر الاشتراك أولًا.',
    PRICE_CHANGED: 'تغيّر السعر. أعد تحميل الأسعار قبل التفعيل.',
    ACTIVE_SUBSCRIPTION_EXISTS: 'للسائق اشتراك نشط. لم تُضف مدة أو تُغيّر الاشتراك.',
    VERIFY_PAYMENT_FIRST: 'تحقّق من وصول المبلغ قبل التفعيل.',
    INVALID_PRICE: 'أدخل سعرًا موجبًا بمنزلتين عشريتين كحد أقصى.',
    REQUEST_CONFLICT: 'هذا الطلب لا يطابق عملية التفعيل السابقة.',
    DRIVER_NOT_FOUND: 'لم يُعثر على السائق.',
    ACTIVE_SUBSCRIPTION_REQUIRED: 'يلزم اشتراك سائق مفعّل قبل نشر الرحلة.',
    TRIP_ALREADY_REVIEWED: 'هذه الرحلة روجعت بالفعل. حدّث القائمة للتحقق من القرار المسجل.',
    DEPARTURE_MUST_BE_FUTURE: 'موعد الانطلاق مضى؛ لا يمكن نشر الرحلة للحجز.',
    INVALID_TRIP_REVIEW: 'قرار مراجعة الرحلة غير صالح.',
    TRIP_NOT_FOUND: 'لم يُعثر على الرحلة.',
    INVALID_BUS_PHOTO: 'مسار صورة الحافلة غير صالح.',
    REQUEST_FAILED: 'تعذّر تنفيذ الطلب. تحقق من الإعدادات والاتصال.',
    INVALID_RESPONSE: 'استجابة الخادم غير متوقعة.',
    INVALID_PAYMENT_SETTINGS: 'أدخل تعليمات التحويل ورقم واتساب دوليًا يبدأ بعلامة +، أو اترك الحقلين فارغين لإخفائهما.',
    PAYMENT_SETTINGS_CHANGED: 'تغيرت تعليمات الدفع منذ قراءتها. اقرأ الحالة المحفوظة قبل حفظ تعديل آخر.',
    PAYMENT_SETTINGS_NOT_LOADED: 'اقرأ تعليمات الدفع المحفوظة قبل التعديل أو إعادة المحاولة.',
    PAYMENT_SETTINGS_NOT_CONFIGURED: 'تهيئة إعدادات الدفع في قاعدة البيانات غير مكتملة.',
    TIMEOUT: 'انتهت مهلة الاتصال. نتيجة العملية غير مؤكدة؛ حدّث القائمة قبل أي محاولة أخرى.'
  };
  for (const [code, message] of Object.entries(messages)) if (text.includes(code)) return message;
  if (text.includes('Invalid login credentials')) return 'بيانات الدخول غير صحيحة.';
  if (text.includes('Email not confirmed')) return 'يجب تأكيد البريد الإلكتروني أولًا.';
  if (text.includes('Failed to fetch')) return 'تعذّر الاتصال بالخادم. تحقق من الشبكة وإعدادات الاستضافة.';
  return 'تعذّر إتمام العملية. راجع الإعدادات أو سجل الخادم؛ لم نؤكد نجاحها.';
}
