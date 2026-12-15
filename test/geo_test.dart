import 'package:audit_grade_attendance/domain/geo.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('distanceMetres', () {
    test('is zero for the same point', () {
      expect(
        distanceMetres(
          const GeoPoint(12.9716, 77.5946),
          const GeoPoint(12.9716, 77.5946),
        ),
        0.0,
      );
    });

    test('is symmetric', () {
      const a = GeoPoint(14.5995, 120.9842); // Manila
      const b = GeoPoint(12.9716, 77.5946); // Bengaluru
      expect(distanceMetres(a, b), closeTo(distanceMetres(b, a), 0.001));
    });

    test('one degree of latitude is about 111 km', () {
      expect(
        distanceMetres(const GeoPoint(0, 0.0001), const GeoPoint(1, 0.0001)),
        closeTo(111195, 60),
      );
    });

    test('Bengaluru to Manila is about 4,600 km', () {
      expect(
        distanceMetres(
          const GeoPoint(12.9716, 77.5946),
          const GeoPoint(14.5995, 120.9842),
        ),
        closeTo(4660000, 25000),
      );
    });

    test('a hundred metres across a training-centre yard', () {
      // 0.0009 degrees of latitude is almost exactly 100 m.
      expect(
        distanceMetres(
          const GeoPoint(12.9716, 77.5946),
          const GeoPoint(12.9725, 77.5946),
        ),
        closeTo(100, 1),
      );
    });

    test('crossing the antimeridian is the short way round', () {
      expect(
        distanceMetres(const GeoPoint(0, 179.999), const GeoPoint(0, -179.999)),
        closeTo(222, 1),
      );
    });

    test('antipodes do not overflow the arcsine', () {
      expect(
        distanceMetres(const GeoPoint(90, 0), const GeoPoint(-90, 0)),
        closeTo(3.14159 * earthRadiusMetres, 100),
      );
    });
  });

  group('isPlausible', () {
    test('accepts a real fix', () {
      expect(const GeoPoint(12.9716, 77.5946).isPlausible, isTrue);
      expect(const GeoPoint(-33.8688, 151.2093).isPlausible, isTrue);
    });

    test('rejects exactly 0,0, which a failed location service reports', () {
      expect(const GeoPoint(0, 0).isPlausible, isFalse);
    });

    test('rejects out-of-range and non-finite values', () {
      expect(const GeoPoint(91, 0).isPlausible, isFalse);
      expect(const GeoPoint(0, 181).isPlausible, isFalse);
      expect(GeoPoint(double.nan, 0).isPlausible, isFalse);
      expect(GeoPoint(0, double.infinity).isPlausible, isFalse);
    });
  });

  group('canonical form', () {
    test('is six decimal places, so a saved record re-hashes the same', () {
      expect(
        const GeoPoint(12.9715993, 77.5945626).canonicalLatitude,
        '12.971599',
      );
      expect(
        const GeoPoint(12.9715993, 77.5945626).canonicalLongitude,
        '77.594563',
      );
      expect(const GeoPoint(-1.5, 2.0).canonicalLatitude, '-1.500000');
    });

    test('two points that round the same compare equal', () {
      expect(
        const GeoPoint(12.9715991, 77.5945626),
        const GeoPoint(12.9715994, 77.5945626),
      );
    });
  });
}
