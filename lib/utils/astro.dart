import 'dart:math';

/// Small offline sun & moon maths (NOAA-style solar position, mean lunar phase).
/// Accurate to a minute or two for sunrise/sunset — enough for a weather app,
/// and it works with no network (used for the MET Norway fallback and the moon card).
class Astro {
  static double _rad(double d) => d * pi / 180;
  static double _deg(double r) => r * 180 / pi;

  static double _julian(DateTime utc) => utc.millisecondsSinceEpoch / 86400000.0 + 2440587.5;

  /// Solar declination (deg) and equation of time (minutes) for a UTC instant.
  static (double, double) _sun(DateTime utc) {
    final jc = (_julian(utc) - 2451545) / 36525;
    final l0 = (280.46646 + jc * (36000.76983 + jc * 0.0003032)) % 360;
    final m = 357.52911 + jc * (35999.05029 - 0.0001537 * jc);
    final e = 0.016708634 - jc * (0.000042037 + 0.0000001267 * jc);
    final c = sin(_rad(m)) * (1.914602 - jc * (0.004817 + 0.000014 * jc)) +
        sin(_rad(2 * m)) * (0.019993 - 0.000101 * jc) +
        sin(_rad(3 * m)) * 0.000289;
    final trueLong = l0 + c;
    final omega = 125.04 - 1934.136 * jc;
    final lambda = trueLong - 0.00569 - 0.00478 * sin(_rad(omega));
    final eps0 = 23 + (26 + (21.448 - jc * (46.815 + jc * (0.00059 - jc * 0.001813))) / 60) / 60;
    final eps = eps0 + 0.00256 * cos(_rad(omega));
    final decl = _deg(asin(sin(_rad(eps)) * sin(_rad(lambda))));
    final y = pow(tan(_rad(eps / 2)), 2).toDouble();
    final eot = 4 *
        _deg(y * sin(2 * _rad(l0)) -
            2 * e * sin(_rad(m)) +
            4 * e * y * sin(_rad(m)) * cos(2 * _rad(l0)) -
            0.5 * y * y * sin(4 * _rad(l0)) -
            1.25 * e * e * sin(2 * _rad(m)));
    return (decl, eot);
  }

  /// Sun elevation in degrees at a UTC instant.
  static double elevation(DateTime utc, double lat, double lon) {
    final (decl, eot) = _sun(utc);
    final minutes = utc.hour * 60 + utc.minute + utc.second / 60;
    final tst = (minutes + eot + 4 * lon) % 1440;
    var ha = tst / 4 - 180;
    if (ha < -180) ha += 360;
    final cosZ = sin(_rad(lat)) * sin(_rad(decl)) + cos(_rad(lat)) * cos(_rad(decl)) * cos(_rad(ha));
    return 90 - _deg(acos(cosZ.clamp(-1.0, 1.0)));
  }

  /// Sunrise and sunset as UTC instants for the local calendar [date] at [utcOffset].
  /// Returns nulls for polar day/night.
  static (DateTime?, DateTime?) sunTimes(DateTime date, double lat, double lon, Duration utcOffset) {
    final noonUtc = DateTime.utc(date.year, date.month, date.day, 12).subtract(utcOffset);
    final (decl, eot) = _sun(noonUtc);
    final cosH = (cos(_rad(90.833)) / (cos(_rad(lat)) * cos(_rad(decl)))) - tan(_rad(lat)) * tan(_rad(decl));
    if (cosH.abs() > 1) return (null, null);
    final ha = _deg(acos(cosH));
    final solarNoonMin = 720 - 4 * lon - eot; // minutes after 00:00 UTC
    final midnightUtc = DateTime.utc(date.year, date.month, date.day);
    final rise = midnightUtc.add(Duration(seconds: ((solarNoonMin - 4 * ha) * 60).round()));
    final set = midnightUtc.add(Duration(seconds: ((solarNoonMin + 4 * ha) * 60).round()));
    return (rise, set);
  }

  /// Moon age in days since the last new moon (0 … 29.53).
  static double moonAge(DateTime utc) {
    const synodic = 29.530588853;
    final ref = DateTime.utc(2000, 1, 6, 18, 14);
    final days = utc.difference(ref).inSeconds / 86400.0;
    final a = days % synodic;
    return a < 0 ? a + synodic : a;
  }

  /// Phase index 0..7 (new, waxing crescent, first quarter, waxing gibbous,
  /// full, waning gibbous, last quarter, waning crescent).
  static int moonPhase(DateTime utc) => ((moonAge(utc) / 29.530588853) * 8 + 0.5).floor() % 8;

  /// Fraction of the moon's disc that is lit (0..1).
  static double moonLit(DateTime utc) => (1 - cos(2 * pi * moonAge(utc) / 29.530588853)) / 2;
}
