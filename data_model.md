# FANBUS — مقترح بنية البيانات الأصلي، ليس اتفاقًا معتمدًا

مرجع النطاق الحالي `AGREEMENT_AR.md` وحالة التنفيذ `STATUS_AR.md`. التفاصيل التالية محفوظة من المصدر الأول فقط، ولا تثبت اعتماد QR أو جمع الوثائق أو مراجعة كل رحلة أو الدفع الإلكتروني أو أي قاعدة حجز جديدة.


## profiles
- id (UUID، مرتبط بمستخدم المصادقة)
- full_name
- phone
- preferred_language (ar/fr/en)
- role (fan/driver/admin)
- status (pending/active/rejected/suspended)

## driver_verifications
- id
- driver_id
- identity_document_path
- vehicle_document_path
- vehicle_registration
- review_status (pending/approved/rejected)
- reviewed_by
- reviewed_at

## trips
- id
- driver_id
- origin_name
- destination_name
- departure_at
- available_seats
- price
- status (draft/pending_review/approved/rejected/cancelled/completed)
- reviewed_by
- reviewed_at

## bookings
- id
- trip_id
- fan_id
- seats_count
- total_amount
- payment_status (unpaid/pending/paid/failed/refunded)
- booking_status (pending/confirmed/cancelled)
- qr_token_hash

## قواعد مهمة
- لا يستطيع السائق نشر رحلة مباشرة؛ ينشئها بحالة pending_review.
- لا تظهر الرحلة للمشجعين إلا إذا كانت approved.
- لا يُفعّل حساب السائق إلا بعد موافقة الإدارة على الوثائق.
- لا يُقبل QR إلا إذا كان الحجز مؤكداً وغير مستخدم.
- يجب فرض صلاحيات الوصول على مستوى قاعدة البيانات، وعدم الاعتماد على إخفاء الأزرار في التطبيق فقط.
