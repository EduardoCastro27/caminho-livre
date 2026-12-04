import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

/// Geohash para consultar o Firestore por região.
///
/// Mesmo algoritmo da biblioteca `geofire-common` recomendada pelo Firebase:
/// cada registro guarda `geohash`, e uma busca num raio vira poucas faixas
/// `geohash >= início && geohash < fim`.
class Geohash {
  Geohash._();

  static const _base32 = '0123456789bcdefghjkmnpqrstuvwxyz';
  static const _bitsPerChar = 5;
  static const _maxBits = 22 * _bitsPerChar;
  static const _metersPerDegreeLatitude = 110574.0;
  static const _earthEqRadius = 6378137.0;
  static const _earthMeriCircumference = 40007860.0;
  static const _e2 = 0.00669447819799;
  static const _epsilon = 1e-12;

  /// Precisão padrão gravada nos registros (~1 m).
  static const precision = 10;

  static String encode(LatLng p, [int length = precision]) {
    var latMin = -90.0, latMax = 90.0, lngMin = -180.0, lngMax = 180.0;
    final out = StringBuffer();
    var bits = 0, value = 0;
    var even = true;
    while (out.length < length) {
      if (even) {
        final mid = (lngMin + lngMax) / 2;
        if (p.longitude > mid) {
          value = (value << 1) + 1;
          lngMin = mid;
        } else {
          value = value << 1;
          lngMax = mid;
        }
      } else {
        final mid = (latMin + latMax) / 2;
        if (p.latitude > mid) {
          value = (value << 1) + 1;
          latMin = mid;
        } else {
          value = value << 1;
          latMax = mid;
        }
      }
      even = !even;
      if (++bits == _bitsPerChar) {
        out.write(_base32[value]);
        bits = 0;
        value = 0;
      }
    }
    return out.toString();
  }

  /// Faixas `[início, fim)` que cobrem um círculo de [radius] metros.
  static List<(String, String)> queryBounds(LatLng center, double radius) {
    final queryBits = math.max(1, _boundingBoxBits(center, radius));
    final length = (queryBits / _bitsPerChar).ceil();
    final seen = <String>{};
    final out = <(String, String)>[];
    for (final c in _boundingBoxCoordinates(center, radius)) {
      final q = _query(encode(c, length), queryBits);
      if (seen.add('${q.$1}|${q.$2}')) out.add(q);
    }
    return out;
  }

  static double _log2(double x) => math.log(x) / math.ln2;

  static double _wrapLongitude(double lng) {
    if (lng <= 180 && lng >= -180) return lng;
    final adjusted = lng + 180;
    return adjusted > 0 ? (adjusted % 360) - 180 : 180 - (-adjusted % 360);
  }

  static double _metersToLongitudeDegrees(double distance, double latitude) {
    final radians = latitude * math.pi / 180;
    final num = math.cos(radians) * _earthEqRadius * math.pi / 180;
    final denom =
        1 / math.sqrt(1 - _e2 * math.sin(radians) * math.sin(radians));
    final deltaDeg = num * denom;
    if (deltaDeg < _epsilon) return distance > 0 ? 360 : 0;
    return math.min(360, distance / deltaDeg);
  }

  static double _longitudeBitsForResolution(double resolution, double lat) {
    final degs = _metersToLongitudeDegrees(resolution, lat);
    return degs.abs() > 0.000001 ? math.max(1, _log2(360 / degs)) : 1;
  }

  static double _latitudeBitsForResolution(double resolution) => math.min(
    _log2(_earthMeriCircumference / 2 / resolution),
    _maxBits.toDouble(),
  );

  static int _boundingBoxBits(LatLng c, double size) {
    final latDelta = size / _metersPerDegreeLatitude;
    final north = math.min(90.0, c.latitude + latDelta);
    final south = math.max(-90.0, c.latitude - latDelta);
    final bitsLat = _latitudeBitsForResolution(size).floor() * 2;
    final bitsLngNorth =
        _longitudeBitsForResolution(size, north).floor() * 2 - 1;
    final bitsLngSouth =
        _longitudeBitsForResolution(size, south).floor() * 2 - 1;
    return [bitsLat, bitsLngNorth, bitsLngSouth, _maxBits].reduce(math.min);
  }

  static List<LatLng> _boundingBoxCoordinates(LatLng c, double radius) {
    final latDegrees = radius / _metersPerDegreeLatitude;
    final north = math.min(90.0, c.latitude + latDegrees);
    final south = math.max(-90.0, c.latitude - latDegrees);
    final lngDegs = math.max(
      _metersToLongitudeDegrees(radius, north),
      _metersToLongitudeDegrees(radius, south),
    );
    final west = _wrapLongitude(c.longitude - lngDegs);
    final east = _wrapLongitude(c.longitude + lngDegs);
    return [
      for (final lat in [c.latitude, north, south])
        for (final lng in [c.longitude, west, east]) LatLng(lat, lng),
    ];
  }

  static (String, String) _query(String geohash, int bits) {
    final length = (bits / _bitsPerChar).ceil();
    if (geohash.length < length) return (geohash, '$geohash~');
    final hash = geohash.substring(0, length);
    final base = hash.substring(0, hash.length - 1);
    final lastValue = _base32.indexOf(hash[hash.length - 1]);
    final significantBits = bits - base.length * _bitsPerChar;
    final unusedBits = _bitsPerChar - significantBits;
    final startValue = (lastValue >> unusedBits) << unusedBits;
    final endValue = startValue + (1 << unusedBits);
    return endValue > 31
        ? ('$base${_base32[startValue]}', '$base~')
        : ('$base${_base32[startValue]}', '$base${_base32[endValue]}');
  }
}
