import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/weather.dart';

class Settings {
  bool fahrenheit;
  bool mph;
  bool english;
  Settings({this.fahrenheit = false, this.mph = false, this.english = false});
}

/// Saves cities and settings on the device.
class Storage {
  static const _kCities = 'cities';
  static const _kSelected = 'selected';
  static const _kF = 'fahrenheit';
  static const _kMph = 'mph';
  static const _kEn = 'english';

  Future<SharedPreferences> get _p => SharedPreferences.getInstance();

  Future<List<Place>> loadCities() async {
    final raw = (await _p).getString(_kCities);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => Place.fromGeo(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveCities(List<Place> cities) async =>
      (await _p).setString(_kCities, jsonEncode(cities.map((c) => c.toJson()).toList()));

  Future<int> loadSelected() async => (await _p).getInt(_kSelected) ?? 0;
  Future<void> saveSelected(int i) async => (await _p).setInt(_kSelected, i);

  Future<Settings> loadSettings() async {
    final p = await _p;
    return Settings(
      fahrenheit: p.getBool(_kF) ?? false,
      mph: p.getBool(_kMph) ?? false,
      english: p.getBool(_kEn) ?? false,
    );
  }

  Future<void> saveSettings(Settings s) async {
    final p = await _p;
    await p.setBool(_kF, s.fahrenheit);
    await p.setBool(_kMph, s.mph);
    await p.setBool(_kEn, s.english);
  }
}
