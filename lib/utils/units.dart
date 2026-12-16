class Units {
  static bool fahrenheit = false;
  static bool mph = false;

  static String temp(double c) {
    final v = fahrenheit ? c * 9 / 5 + 32 : c;
    return '${v.round()}°';
  }

  static double tempValue(double c) => fahrenheit ? c * 9 / 5 + 32 : c;

  static String wind(double kmh) =>
      mph ? '${(kmh * 0.621371).round()} mph' : '${kmh.round()} km/h';

  static String visibility(double m) =>
      m >= 1000 ? '${(m / 1000).toStringAsFixed(m >= 10000 ? 0 : 1)} km' : '${m.round()} m';

  static String hm(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}
