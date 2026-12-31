import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../data/geo_point.dart';

class FanbusMap extends StatefulWidget {
  const FanbusMap({super.key, this.origin, this.destination, this.bus, this.onPick});
  final GeoPoint? origin, destination, bus;
  final ValueChanged<GeoPoint>? onPick;
  @override
  State<FanbusMap> createState() => _FanbusMapState();
}
class _FanbusMapState extends State<FanbusMap> {
  final controller = MapController();
  bool ready = false;
  @override
  void didUpdateWidget(covariant FanbusMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    final point = widget.bus;
    if (point != null && ready && (oldWidget.bus?.latitude != point.latitude || oldWidget.bus?.longitude != point.longitude)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ready) controller.move(LatLng(point.latitude,point.longitude),controller.camera.zoom);
      });
    }
  }
  @override
  void dispose() { controller.dispose(); super.dispose(); }
  Marker pin(GeoPoint point, IconData icon, Color color, String label) => Marker(
    point: LatLng(point.latitude, point.longitude), width: 48, height: 48,
    child: Tooltip(message: label, child: Icon(icon, size: 36, color: color)),
  );
  @override
  Widget build(BuildContext context) {
    final origin=widget.origin,destination=widget.destination,bus=widget.bus;
    final onPick=widget.onPick;
    if (!MapConfiguration.configured) return const Center(child: Padding(
      padding: EdgeInsets.all(20), child: Text('مزود الخرائط غير مهيأ. لا تُعرض خريطة أو إحداثيات حافلة تجريبية.', textAlign: TextAlign.center),
    ));
    final center = bus ?? origin ?? destination;
    return Column(children: [
      Expanded(child: FlutterMap(
        mapController: controller,
        options: MapOptions(
          onMapReady: () { ready = true; },
          initialCenter: center == null ? const LatLng(28.0339, 1.6596) : LatLng(center.latitude, center.longitude),
          initialZoom: center == null ? 4.0 : 12.0,
          onTap: (_, point) => onPick?.call(GeoPoint(point.latitude, point.longitude)),
        ),
        children: [
          TileLayer(urlTemplate: MapConfiguration.tileUrl, userAgentPackageName: 'com.example.fanbus'),
          MarkerLayer(markers: [
            if (origin != null) pin(origin, Icons.trip_origin, Colors.green, 'نقطة الانطلاق'),
            if (destination != null) pin(destination, Icons.flag, Colors.orange, 'الوجهة'),
            if (bus != null) pin(bus, Icons.directions_bus, Colors.blue, 'آخر موقع للحافلة'),
          ]),
        ],
      )),
      Padding(padding: const EdgeInsets.all(6), child: Text(MapConfiguration.attribution,
        textAlign: TextAlign.center, style: const TextStyle(fontSize: 11))),
    ]);
  }
}

class PointPickerScreen extends StatefulWidget {
  const PointPickerScreen({super.key, required this.title, this.initial});
  final String title;
  final GeoPoint? initial;
  @override
  State<PointPickerScreen> createState() => _PointPickerScreenState();
}
class _PointPickerScreenState extends State<PointPickerScreen> {
  GeoPoint? selected;
  @override
  void initState() { super.initState(); selected = widget.initial; }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: Column(children: [
      const Padding(padding: EdgeInsets.all(12), child: Text('اضغط على الخريطة لتحديد النقطة. التحديد لا يتطلب موقع هاتف المناصر.')),
      Expanded(child: FanbusMap(origin: selected, onPick: (point) => setState(() => selected = point))),
      Padding(padding: const EdgeInsets.all(12), child: FilledButton(
        onPressed: selected == null || !MapConfiguration.configured ? null : () => Navigator.of(context).pop(selected),
        child: const Text('تأكيد هذه النقطة'),
      )),
    ]),
  );
}
