import 'package:supabase_flutter/supabase_flutter.dart';
import 'trip_booking.dart';

class BookingRepository {
  BookingRepository(this.client);
  final SupabaseClient client;
  static const pageSize = 20;
  // Idempotency identifiers, not auth secrets. Scoped by account and trip.
  // Keep the same request across route changes after uncertain network results.
  static final Map<String, String> _requestKeys = {};

  String requestKeyForTrip(String tripId) => _requestKeys.putIfAbsent(
    '$userId|$tripId', () => '$tripId:${DateTime.now().microsecondsSinceEpoch}',
  );

  Future<FanbusBooking?> existingBookingForTrip(String tripId) async {
    final id = userId;
    final row = await client.from('fanbus_bookings').select()
      .eq('fan_id', id).eq('trip_id', tripId)
      .order('created_at', ascending: false).limit(1).maybeSingle();
    if (userId != id) throw StateError('SESSION_CHANGED');
    return row == null ? null : FanbusBooking.fromRow(row);
  }

  String get userId {
    final user = client.auth.currentUser;
    if (user == null) throw StateError('LOGIN_REQUIRED');
    return user.id;
  }

  Future<List<FanbusTrip>> trips({int page = 0}) async {
    userId;
    if (page < 0) throw ArgumentError('INVALID_PAGE');
    final rows = await client.from('fanbus_trips')
      .select('id,origin,destination,bus_type,bus_year,departure_at,seat_capacity,booked_passengers,fare,currency,status,origin_lat,origin_lng,destination_lat,destination_lng,review_note')
      .inFilter('status', ['open','full'])
      .gt('departure_at', DateTime.now().toUtc().toIso8601String())
      .order('departure_at').order('id')
      .range(page * pageSize, (page + 1) * pageSize - 1);
    return rows.map(FanbusTrip.fromRow).toList(growable: false);
  }

  Future<List<FanbusBooking>> myBookings({int page = 0}) async {
    final id = userId;
    if (page < 0) throw ArgumentError('INVALID_PAGE');
    final rows = await client.from('fanbus_bookings')
      .select('id,trip_id,origin,destination,bus_type,departure_at,passengers,fare,total,currency')
      .eq('fan_id', id).order('created_at', ascending: false).order('id')
      .range(page * pageSize, (page + 1) * pageSize - 1);
    if (userId != id) throw StateError('SESSION_CHANGED');
    return rows.map(FanbusBooking.fromRow).toList(growable: false);
  }

  Future<FanbusBooking?> bookingForRequest(String requestKey) async {
    final id = userId;
    final row = await client.from('fanbus_bookings').select()
      .eq('fan_id', id).eq('request_key', requestKey).maybeSingle();
    if (userId != id) throw StateError('SESSION_CHANGED');
    return row == null ? null : FanbusBooking.fromRow(row);
  }

  Future<FanbusBooking> reserveOneSeat({
    required FanbusTrip trip, required String requestKey,
  }) async {
    final id = userId;
    if (requestKey.isEmpty || requestKey.length > 128) {
      throw ArgumentError('INVALID_REQUEST_KEY');
    }
    // Capacity and fare are enforced again by the atomic server RPC.
    // No automatic retry, payment capture, or departure confirmation occurs.
    final response = await client.rpc('fanbus_reserve', params: {
      'p_trip_id': trip.id,
      'p_request_key': requestKey,
      'p_expected_fare': trip.fare,
      'p_passengers': 1,
    });
    if (userId != id) throw StateError('SESSION_CHANGED');
    if (response is! Map) throw const FormatException('INVALID_BOOKING_RESPONSE');
    return FanbusBooking.fromRow(Map<String, dynamic>.from(response));
  }
}
