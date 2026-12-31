class GeoPoint {
  GeoPoint(this.latitude, this.longitude) {
    if (!latitude.isFinite || !longitude.isFinite || latitude < -90 || latitude > 90 ||
        longitude < -180 || longitude > 180) throw ArgumentError('INVALID_LOCATION');
  }
  final double latitude, longitude;
  static GeoPoint? fromRow(Map<String, dynamic> row, String prefix) {
    final lat = row['${prefix}_lat'];
    final lng = row['${prefix}_lng'];
    if (lat == null && lng == null) return null;
    if (lat is! num || lng is! num) throw const FormatException('INVALID_LOCATION');
    return GeoPoint(lat.toDouble(), lng.toDouble());
  }
}

class MapConfiguration {
  static const tileUrl = String.fromEnvironment('FANBUS_MAP_TILE_URL');
  static const attribution = String.fromEnvironment('FANBUS_MAP_ATTRIBUTION');
  static bool get configured {
    final uri = Uri.tryParse(tileUrl);
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty && uri.userInfo.isEmpty &&
      tileUrl.contains('{z}') && tileUrl.contains('{x}') && tileUrl.contains('{y}') && attribution.trim().isNotEmpty;
  }
}
