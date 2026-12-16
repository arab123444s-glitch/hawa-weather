/// Unit formatting. Every number+unit is wrapped in a Unicode LTR isolate
/// (U+2066 … U+2069) so "-3°" never turns into "3°-" inside RTL text.
class Units {
  static bool fahrenheit = false;
  static bool mph = false;

  static const _lri = '\u2066';
  static const _pdi = '\u2069';

  /// Wrap a fragment so it always reads left-to-right, even inside RTL text.
  static String ltr(String s) => '$_lri$s$_pdi';

  static double tempValue(double c) => fahrenheit ? c * 9 / 5 + 32 : c;

  /// Rounded temperature number without isolate (e.g. for big display text
  /// that is already laid out LTR). Uses a real minus sign.
  static String tempRaw(double c) {
    final v = tempValue(c).round();
    return v < 0 ? '\u2212${v.abs()}°' : '$v°';
  }

  static String temp(double c) => ltr(tempRaw(c));

  static String windRaw(double kmh) =>
      mph ? '${(kmh * 0.621371).round()} mph' : '${kmh.round()} km/h';
  static String wind(double kmh) => ltr(windRaw(kmh));

  static String visibility(double m) => ltr(
      m >= 1000 ? '${(m / 1000).toStringAsFixed(m >= 10000 ? 0 : 1)} km' : '${m.round()} m');

  static String pct(num v) => ltr('${v.round()}%');
  static String hPa(double v) => ltr('${v.round()} hPa');
  static String mm(double v) => ltr('${v < 10 ? v.toStringAsFixed(1) : v.round()} mm');
  static String num0(num v) => ltr('${v.round()}');

  static String hmRaw(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  static String hm(DateTime t) => ltr(hmRaw(t));
  static String hour(DateTime t) => ltr('${t.hour.toString().padLeft(2, '0')}:00');
}
