import 'package:supabase_flutter/supabase_flutter.dart';
import 'geo_point.dart';
import 'trip_booking.dart';

class TripDraft {
  const TripDraft({required this.requestKey, required this.origin, required this.destination,
    required this.busType, required this.departure, required this.seats, required this.fare,
    required this.originPoint, required this.destinationPoint});
  final String requestKey, origin, destination, busType;
  final DateTime departure;
  final int seats;
  final num fare;
  final GeoPoint originPoint, destinationPoint;
  Map<String, dynamic> get params => {
    'p_request_key': requestKey, 'p_origin': origin.trim(), 'p_destination': destination.trim(),
    'p_bus_type': busType.trim(), 'p_departure_at': departure.toUtc().toIso8601String(),
    'p_seat_capacity': seats, 'p_fare': fare,
    'p_origin_lat': originPoint.latitude, 'p_origin_lng': originPoint.longitude,
    'p_destination_lat': destinationPoint.latitude, 'p_destination_lng': destinationPoint.longitude,
  };
}

class DriverTripsRepository {
  DriverTripsRepository(this.client);
  final SupabaseClient client;
  static const pageSize = 20;
  static final Map<String, TripDraft> _pending = {};
  String get userId {
    final id = client.auth.currentUser?.id;
    if (id == null) throw StateError('LOGIN_REQUIRED');
    return id;
  }
  TripDraft? get pending => _pending[userId];
  Future<List<FanbusTrip>> mine({int page = 0}) async {
    final id = userId;
    if (page < 0) throw ArgumentError('INVALID_PAGE');
    final rows = await client.from('fanbus_trips').select().eq('driver_id', id)
      .order('created_at', ascending: false).order('id')
      .range(page * pageSize, (page + 1) * pageSize - 1);
    if (userId != id) throw StateError('SESSION_CHANGED');
    return rows.map(FanbusTrip.fromRow).toList(growable: false);
  }
  Future<FanbusTrip?> checkPending() async {
    final id = userId;
    final draft = _pending[id];
    if (draft == null) return null;
    final row = await client.from('fanbus_trips').select().eq('driver_id', id)
      .eq('client_request_key', draft.requestKey).maybeSingle();
    if (userId != id) throw StateError('SESSION_CHANGED');
    if (row == null) return null;
    final trip = FanbusTrip.fromRow(row);
    _pending.remove(id);
    return trip;
  }
  Future<FanbusTrip> submit(TripDraft draft) async {
    final id = userId;
    final existing = _pending[id];
    if (existing != null && !identical(existing, draft)) throw StateError('PENDING_TRIP_REQUEST');
    _pending[id] = draft;
    try {
      final result = await client.rpc('fanbus_submit_trip', params: draft.params);
      if (userId != id) throw StateError('SESSION_CHANGED');
      if (result is! Map) throw const FormatException('INVALID_TRIP_RESPONSE');
      final trip = FanbusTrip.fromRow(Map<String, dynamic>.from(result));
      _pending.remove(id);
      return trip;
    } on PostgrestException catch (error) {
      const rejected = ['DRIVER_NOT_APPROVED','DRIVER_NOT_FOUND','ACTIVE_SUBSCRIPTION_REQUIRED',
        'DEPARTURE_MUST_BE_FUTURE','INVALID_TRIP_REQUEST','PHONE_VERIFICATION_REQUIRED'];
      if (error.code == 'P0001' && rejected.any(error.message.contains)) _pending.remove(id);
      rethrow;
    }
  }
}
