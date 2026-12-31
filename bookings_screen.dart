import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../data/backend.dart';
import '../data/booking_repository.dart';
import '../data/trip_booking.dart';
import 'reservation_screen.dart';
import 'session_guard.dart';
import 'tracking_screen.dart';

class PersonalBookingsScreen extends StatelessWidget {
  const PersonalBookingsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final client = FanbusBackend.client;
    if (client == null) return Center(child: Padding(padding: const EdgeInsets.all(24),
      child: Text(FanbusBackend.setupError ?? 'الاتصال غير مهيأ بعد.')));
    return StreamBuilder<AuthState>(stream: client.auth.onAuthStateChange, builder: (context, snapshot) {
      final user = client.auth.currentUser;
      if (user == null) return const Center(child: Text('سجّل الدخول من «حسابي» لعرض حجوزاتك.'));
      return BookingPage(key: ValueKey(user.id), client: client, ownerId: user.id);
    });
  }
}

class BookingPage extends StatefulWidget {
  const BookingPage({super.key, required this.client, required this.ownerId});
  final SupabaseClient client;
  final String ownerId;
  @override
  State<BookingPage> createState() => _BookingPageState();
}

class _BookingPageState extends State<BookingPage> {
  late final repository = BookingRepository(widget.client);
  late Future<List<FanbusBooking>> data;
  int page = 0;
  bool loading = false;
  @override
  void initState() { super.initState(); go(0); }

  void go(int target) {
    if (loading || target < 0 || widget.client.auth.currentUser?.id != widget.ownerId) return;
    setState(() {
      loading = true;
      page = target;
      data = repository.myBookings(page: page).whenComplete(() {
        if (mounted) setState(() => loading = false);
      });
      data.ignore(); // A hidden signed-out screen must not emit an unhandled future error.
    });
  }

  @override
  Widget build(BuildContext context) => SessionGuard(client: widget.client,
    expectedUserId: widget.ownerId,
    builder: (context) => FutureBuilder<List<FanbusBooking>>(future: data, builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(
        mainAxisSize: MainAxisSize.min, children: [
          Text(friendlyError(snapshot.error!)),
          TextButton(onPressed: loading ? null : () => go(page), child: const Text('تحقق من حجوزاتي')),
        ],
      )));
      final bookings = snapshot.data!;
      return ListView(padding: const EdgeInsets.all(20), children: [
        const Text('حجوزاتي', style: TextStyle(fontSize: 25, fontWeight: FontWeight.bold)),
        if (bookings.isEmpty) Text(page == 0 ? 'لا توجد حجوزات مسجلة لهذا الحساب.' : 'لا توجد حجوزات إضافية في هذه الصفحة.'),
        for (final booking in bookings) ...[
          BookingSummary(booking: booking),
          TextButton.icon(icon: const Icon(Icons.map_outlined), label: const Text('الخريطة وموقع حافلتي'),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TrackingScreen(client: widget.client, tripId: booking.tripId)))),
        ],
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          TextButton(onPressed: loading || page == 0 ? null : () => go(page - 1), child: const Text('السابق')),
          TextButton(onPressed: loading ? null : () => go(page), child: const Text('تحقق من الحجوزات')),
          TextButton(onPressed: loading || bookings.length < BookingRepository.pageSize ? null : () => go(page + 1), child: const Text('التالي')),
        ]),
      ]);
    }),
  );
}
