
/// Unit and time formatting.
///
/// * Every number+unit is wrapped in a Unicode LTR isolate (U+2066 … U+2069)
///   so "-3°" never turns into "3°-" inside RTL text.
/// * The whole app uses Latin digits (0-9) in every language.
/// * Times follow the 12-hour (default) or 24-hour setting.
class Units {
  static bool fahrenheit = false;
  static bool mph = false;

  /// false = 12-hour clock (default, e.g. "3:05 PM"), true = 24-hour ("15:05").
  static bool h24 = false;

  static const _lri = '\u2066';
  static const _pdi = '\u2069';

  /// Wrap a fragment so it always reads left-to-right, even inside RTL text.
  /// LRM marks inside the isolate keep "-3°" in order even where a text engine
  /// does not support isolates (seen on Flutter web).
  static String ltr(String s) => '$_lri$_lrm$s$_lrm$_pdi';
  static const _lrm = '\u200E';

  /// Replace Persian/Arabic-Indic/Devanagari digits with Latin 0-9.
  static String latin(String s) {
    if (s.isEmpty) return s;
    final out = StringBuffer();
    for (final r in s.runes) {
      if (r >= 0x06F0 && r <= 0x06F9) {
        out.writeCharCode(0x30 + r - 0x06F0);
      } else if (r >= 0x0660 && r <= 0x0669) {
        out.writeCharCode(0x30 + r - 0x0660);
      } else if (r >= 0x0966 && r <= 0x096F) {
        out.writeCharCode(0x30 + r - 0x0966);
      } else if (r == 0x066B) {
        out.write('.');
      } else if (r == 0x066A) {
        out.write('%');
      } else {
        out.writeCharCode(r);
      }
    }
    return out.toString();
  }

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

  /// Short age with English units (user rule): "35 min", "2 h", "3 d".
  static String ago(Duration d) {
    final m = d.inMinutes;
    if (m < 60) return ltr('${m < 1 ? 1 : m} min');
    if (m < 48 * 60) return ltr('${(m / 60).floor()} h');
    return ltr('${d.inDays} d');
  }

  // ---- time ----

  static String _two(int v) => v.toString().padLeft(2, '0');

  /// AM/PM marker: always English Latin "AM"/"PM" in every language (user rule).
  static String marker(DateTime t) => t.hour < 12 ? 'AM' : 'PM';

  static int _h12(int h) => h % 12 == 0 ? 12 : h % 12;

  /// Joins the number part and the AM/PM marker in the order each language reads it.
  static String _withMarker(String number, DateTime t) {
    return ltr('$number ${marker(t)}');
  }

  /// Hour and minute: "3:05 PM" / "15:05". Safe inside RTL text.
  static String hm(DateTime t) {
    if (h24) return ltr('${_two(t.hour)}:${_two(t.minute)}');
    return _withMarker('${_h12(t.hour)}:${_two(t.minute)}', t);
  }

  /// Back-compat alias.
  static String hmRaw(DateTime t) => hm(t);

  /// A whole hour: "3 PM" / "15:00". Safe inside RTL text.
  static String hour(DateTime t) {
    if (h24) return ltr('${_two(t.hour)}:00');
    return _withMarker('${_h12(t.hour)}', t);
  }

  /// Example for the settings picker.
  static String example(bool twentyFour) {
    final t = DateTime(2026, 1, 1, 15);
    final keep = h24;
    h24 = twentyFour;
    final s = hour(t);
    h24 = keep;
    return s;
  }
}
