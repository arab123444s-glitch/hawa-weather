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
  test('Times: 12-hour default, Latin digits, 24-hour option', () {
    S.lang = 'en';
    Units.h24 = false;
    expect(Units.hour(DateTime(2026, 1, 1, 15)), '\u20663\u2069 PM');
    expect(Units.hm(DateTime(2026, 1, 1, 0, 5)), '\u206612:05\u2069 AM');
    Units.h24 = true;
    expect(Units.hour(DateTime(2026, 1, 1, 15)), '\u206615:00\u2069');
    Units.h24 = false;
    expect(Units.latin('۱۰ ورځې ٢٤'), '10 ورځې 24');
    for (final l in S.supported) {
      S.lang = l;
      expect(RegExp('[\u06F0-\u06F9\u0660-\u0669\u0966-\u096F]').hasMatch(S.t('zoomDays') + S.t('days10')), false);
      expect(S.t('dragHint') != 'dragHint', true);
      expect(S.t('am').isNotEmpty, true);
    }
    S.lang = 'en';
  });
  test('Language from country', () {
    expect(S.forCountry('AF'), 'ps');
    expect(S.forCountry('IR'), 'fa');
    expect(S.forCountry('PK'), 'ur');
    expect(S.forCountry('EG'), 'ar');
    expect(S.forCountry('MX'), 'es');
    expect(S.forCountry('KZ'), 'ru');
    expect(S.forCountry('US'), 'en');
    expect(S.resolve('de', 'ps'), 'de');
    expect(S.resolve(null, 'ps'), 'ps');
  });
}
