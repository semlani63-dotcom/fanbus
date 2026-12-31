# فحص تاريخي لتبعيات r2، 30 ديسمبر 2026

هذا سجل المرحلة السابقة، وليس قيد SDK الحالي. راجع DEPENDENCY_R3_AR.md وpubspec.yaml لمصدر r3؛ لا تستنتج حدوده من أرقام r2 أدناه.

هذا فحص توثيق وتواقيع مصدر مكتبات، وليس flutter pub get أو تحليلًا أو بناء APK.

- supabase_flutter 2.18.6: قُرئ الأرشيف الرسمي. الحد المعلن Dart>=3.9 وFlutter>=3.35. تواقيع initialize(publishableKey:) وFlutterAuthClientOptions(persistSession:,detectSessionInUri:,autoRefreshToken:) مطابقة لاستخدام المصدر.
- image_picker 1.2.4: قُرئ الأرشيف الرسمي بعد إذن مستقل من التاجر18:52. الحد المعلن Dart^3.11 وFlutter>=3.41، ودعم Android SDK24 أو أحدث (Android7+). تواقيع pickImage وretrieveLostData وLostDataResponse.files مطابقة لاستخدام المصدر.
- عُدّل pubspec ليصرّح صراحة بحدي Dart>=3.11 وFlutter>=3.41. نسخة المكتبتين مثبتة في الملف، لكن لا pubspec.lock ناتج عن حل التبعيات هنا.
- مصدر Flutter الرسمي لفرع stable يحدد flutter.minSdkVersion=24، ووثائق Android تشرح أن القالب يستخدم قيمة Flutter الافتراضية. سير Codemagic ينشئ قالبًا جديدًا ويترك القيمة الافتراضية، فلا يلزم ترقيع Gradle على أساس تخمين.
- تبقى الحاجة إلى تشغيل flutter pub get وanalyze والاختبارات وبناء فعلي؛ حل التبعيات والاعتماديات العابرة ودمج Android لا تثبت من README وحده. لا دعم مضمون لهواتف أقدم من Android7 في هذا الأساس.

## أدلة عامة

https://pub.dev/packages/image_picker
https://pub.dev/api/archives/image_picker-1.2.4.tar.gz
https://pub.dev/api/archives/supabase_flutter-2.18.6.tar.gz
https://github.com/flutter/flutter/blob/stable/packages/flutter%5Ftools/gradle/src/main/kotlin/FlutterExtension.kt
https://docs.flutter.dev/deployment/android

الأرشيفان ومقتطف مصدر Flutter قُرئا، ولم تُشغّل أدوات البناء في البيئة الحالية.
