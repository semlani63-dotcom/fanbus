import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fanbus/data/backend.dart';
import 'package:fanbus/data/phone_auth.dart';
import 'package:fanbus/data/booking_capacity.dart';
import 'package:fanbus/data/driver_application.dart';
import 'package:fanbus/data/fanbus_repository.dart';
import 'package:fanbus/data/trip_booking.dart';
import 'package:fanbus/main.dart';

DriverApplication application({int year = 2010, String first = 'الاسم',
  String last = 'اللقب', String phone = '0550000000', String whatsapp = '0550000000'}) =>
    DriverApplication(firstName: first, lastName: last, phone: phone,
      whatsapp: whatsapp, busYear: year);

void main() {
  group('Agreed driver fields and year boundary', () {
    test('2010 included', () => expect(application().validate(2026), isNull));
    test('2009 rejected', () => expect(application(year: 2009).validate(2026), isNotNull));
    test('current year included', () => expect(application(year: 2026).validate(2026), isNull));
    test('future year rejected', () => expect(application(year: 2027).validate(2026), isNotNull));
    test('blank first name rejected', () => expect(application(first: '  ').validate(2026), isNotNull));
    test('blank last name rejected', () => expect(application(last: '').validate(2026), isNotNull));
    test('long first name rejected', () => expect(application(first: List.filled(101, 'a').join()).validate(2026), isNotNull));
    test('phone missing rejected', () => expect(application(phone: '').validate(2026), isNotNull));
    test('WhatsApp missing rejected', () => expect(application(whatsapp: '').validate(2026), isNotNull));
    test('RPC has exactly the six approved fields and no admin/status', () {
      final params = application(first: ' الاسم ', last: ' اللقب ').toRpc('uid/bus.jpg');
      expect(params.keys.toSet(), {
        'p_first_name', 'p_last_name', 'p_phone', 'p_whatsapp', 'p_bus_year', 'p_bus_photo_path',
      });
      expect(params['p_first_name'], 'الاسم');
      expect(params['p_last_name'], 'اللقب');
      expect(params['p_bus_year'], 2010);
      expect(params['p_bus_photo_path'], 'uid/bus.jpg');
    });
  });

  group('Public configuration only', () {
    const key = 'sb_publishable_01234567890123456789';
    test('HTTPS public config accepted', () => expect(FanbusBackend.validConfiguration('https://example.supabase.co', key), isTrue));
    test('HTTP rejected', () => expect(FanbusBackend.validConfiguration('http://example.supabase.co', key), isFalse));
    test('credentials in URL rejected', () => expect(FanbusBackend.validConfiguration('https://user:pass@example.supabase.co', key), isFalse));
    test('path rejected', () => expect(FanbusBackend.validConfiguration('https://example.supabase.co/path', key), isFalse));
    test('query rejected', () => expect(FanbusBackend.validConfiguration('https://example.supabase.co?q=1', key), isFalse));
    test('secret key format rejected', () => expect(FanbusBackend.validConfiguration('https://example.supabase.co', 'sb_secret_not_a_real_key'), isFalse));
    test('blank config rejected', () => expect(FanbusBackend.validConfiguration('', ''), isFalse));
    test('Algerian mobile phone is normalized', () => expect(normalizedPhone('0550000000'), '+213550000000'));
    test('Arabic phone digits are normalized', () => expect(normalizedPhone('٠٥٥٠٠٠٠٠٠٠'), '+213550000000'));
    test('international phone is preserved', () => expect(normalizedPhone('+213550000000'), '+213550000000'));
    test('phone text is rejected', () => expect(normalizedPhone('abc'), isNull));
    test('Arabic OTP is normalized', () => expect(normalizedOtp('١٢٣٤٥٦'), '123456'));
    test('short OTP is rejected', () => expect(normalizedOtp('123'), isNull));
  });

  group('Image signature precheck (not full image decoding)', () {
    test('JPEG signature', () => expect(FanbusRepository.photoFormat(Uint8List.fromList([255,216,255,1])), ('jpg','image/jpeg')));
    test('PNG signature', () => expect(FanbusRepository.photoFormat(Uint8List.fromList([137,80,78,71,13,10,26,10])), ('png','image/png')));
    test('WebP signature', () => expect(FanbusRepository.photoFormat(Uint8List.fromList('RIFFxxxxWEBP'.codeUnits)), ('webp','image/webp')));
    test('empty rejected', () => expect(FanbusRepository.photoFormat(Uint8List(0)), isNull));
    test('text rejected', () => expect(FanbusRepository.photoFormat(Uint8List.fromList('<html>bad</html>'.codeUnits)), isNull));
    test('incomplete PNG rejected', () => expect(FanbusRepository.photoFormat(Uint8List.fromList([137,80,78,71])), isNull));
  });

  group('Trip and booking server contracts', () {
    Map<String, dynamic> tripRow() => {
      'id': 'test-trip', 'origin': 'Origin', 'destination': 'Destination',
      'bus_type': 'Bus', 'bus_year': 2010,
      'departure_at': '2026-12-31T12:00:00Z',
      'seat_capacity': 40, 'booked_passengers': 39,
      'fare': 100, 'currency': 'DZD', 'status': 'open',
    };
    test('real server fields describe remaining seat', () {
      final trip = FanbusTrip.fromRow(tripRow());
      expect(trip.capacity.remaining, 1);
      expect(trip.bookingOpen, isTrue);
      expect(trip.fare, 100);
    });
    test('40 of 40 full row cannot offer booking', () {
      final row = tripRow(); row['booked_passengers'] = 40; row['status'] = 'full';
      expect(FanbusTrip.fromRow(row).bookingOpen, isFalse);
    });
    test('inconsistent open and full counter rejected', () {
      final row = tripRow(); row['booked_passengers'] = 40;
      expect(() => FanbusTrip.fromRow(row), throwsFormatException);
    });
    test('inconsistent full and remaining seat rejected', () {
      final row = tripRow(); row['status'] = 'full';
      expect(() => FanbusTrip.fromRow(row), throwsFormatException);
    });
    test('zero price is not invented as a free fare', () {
      final row = tripRow(); row['fare'] = 0;
      expect(() => FanbusTrip.fromRow(row), throwsFormatException);
    });
    test('invalid fare rejected', () {
      final row = tripRow(); row['fare'] = 'NaN';
      expect(() => FanbusTrip.fromRow(row), throwsFormatException);
    });
    test('missing route is not fabricated', () {
      final row = tripRow(); row.remove('destination');
      expect(() => FanbusTrip.fromRow(row), throwsFormatException);
    });
    test('past bus manufacture before 2010 rejected', () {
      final row = tripRow(); row['bus_year'] = 2009;
      expect(() => FanbusTrip.fromRow(row), throwsFormatException);
    });
    test('booking reads immutable server amount and route snapshot', () {
      final booking = FanbusBooking.fromRow({
        'id': 'booking-id', 'trip_id': 'test-trip', 'origin': 'Origin',
        'destination': 'Destination', 'bus_type': 'Bus',
        'departure_at': '2026-12-31T12:00:00Z', 'passengers': 1,
        'fare': 100, 'total': 100, 'currency': 'DZD',
      });
      expect(booking.total, 100);
      expect(booking.passengers, 1);
      expect(booking.destination, 'Destination');
    });
  });

  group('Capacity closes automatically at passenger count', () {
    test('40 passengers for 40 seats is full', () {
      final capacity = BookingCapacity(seats: 40, passengers: 40);
      expect(capacity.isFull, isTrue);
      expect(capacity.remaining, 0);
      expect(capacity.canReserve(1), isFalse);
      expect(() => capacity.afterReservation(1), throwsStateError);
    });
    test('last available seat closes booking', () {
      final capacity = BookingCapacity(seats: 40, passengers: 39);
      expect(capacity.canReserve(1), isTrue);
      expect(capacity.afterReservation(1).isFull, isTrue);
      expect(capacity.canReserve(2), isFalse);
    });
    test('capacity is per bus, not hard-coded to 40', () {
      expect(BookingCapacity(seats: 30, passengers: 29).afterReservation(1).isFull, isTrue);
      expect(BookingCapacity(seats: 50, passengers: 40).isFull, isFalse);
    });
    test('zero or negative requests cannot reserve', () {
      final capacity = BookingCapacity(seats: 40, passengers: 0);
      expect(capacity.canReserve(0), isFalse);
      expect(capacity.canReserve(-1), isFalse);
    });
    test('invalid stored state rejected instead of displaying availability', () {
      expect(() => BookingCapacity(seats: 40, passengers: 41), throwsArgumentError);
      expect(() => BookingCapacity(seats: 0, passengers: 0), throwsArgumentError);
      expect(() => BookingCapacity(seats: 40, passengers: -1), throwsArgumentError);
    });
  });

  testWidgets('RTL shell and nationwide scope, no fake connected account', (tester) async {
    FanbusBackend.client = null;
    FanbusBackend.setupError = 'الاتصال غير مهيأ للاختبار';
    await tester.pumpWidget(const FanbusApp());
    expect(find.text('رحلات المناصرين عبر جميع ولايات الجزائر'), findsOneWidget);
    expect(Directionality.of(tester.element(find.text('FANBUS'))), TextDirection.rtl);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('حسابي'));
    await tester.pumpAndSettle();
    expect(find.text('الاتصال غير مهيأ للاختبار'), findsOneWidget);
    expect(find.text('Bouraieb zakaria'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
