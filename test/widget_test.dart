import 'package:flutter_test/flutter_test.dart';
import 'package:hawa/utils/wmo.dart';
import 'package:hawa/utils/units.dart';

void main() {
  test('WMO codes map to Pashto text', () {
    expect(Wmo.text(0), 'صاف آسمان');
    expect(Wmo.sky(95), Sky.storm);
  });
  test('Unit conversion', () {
    Units.fahrenheit = true;
    expect(Units.temp(0), '32°');
    Units.fahrenheit = false;
  });
}
