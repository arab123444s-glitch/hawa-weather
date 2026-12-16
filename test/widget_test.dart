import 'package:flutter_test/flutter_test.dart';
import 'package:hawa/utils/strings.dart';
import 'package:hawa/utils/units.dart';
import 'package:hawa/utils/wmo.dart';

void main() {
  test('WMO codes map to localized text', () {
    S.lang = 'ps';
    expect(Wmo.text(0), 'صاف آسمان');
    S.lang = 'en';
    expect(Wmo.text(0), 'Clear sky');
    expect(Wmo.sky(95), Sky.storm);
  });
  test('Temperatures are LTR-isolated with a real minus', () {
    Units.fahrenheit = false;
    expect(Units.temp(-3), '\u2066\u22123°\u2069');
    Units.fahrenheit = true;
    expect(Units.tempRaw(0), '32°');
    Units.fahrenheit = false;
  });
  test('All languages have every key', () {
    for (final l in S.supported) {
      S.lang = l;
      expect(S.weekday(DateTime(2026, 12, 14)).isNotEmpty, true);
      expect(S.t('c95') != 'c95', true);
    }
    S.lang = 'en';
  });
}
