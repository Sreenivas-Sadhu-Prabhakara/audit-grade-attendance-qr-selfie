/// Distance arithmetic for the geofence check.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'dart:math' as math;

/// A latitude/longitude pair in decimal degrees (WGS 84, as both platforms'
/// location services report it).
class GeoPoint {
  const GeoPoint(this.latitude, this.longitude);

  final double latitude;
  final double longitude;

  /// True when the pair is a point on Earth at all. A location service that
  /// has failed sometimes reports 0,0 or an out-of-range value, and that must
  /// not be read as "the middle of the Gulf of Guinea, so outside the fence" —
  /// it is an unusable fix.
  bool get isPlausible =>
      latitude.isFinite &&
      longitude.isFinite &&
      latitude.abs() <= 90.0 &&
      longitude.abs() <= 180.0 &&
      !(latitude == 0.0 && longitude == 0.0);

  /// Six decimal places is about 11 cm — far finer than any phone fix, and it
  /// makes the hashed form of a record stable across a save and a reload.
  String get canonicalLatitude => latitude.toStringAsFixed(6);
  String get canonicalLongitude => longitude.toStringAsFixed(6);

  @override
  String toString() => '$canonicalLatitude, $canonicalLongitude';

  @override
  bool operator ==(Object other) =>
      other is GeoPoint &&
      other.canonicalLatitude == canonicalLatitude &&
      other.canonicalLongitude == canonicalLongitude;

  @override
  int get hashCode => Object.hash(canonicalLatitude, canonicalLongitude);
}

/// Mean Earth radius in metres, as used by the haversine formula.
const double earthRadiusMetres = 6371008.8;

double _radians(double degrees) => degrees * math.pi / 180.0;

/// Great-circle distance between two points, in metres.
///
/// The haversine formula on a spherical Earth. Over the few hundred metres a
/// training-centre geofence covers, the error against a proper ellipsoid is
/// well under a metre, which is two orders of magnitude better than a phone
/// GPS fix.
double distanceMetres(GeoPoint a, GeoPoint b) {
  final dLat = _radians(b.latitude - a.latitude);
  final dLon = _radians(b.longitude - a.longitude);
  final lat1 = _radians(a.latitude);
  final lat2 = _radians(b.latitude);
  final h =
      math.pow(math.sin(dLat / 2), 2) +
      math.cos(lat1) * math.cos(lat2) * math.pow(math.sin(dLon / 2), 2);
  return 2 * earthRadiusMetres * math.asin(math.min(1.0, math.sqrt(h)));
}
