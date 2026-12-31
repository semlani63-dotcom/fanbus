import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../data/backend.dart';
import '../data/booking_repository.dart';
import '../data/trip_booking.dart';
import 'reservation_screen.dart';
import 'session_guard.dart';

class LiveTripsScreen extends StatelessWidget {
  const LiveTripsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final client = FanbusBackend.client;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Padding(padding: EdgeInsets.all(20), child: Column(
        crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('إلى الملعب، معًا', style: TextStyle(fontSize: 27, fontWeight: FontWeight.bold)),
          SizedBox(height: 8),
          Text('رحلات المناصرين عبر جميع ولايات الجزائر'),
        ],
      )),
      Expanded(child: client == null
        ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(FanbusBackend.setupError ?? 'الاتصال غير مهيأ بعد.')))
        : StreamBuilder<AuthState>(stream: client.auth.onAuthStateChange, builder: (context, snapshot) {
          final user = client.auth.currentUser;
          if (user == null) return const Center(child: Text('سجّل الدخول من «حسابي» لعرض الرحلات.'));
          return TripPage(key: ValueKey(user.id), client: client, ownerId: user.id);
        })),
    ]);
  }
}

class TripPage extends StatefulWidget {
  const TripPage({super.key, required this.client, required this.ownerId});
  final SupabaseClient client;
  final String ownerId;
  @override
  State<TripPage> createState() => _TripPageState();
}

class _TripPageState extends State<TripPage> {
  late final repository = BookingRepository(widget.client);
  late Future<List<FanbusTrip>> data;
  int page = 0;
  bool loading = false;
  @override
  void initState() { super.initState(); go(0); }

  void go(int target) {
    if (loading || target < 0 || widget.client.auth.currentUser?.id != widget.ownerId) return;
    setState(() {
      page = target;
      loading = true;
      data = repository.trips(page: page).whenComplete(() {
        if (mounted) setState(() => loading = false);
      });
      data.ignore(); // A hidden signed-out screen must not emit an unhandled future error.
    });
  }

  @override
  Widget build(BuildContext context) => SessionGuard(
    client: widget.client, expectedUserId: widget.ownerId,
    builder: (context) => FutureBuilder<List<FanbusTrip>>(future: data, builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(
        mainAxisSize: MainAxisSize.min, children: [
          Text(friendlyError(snapshot.error!)),
          TextButton(onPressed: loading ? null : () => go(page), child: const Text('تحقق من اتصال الرحلات')),
        ],
      )));
      final trips = snapshot.data!;
      return ListView(padding: const EdgeInsets.symmetric(horizontal: 20), children: [
        if (trips.isEmpty) Text(page == 0 ? 'لا توجد عروض منشورة حاليًا.' : 'لا توجد عروض إضافية في هذه الصفحة.'),
        for (final trip in trips)
          Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('${trip.origin} ← ${trip.destination}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text('${trip.busType}، صنع ${trip.busYear}'),
              Text('${algeriaDate(trip.departure)} (توقيت الجزائر)'),
              Text('المحجوز: ${trip.capacity.passengers} / ${trip.capacity.seats}، المتبقي: ${trip.capacity.remaining}'),
              Text('سعر المقعد: ${trip.fare} ${trip.currency}، الدفع نقدًا للسائق'),
              const SizedBox(height: 10),
              FilledButton(onPressed: trip.bookingOpen ? () async {
                await Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => ReservationScreen(repository: repository, trip: trip),
                ));
                if (mounted) go(page);
              } : null, child: Text(trip.capacity.isFull ? 'اكتمل العدد، الحجز مغلق' : 'اختيار الرحلة')),
            ],
          ))),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          TextButton(onPressed: loading || page == 0 ? null : () => go(page - 1), child: const Text('السابق')),
          TextButton(onPressed: loading ? null : () => go(page), child: const Text('تحقق من المقاعد')),
          TextButton(onPressed: loading || trips.length < BookingRepository.pageSize ? null : () => go(page + 1), child: const Text('التالي')),
        ]),
      ]);
    }),
  );
}
