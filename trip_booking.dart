import 'booking_capacity.dart';
import 'geo_point.dart';

String rowText(Map<String, dynamic> row, String key) {
  final value = row[key];
  if (value is! String || value.trim().isEmpty) {
    throw FormatException('MISSING_$key');
  }
  return value;
}

num rowMoney(Map<String, dynamic> row, String key) {
  final result = num.tryParse(row[key]?.toString() ?? '');
  if (result == null || !result.isFinite || result <= 0) {
    throw FormatException('INVALID_$key');
  }
  return result;
}

String algeriaDate(DateTime time) {
  final value = time.toUtc().add(const Duration(hours: 1));
  String pad(int part) => part.toString().padLeft(2, '0');
  return '${value.year}-${pad(value.month)}-${pad(value.day)} ${pad(value.hour)}:${pad(value.minute)}';
}

class FanbusTrip {
  const FanbusTrip({required this.id, required this.origin,
    required this.destination, required this.busType, required this.busYear,
    required this.departure, required this.capacity, required this.fare,
    required this.currency, required this.status, this.originPoint, this.destinationPoint, this.reviewNote = ''});
  final String id, origin, destination, busType, currency, status;
  final int busYear;
  final DateTime departure;
  final BookingCapacity capacity;
  final num fare;
  final GeoPoint? originPoint, destinationPoint;
  final String reviewNote;

  bool get bookingOpen => status == 'open' && !capacity.isFull;

  factory FanbusTrip.fromRow(Map<String, dynamic> row) {
    final year = row['bus_year'];
    final seats = row['seat_capacity'];
    final passengers = row['booked_passengers'];
    final status = rowText(row, 'status');
    if (year is! int || year < 2010 || seats is! int || passengers is! int ||
        !{'draft','pending','rejected','open','full','closed'}.contains(status)) {
      throw const FormatException('INVALID_TRIP');
    }
    final capacity = BookingCapacity(seats: seats, passengers: passengers);
    if ((status == 'open' && capacity.isFull) ||
        (status == 'full' && !capacity.isFull)) {
      throw const FormatException('INCONSISTENT_TRIP_CAPACITY');
    }
    return FanbusTrip(
      id: rowText(row, 'id'), origin: rowText(row, 'origin'),
      destination: rowText(row, 'destination'), busType: rowText(row, 'bus_type'),
      busYear: year, departure: DateTime.parse(rowText(row, 'departure_at')),
      capacity: capacity, fare: rowMoney(row, 'fare'),
      currency: rowText(row, 'currency'), status: status,
      originPoint: GeoPoint.fromRow(row, 'origin'), destinationPoint: GeoPoint.fromRow(row, 'destination'),
      reviewNote: row['review_note'] as String? ?? '',
    );
  }
}

class FanbusBooking {
  const FanbusBooking({required this.id, required this.tripId,
    required this.origin, required this.destination, required this.busType,
    required this.departure, required this.passengers, required this.fare,
    required this.total, required this.currency});
  final String id, tripId, origin, destination, busType, currency;
  final DateTime departure;
  final int passengers;
  final num fare, total;

  factory FanbusBooking.fromRow(Map<String, dynamic> row) {
    final passengers = row['passengers'];
    if (passengers is! int || passengers <= 0) {
      throw const FormatException('INVALID_BOOKING_PASSENGERS');
    }
    return FanbusBooking(
      id: rowText(row, 'id'), tripId: rowText(row, 'trip_id'),
      origin: rowText(row, 'origin'), destination: rowText(row, 'destination'),
      busType: rowText(row, 'bus_type'),
      departure: DateTime.parse(rowText(row, 'departure_at')),
      passengers: passengers, fare: rowMoney(row, 'fare'),
      total: rowMoney(row, 'total'), currency: rowText(row, 'currency'),
    );
  }
}
