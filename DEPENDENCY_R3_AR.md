# تبعيات FANBUS r3 وحالة البناء

مصدر العمل الحالي يطلب Dart>=3.12.0 <4.0.0 وFlutter>=3.44.0. حزم المصدر المثبتة: supabase_flutter2.18.6، image_picker1.2.4، flutter_map8.4.0، latlong2 0.10.1، geolocator14.2.0، uuid4.5.1. راجع pubspec.yaml بوصفه الإعداد الفعلي.

فحص المكتبات ليس حل التبعيات: لا pubspec.lock مولد، ولا Flutter/Dart متاحان هنا، ولم ينفذ analyze أو أي من اختباراتDart44 أو APK. التبعيات العابرة وAndroid ودمج الإضافات تحتاج بيئة Flutter فعلية.

قُرئ image_picker1.2.4 بعد إذن18:52. وقُرئ geolocator_platform_interface4.5.0 بعد إذن19:39: Position.timestamp معرف كـfinal DateTime غير nullable، مطابق للاستخدام الحالي. لا حاجز تنزيل معلق لهذا التوقيع.

Codemagic المحلي: إنشاء مشروعAndroid معزول، نسخ lib/test وpubspec، ثم pub get وanalyze والاختبارات. مرحلةAPK تتطلب إعداداتSupabase العامة وtiles ونسب الخريطة صراحة. هذا YAML محلي غير مرفوع للمستودع وغير منفذ، ولا ينشر قاعدة البيانات أو الأدمن ولا يضبطSMS.

الخطوة العملية التالية تحتاج وصولًا مصرحًا للمستودع وبيئة CI. تشغيل بناء على المصدر البعيد القديم لا يختبر هذا المصدر المحلي. لا تطلب مفاتيح إدارية في المحادثة ولا تضعها فيAPK أوadmin/config.js.
