/// Confirmed capacity rule: bookings close when passenger count reaches seats.
/// This is an input/display rule, NOT a replacement for an atomic DB transaction.
class BookingCapacity {
  BookingCapacity({required this.seats, required this.passengers}) {
    if (seats <= 0 || passengers < 0 || passengers > seats) {
      throw ArgumentError('INVALID_CAPACITY_STATE');
    }
  }

  final int seats;
  final int passengers;
  int get remaining => seats - passengers;
  bool get isFull => passengers == seats;

  bool canReserve(int passengerCount) =>
      passengerCount > 0 && passengerCount <= remaining;

  BookingCapacity afterReservation(int passengerCount) {
    if (!canReserve(passengerCount)) throw StateError('NOT_ENOUGH_SEATS');
    return BookingCapacity(seats: seats, passengers: passengers + passengerCount);
  }
}
