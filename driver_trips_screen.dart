import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../data/backend.dart';
import '../data/driver_trips.dart';
import '../data/geo_point.dart';
import '../data/phone_auth.dart';
import '../data/trip_booking.dart';
import 'fanbus_map.dart';
import 'session_guard.dart';
import 'tracking_screen.dart';

class DriverTripsScreen extends StatefulWidget {
  const DriverTripsScreen({super.key, required this.client, required this.ownerId});
  final SupabaseClient client;
  final String ownerId;
  @override
  State<DriverTripsScreen> createState() => _DriverTripsScreenState();
}
class _DriverTripsScreenState extends State<DriverTripsScreen> {
  late final repository = DriverTripsRepository(widget.client);
  late Future<List<FanbusTrip>> data;
  int page = 0;
  void load() {
    if (widget.client.auth.currentUser?.id != widget.ownerId) return;
    setState(() { data = repository.mine(page: page); data.ignore(); });
  }
  @override
  void initState() { super.initState(); data = Future.value([]); load(); }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('عروضي وجدولة رحلة')),
    body: SessionGuard(client: widget.client, expectedUserId: widget.ownerId, builder: (_) =>
      FutureBuilder<List<FanbusTrip>>(future: data, builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError) return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(friendlyError(snapshot.error!)), TextButton(onPressed: load, child: const Text('التحقق من العروض')),
        ]));
        final trips = snapshot.data!;
        const labels = {'pending':'بانتظار موافقة الأدمن','rejected':'مرفوضة','open':'الحجز مفتوح','full':'اكتمل العدد','closed':'مغلقة','draft':'مسودة'};
        return ListView(padding: const EdgeInsets.all(20), children: [
          const Text('تحدد الأجرة والمقاعد والموعد. لا يُنشر العرض إلا بعد موافقة الأدمن.'),
          FilledButton(onPressed: () async {
            await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TripRequestScreen(client: widget.client, ownerId: widget.ownerId)));
            if (mounted) load();
          }, child: Text(repository.pending == null ? 'جدولة رحلة وإرسالها للمراجعة' : 'التحقق من طلب الرحلة السابق')),
          if (trips.isEmpty) const Text('لا توجد عروض في هذه الصفحة.'),
          for (final trip in trips) Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${trip.origin} ← ${trip.destination}', style: const TextStyle(fontSize: 20)),
            Text(labels[trip.status] ?? trip.status),
            Text('${algeriaDate(trip.departure)} بتوقيت الجزائر'),
            Text('${trip.fare} دج للمناصر، نقدًا. ${trip.capacity.passengers}/${trip.capacity.seats} مقعد'),
            if (trip.reviewNote.isNotEmpty) Text('ملاحظة الأدمن: ${trip.reviewNote}'),
            if (trip.status == 'open' || trip.status == 'full') OutlinedButton(onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => TrackingScreen(client: widget.client, tripId: trip.id, driver: true))),
              child: const Text('موقع الحافلة ومشاركة التتبّع')),
          ]))),
          Wrap(alignment: WrapAlignment.spaceBetween, children: [
            TextButton(onPressed: page == 0 ? null : () { page--; load(); }, child: const Text('السابق')),
            TextButton(onPressed: load, child: const Text('التحقق من العروض')),
            TextButton(onPressed: trips.length < DriverTripsRepository.pageSize ? null : () { page++; load(); }, child: const Text('التالي')),
          ]),
        ]);
      })),
  );
}

