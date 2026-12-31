import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'geo_point.dart';
import 'trip_booking.dart';

class LiveLocation {
  const LiveLocation({required this.sharing, this.point, this.accuracy, this.capturedAt, this.receivedAt});
  final bool sharing;
  final GeoPoint? point;
  final double? accuracy;
  final DateTime? capturedAt, receivedAt;
  factory LiveLocation.fromRow(Map<String,dynamic> row) => LiveLocation(
    sharing: row['is_sharing'] == true,
    point: row['latitude'] == null || row['longitude'] == null ? null : GeoPoint((row['latitude'] as num).toDouble(), (row['longitude'] as num).toDouble()),
    accuracy: (row['accuracy_m'] as num?)?.toDouble(),
    capturedAt: row['captured_at'] == null ? null : DateTime.parse(row['captured_at'] as String),
    receivedAt: row['received_at'] == null ? null : DateTime.parse(row['received_at'] as String),
  );
}
class TrackingRepository {
  TrackingRepository(this.client);
  final SupabaseClient client;
  Future<FanbusTrip> trip(String tripId) async {
    final row = await client.from('fanbus_trips').select().eq('id',tripId).maybeSingle();
    if (row == null) throw StateError('TRIP_NOT_FOUND');
    return FanbusTrip.fromRow(row);
  }
  Stream<LiveLocation?> watch(String tripId) => client.from('fanbus_live_locations')
    .stream(primaryKey: ['trip_id']).eq('trip_id',tripId)
    .map((rows) => rows.isEmpty ? null : LiveLocation.fromRow(rows.first));
}

class DriverLocationShare extends ChangeNotifier with WidgetsBindingObserver {
  DriverLocationShare(this.client,this.tripId,this.ownerId) {
    _instances.add(this); WidgetsBinding.instance.addObserver(this);
    _auth = client.auth.onAuthStateChange.listen((_) {
      if (client.auth.currentUser?.id != ownerId) unawaited(stop());
    });
  }
  final SupabaseClient client;
  final String tripId,ownerId;
  static final Set<DriverLocationShare> _instances = {};
  static Future<void> stopBeforeLogout(SupabaseClient client) async {
    for (final share in List<DriverLocationShare>.of(_instances)) {
      if (identical(share.client,client)) await share.stop();
    }
  }
  StreamSubscription<Position>? _positions;
  StreamSubscription<AuthState>? _auth;
  bool starting=false,sharing=false,_sending=false,_disposed=false,_startIssued=false;
  int _generation=0;
  String? _sharingId,message;
  void _notify() { if (!_disposed) notifyListeners(); }
  bool _current(int generation) => !_disposed && generation==_generation && client.auth.currentUser?.id==ownerId;
  Future<void> _stopRemote(String id) async {
    if (client.auth.currentUser?.id != ownerId) return;
    await client.rpc('fanbus_stop_location',params:{'p_trip_id':tripId,'p_sharing_id':id}).timeout(const Duration(seconds:15));
  }
  Future<void> start() async {
    if (_disposed || starting || sharing || client.auth.currentUser?.id != ownerId) return;
    final generation=++_generation;
    final id=const Uuid().v4();
    _sharingId=id; starting=true; message=null; _startIssued=false; _notify();
    try {
      if (!await Geolocator.isLocationServiceEnabled()) throw StateError('LOCATION_SERVICE_DISABLED');
      var permission=await Geolocator.checkPermission();
      if (permission==LocationPermission.denied) permission=await Geolocator.requestPermission();
      if (permission==LocationPermission.denied || permission==LocationPermission.deniedForever) throw StateError('LOCATION_PERMISSION_REQUIRED');
      if (!_current(generation) || WidgetsBinding.instance.lifecycleState!=AppLifecycleState.resumed) return;
      final previous=await client.from('fanbus_live_locations').select('sharing_id').eq('trip_id',tripId).maybeSingle();
      if (!_current(generation)) return;
      _startIssued=true;
      await client.rpc('fanbus_start_location',params:{'p_trip_id':tripId,'p_sharing_id':id,'p_previous_sharing_id':previous?['sharing_id']})
        .timeout(const Duration(seconds:15));
      if (!_current(generation)) { await _stopRemote(id); return; }
      sharing=true;
      _positions=Geolocator.getPositionStream(locationSettings:const LocationSettings(accuracy:LocationAccuracy.high,distanceFilter:25))
        .listen((position) { unawaited(_send(position,generation,id)); },onError:(Object error) { unawaited(stop()); });
      message='المشاركة تعمل من هذه الشاشة أثناء فتح التطبيق. لا تعمل في الخلفية.';
    } catch (error) {
      if (_startIssued) { try { await _stopRemote(id); } catch (_) {} }
      if (_current(generation)) {
        sharing=false;
        final text=error.toString();
        message=text.contains('LOCATION_SERVICE_DISABLED') ? 'فعّل خدمة الموقع في الهاتف ثم حاول.' :
          text.contains('LOCATION_PERMISSION_REQUIRED') ? 'لم تمنح إذن الموقع. لم تبدأ مشاركة موقع الحافلة.' :
          'تعذّر تأكيد بدء المشاركة. تحقق من اتصال الخدمة وإذن الموقع وحالة الرحلة.';
      }
    } finally { starting=false; _notify(); }
  }
  Future<void> _send(Position position,int generation,String id) async {
    if (!_current(generation) || !sharing || _sending) return;
    _sending=true;
    try {
      await client.rpc('fanbus_update_location',params:{'p_trip_id':tripId,'p_sharing_id':id,
        'p_lat':position.latitude,'p_lng':position.longitude,'p_accuracy':position.accuracy,
        'p_captured_at':position.timestamp.toUtc().toIso8601String()}).timeout(const Duration(seconds:15));
      if (_current(generation)) { message=null; _notify(); }
    } catch (error) {
      if (_current(generation)) {
        final text=error.toString();
        if (text.contains('LOCATION_SHARING_STOPPED') || text.contains('DRIVER_TRIP_REQUIRED')) { await stop(); }
        else { message='لم يصل آخر تحديث إلى الخادم. الموقع الظاهر يبقى آخر قراءة مسجلة، وليس موقعًا حيًا مؤكدًا.'; _notify(); }
      }
    } finally { _sending=false; }
  }
  Future<void> stop() async {
    ++_generation; sharing=false;
    final id=_sharingId; final issued=_startIssued;
    _sharingId=null; _startIssued=false;
    final subscription=_positions; _positions=null;
    _notify();
    await subscription?.cancel();
    if (id != null && issued) {
      try { await _stopRemote(id); if (!_disposed) message='توقفت مشاركة موقع الحافلة.'; }
      catch (_) { if (!_disposed) message='توقف جمع الموقع على هذا الهاتف. تعذّر تأكيد مسح آخر موقع في الخادم؛ سيظهر للحاجزين أنه قديم.'; }
    }
    _notify();
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state==AppLifecycleState.paused || state==AppLifecycleState.hidden || state==AppLifecycleState.detached) unawaited(stop());
  }
  @override
  void dispose() {
    _disposed=true; _instances.remove(this); WidgetsBinding.instance.removeObserver(this);
    unawaited(_auth?.cancel() ?? Future<void>.value()); unawaited(stop()); super.dispose();
  }
}
