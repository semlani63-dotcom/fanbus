import 'dart:typed_data';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'driver_application.dart';

/// Works only with the signed-in user's session and a public application key.
/// Administrative access is enforced by PostgreSQL, not by display names.
class FanbusRepository {
  FanbusRepository(this.client);
  final SupabaseClient client;

  String get userId {
    final user = client.auth.currentUser;
    if (user == null) throw StateError('LOGIN_REQUIRED');
    return user.id;
  }

  Future<bool> isAdmin() async {
    userId;
    return await client.rpc('fanbus_is_admin') == true;
  }

  Future<Map<String, dynamic>?> myDriverApplication() async {
    return await client.from('fanbus_drivers')
        .select().eq('user_id', userId).maybeSingle();
  }

  Future<List<Map<String, dynamic>>> subscriptionPrices() async {
    userId;
    return await client.from('fanbus_subscription_prices')
        .select('plan,amount,currency').order('plan');
  }

  Future<List<Map<String, dynamic>>> mySubscriptions() async {
    return await client.from('fanbus_driver_subscriptions')
        .select('id,plan,amount_paid,currency,starts_at,ends_at')
        .eq('driver_id', userId).order('ends_at', ascending: false);
  }

  Future<Map<String, dynamic>?> paymentSettings() async {
    final id = userId;
    final row = await client.from('fanbus_payment_settings')
      .select('baridimob_instructions,whatsapp_phone,version,updated_at')
      .eq('singleton', true).maybeSingle();
    if (userId != id) throw StateError('SESSION_CHANGED');
    return row;
  }

  Future<void> submitDriver({
    required DriverApplication application,
    required Uint8List photo,
  }) async {
    final id = userId;
    final error = application.validate(DateTime.now().year);
    if (error != null) throw ArgumentError(error);
    if (photo.isEmpty || photo.length > 5 * 1024 * 1024) {
      throw ArgumentError('BUS_PHOTO_SIZE');
    }
    final format = photoFormat(photo);
    if (format == null) throw ArgumentError('BUS_PHOTO_FORMAT');
    // One pending request per user is also enforced by the database primary key.
    if (await myDriverApplication() != null) {
      throw StateError('APPLICATION_ALREADY_EXISTS');
    }
    if (userId != id) throw StateError('SESSION_CHANGED');
    final path = '$id/${DateTime.now().microsecondsSinceEpoch}.${format.$1}';
    await client.storage.from('fanbus-bus-photos').uploadBinary(
      path,
      photo,
      fileOptions: FileOptions(contentType: format.$2, upsert: false),
    );
    // Never retry this RPC automatically: a dropped response can still mean
    // a committed application. Query myDriverApplication before a later retry.
    // Do not delete the photo on uncertain failure; a committed row may use it.
    if (userId != id) throw StateError('SESSION_CHANGED');
    await client.rpc('fanbus_submit_driver', params: application.toRpc(path));
  }

  static (String, String)? photoFormat(Uint8List bytes) {
    if (bytes.length >= 3 && bytes[0] == 0xff &&
        bytes[1] == 0xd8 && bytes[2] == 0xff) {
      return ('jpg', 'image/jpeg');
    }
    const png = [137, 80, 78, 71, 13, 10, 26, 10];
    if (bytes.length >= 8 &&
        List.generate(8, (i) => bytes[i] == png[i]).every((v) => v)) {
      return ('png', 'image/png');
    }
    if (bytes.length >= 12 &&
        String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
        String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP') {
      return ('webp', 'image/webp');
    }
    return null;
  }
}