class TripRequestScreen extends StatefulWidget {
  const TripRequestScreen({super.key, required this.client, required this.ownerId});
  final SupabaseClient client;
  final String ownerId;
  @override
  State<TripRequestScreen> createState() => _TripRequestScreenState();
}
class _TripRequestScreenState extends State<TripRequestScreen> {
  late final repository = DriverTripsRepository(widget.client);
  final origin = TextEditingController(), destination = TextEditingController(), busType = TextEditingController();
  final seats = TextEditingController(), fare = TextEditingController();
  GeoPoint? originPoint, destinationPoint;
  DateTime? departure;
  TripDraft? frozen;
  bool busy = false;
  String? message;
  final requestKey = const Uuid().v4();
  @override
  void initState() {
    super.initState();
    if (widget.client.auth.currentUser?.id == widget.ownerId) {
      frozen = repository.pending;
      final old = frozen;
      if (old != null) {
        origin.text = old.origin; destination.text = old.destination; busType.text = old.busType;
        seats.text = '${old.seats}'; fare.text = '${old.fare}';
        originPoint = old.originPoint; destinationPoint = old.destinationPoint; departure = old.departure;
      }
    }
  }
  @override
  void dispose() { for (final field in [origin,destination,busType,seats,fare]) { field.dispose(); } super.dispose(); }
  Future<void> chooseDate() async {
    final now = DateTime.now().toUtc().add(const Duration(hours: 1));
    final day = await showDatePicker(context: context, initialDate: DateTime(now.year,now.month,now.day),
      firstDate: DateTime(now.year,now.month,now.day), lastDate: DateTime(2100));
    if (day == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay(hour: now.hour, minute: now.minute));
    if (time == null || !mounted) return;
    setState(() => departure = DateTime.utc(day.year,day.month,day.day,time.hour,time.minute).subtract(const Duration(hours: 1)));
  }
  Future<void> choosePoint(bool first) async {
    final value = await Navigator.of(context).push<GeoPoint>(MaterialPageRoute(builder: (_) => PointPickerScreen(
      title: first ? 'نقطة الانطلاق' : 'الوجهة', initial: first ? originPoint : destinationPoint)));
    if (value != null && mounted) setState(() { if (first) { originPoint = value; } else { destinationPoint = value; } });
  }
  Future<void> submit({bool checkOnly = false}) async {
    if (busy || widget.client.auth.currentUser?.id != widget.ownerId) return;
    if (!checkOnly && frozen == null) {
      final count = int.tryParse(asciiDigits(seats.text.trim()));
      final priceText = asciiDigits(fare.text.trim()).replaceAll(',', '.').replaceAll('٫', '.');
      final price = num.tryParse(priceText);
      if (origin.text.trim().isEmpty || origin.text.trim().length > 200 || destination.text.trim().isEmpty || destination.text.trim().length > 200 ||
          busType.text.trim().isEmpty || busType.text.trim().length > 100 || count == null || count <= 0 || count > 2147483647 ||
          !RegExp(r'^[0-9]+(\.[0-9]{1,2})?$').hasMatch(priceText) || price == null || !price.isFinite || price <= 0 || price >= 10000000000 ||
          departure == null || originPoint == null || destinationPoint == null) {
        setState(() => message = 'أكمل الوجهة والحافلة والتاريخ والساعة ونقطتي الخريطة، وأدخل عدد مقاعد موجبًا وأجرة صحيحة.'); return;
      }
      frozen = TripDraft(requestKey: requestKey, origin: origin.text, destination: destination.text,
        busType: busType.text, departure: departure!, seats: count, fare: price,
        originPoint: originPoint!, destinationPoint: destinationPoint!);
    }
    setState(() { busy = true; message = null; });
    try {
      final trip = checkOnly ? await repository.checkPending() : await repository.submit(frozen!);
      if (!mounted) return;
      if (trip != null) { Navigator.of(context).pop(); }
      else { setState(() => message = 'لم يظهر الطلب بعد. لا يعني ذلك أنه فشل؛ يمكنك إعادة الطلب نفسه بالمعرّف والبيانات نفسيهما.'); }
    } catch (error) {
      if (mounted && widget.client.auth.currentUser?.id == widget.ownerId) setState(() { frozen = repository.pending; message = friendlyError(error); });
    } finally { if (mounted) setState(() => busy = false); }
  }
  Widget field(TextEditingController controller, String label, {bool numeric = false}) => Padding(
    padding: const EdgeInsets.only(bottom: 12), child: TextField(controller: controller, enabled: !busy && frozen == null,
      keyboardType: numeric ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
      decoration: InputDecoration(labelText: label)));
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('تاريخ الرحلة وطلب النشر')),
    body: SessionGuard(client: widget.client, expectedUserId: widget.ownerId, builder: (_) => ListView(padding: const EdgeInsets.all(20), children: [
      const Text('لجميع ولايات الجزائر. الأجرة للمناصر وليست اشتراك السائق. لا ينشأ عرض منشور تلقائيًا.'),
      const SizedBox(height: 12), field(origin,'الولاية ونقطة الانطلاق'), field(destination,'الولاية والوجهة'),
      field(busType,'نوع الحافلة'), field(seats,'عدد مقاعد هذه الحافلة',numeric: true), field(fare,'أجرة المناصر بالدينار الجزائري',numeric: true),
      OutlinedButton(onPressed: busy || frozen != null ? null : chooseDate,
        child: Text(departure == null ? 'اختيار التاريخ والساعة' : '${algeriaDate(departure!)} بتوقيت الجزائر')),
      OutlinedButton(onPressed: busy || frozen != null ? null : () => choosePoint(true), child: Text(originPoint == null ? 'تحديد نقطة الانطلاق على الخريطة' : 'نقطة الانطلاق محددة')),
      OutlinedButton(onPressed: busy || frozen != null ? null : () => choosePoint(false), child: Text(destinationPoint == null ? 'تحديد الوجهة على الخريطة' : 'نقطة الوجهة محددة')),
      if (frozen != null) const Text('نحتفظ بنفس بيانات الطلب للتحقق من نتيجته ومنع تكراره عند انقطاع الاتصال. بعد إعادة تشغيل التطبيق بالكامل راجع قائمة عروضك قبل إنشاء طلب آخر.'),
      FilledButton(onPressed: busy ? null : submit, child: Text(busy ? 'جارٍ التنفيذ…' : frozen == null ? 'إرسال للأدمن للموافقة' : 'إعادة نفس الطلب دون تغييره')),
      if (frozen != null) TextButton(onPressed: busy ? null : () => submit(checkOnly: true), child: const Text('التحقق من وصول الطلب السابق')),
      if (message != null) Text(message!),
    ])),
  );
}
