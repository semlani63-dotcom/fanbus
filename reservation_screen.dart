import 'package:flutter/material.dart';
import '../data/backend.dart';
import '../data/booking_repository.dart';
import '../data/trip_booking.dart';
import 'session_guard.dart';

class ReservationScreen extends StatefulWidget {
  const ReservationScreen({super.key, required this.repository, required this.trip});
  final BookingRepository repository;
  final FanbusTrip trip;
  @override
  State<ReservationScreen> createState() => _ReservationScreenState();
}

class _ReservationScreenState extends State<ReservationScreen> {
  late final String? ownerId;
  late final String requestKey;
  late Future<FanbusBooking?> previous;
  FanbusBooking? confirmed;
  String? message;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    ownerId = widget.repository.client.auth.currentUser?.id;
    requestKey = ownerId == null ? '' : widget.repository.requestKeyForTrip(widget.trip.id);
    previous = ownerId == null ? Future.value(null) : widget.repository.existingBookingForTrip(widget.trip.id);
  }

  Future<void> reserve() async {
    if (busy || confirmed != null) return;
    setState(() { busy = true; message = null; });
    try {
      final result = await widget.repository.reserveOneSeat(trip: widget.trip, requestKey: requestKey);
      if (mounted) setState(() => confirmed = result);
    } catch (error) {
      if (mounted) setState(() => message = friendlyError(error));
      // Never auto-submit again. A network error is not proof no seat was booked.
      try {
        final result = await widget.repository.bookingForRequest(requestKey);
        if (mounted && result != null) setState(() { confirmed = result; message = null; });
      } catch (_) {
        if (mounted) setState(() => message = 'نتيجة الحجز غير مؤكدة. تحقق من «حجوزاتي»؛ لم نكرر الإرسال تلقائيًا.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('حجز المقعد')),
    body: SessionGuard(client: widget.repository.client, expectedUserId: ownerId,
      builder: (context) => FutureBuilder<FanbusBooking?>(future: previous, builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError) return Padding(padding: const EdgeInsets.all(24), child: Column(
          mainAxisSize: MainAxisSize.min, children: [
            Text(friendlyError(snapshot.error!)),
            TextButton(onPressed: () => setState(() => previous = widget.repository.existingBookingForTrip(widget.trip.id)),
              child: const Text('تحقق من حجوزات هذه الرحلة')),
          ],
        ));
        final booking = confirmed ?? snapshot.data;
        if (booking != null) return ListView(padding: const EdgeInsets.all(20), children: [
          const Text('لديك حجز مسجل لهذه الرحلة', style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
          BookingSummary(booking: booking),
          const Text('هذا تسجيل للحجز وليس إثباتًا للدفع أو ضمانًا بانطلاق الرحلة.'),
        ]);
        final trip = widget.trip;
        return ListView(padding: const EdgeInsets.all(20), children: [
          Text('${trip.origin} ← ${trip.destination}', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          Text('${trip.busType}، صنع ${trip.busYear}'),
          Text('${algeriaDate(trip.departure)} (توقيت الجزائر)'),
          Text('المقعد: ${trip.fare} ${trip.currency}'),
          Text('المتبقي عند عرض الرحلة: ${trip.capacity.remaining} من ${trip.capacity.seats}'),
          const SizedBox(height: 16),
          const Text('الدفع للسائق نقدًا. الحجز يتوقف تلقائيًا عند اكتمال عدد الركاب بعدد المقاعد. يُراجع الخادم آخر مقعد والسعر عند التأكيد.'),
          const SizedBox(height: 20),
          FilledButton(onPressed: busy || !trip.bookingOpen ? null : reserve,
            child: Text(busy ? 'جارٍ التحقق من الحجز…' : 'حجز مقعد واحد')),
          if (message != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(message!)),
        ]);
      }),
    ),
  );
}

class BookingSummary extends StatelessWidget {
  const BookingSummary({super.key, required this.booking});
  final FanbusBooking booking;
  @override
  Widget build(BuildContext context) => Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('${booking.origin} ← ${booking.destination}', style: const TextStyle(fontWeight: FontWeight.bold)),
      Text(booking.busType),
      Text('${algeriaDate(booking.departure)} (توقيت الجزائر)'),
      Text('عدد الركاب: ${booking.passengers}'),
      Text('الأجرة المسجلة: ${booking.total} ${booking.currency}'),
      const Text('طريقة الدفع: نقدًا للسائق'),
    ],
  )));
}
