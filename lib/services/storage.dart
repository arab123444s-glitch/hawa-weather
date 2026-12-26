import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/weather.dart';

class Settings {
  final bool fahrenheit;
  final bool mph;

  /// Language code chosen by hand in settings, or null for "Automatic (by location)".
  final String? language;

  /// Language picked from the GPS country (used only while [language] is null).
  final String? geoLanguage;

  /// 24-hour clock; false (default) = 12-hour clock.
  final bool h24;

  /// Notifications: morning summary (and its time, minutes after midnight),
  /// rain/snow alerts, thunderstorm & wind alerts, extreme heat & cold alerts.
  final bool nMorning;
  final int morningMin;
  final bool nRain;
  final bool nStorm;
  final bool nExtreme;

  /// Quiet hourly "weather now" notification (one, replaced every hour; not 22:00–06:00).
  final bool nHourly;

  /// Sky background reacts to phone tilt (subtle parallax).
  final bool motion;

  const Settings({
    this.fahrenheit = false,
    this.mph = false,
    this.language,
    this.geoLanguage,
    this.h24 = false,
    this.nMorning = true,
    this.morningMin = 420,
    this.nRain = true,
    this.nStorm = true,
    this.nExtreme = true,
    this.nHourly = true,
    this.motion = true,
  });

  Settings copyWith({
    bool? fahrenheit,
    bool? mph,
    String? language,
    bool systemLanguage = false,
    String? geoLanguage,
    bool? h24,
    bool? nMorning,
    int? morningMin,
    bool? nRain,
    bool? nStorm,
    bool? nExtreme,
    bool? nHourly,
    bool? motion,
  }) =>
      Settings(
        fahrenheit: fahrenheit ?? this.fahrenheit,
        mph: mph ?? this.mph,
        language: systemLanguage ? null : (language ?? this.language),
        geoLanguage: geoLanguage ?? this.geoLanguage,
        h24: h24 ?? this.h24,
        nMorning: nMorning ?? this.nMorning,
        morningMin: morningMin ?? this.morningMin,
        nRain: nRain ?? this.nRain,
        nStorm: nStorm ?? this.nStorm,
        nExtreme: nExtreme ?? this.nExtreme,
        nHourly: nHourly ?? this.nHourly,
        motion: motion ?? this.motion,
      );
}

/// Saves cities, settings and the last forecast per city on the device.
class Storage {
  static const _kCities = 'cities';
  static const _kSelected = 'selected';
  static const _kF = 'fahrenheit';
  static const _kMph = 'mph';
  static const _kEn = 'english'; // v1/v2 setting, migrated to _kLang
  static const _kLang = 'language';
  static const _kCache = 'fc:';
  static const _kGeoLang = 'geoLanguage';
  static const _kH24 = 'h24';
  static const _kHint = 'hintDrag';

  Future<SharedPreferences> get _p => SharedPreferences.getInstance();

  /// Re-read values another isolate (the background worker) may have written.
  Future<void> reload() async {
    try {
      await (await _p).reload();
    } catch (_) {}
  }

  Future<List<Place>> loadCities() async {
    final raw = (await _p).getString(_kCities);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List).whereType<Map<String, dynamic>>().map(Place.fromGeo).toList();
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
    String? lang = p.getString(_kLang);
    if (lang == null && (p.getBool(_kEn) ?? false)) lang = 'en';
    return Settings(
      fahrenheit: p.getBool(_kF) ?? false,
      mph: p.getBool(_kMph) ?? false,
      language: (lang == null || lang.isEmpty) ? null : lang,
      geoLanguage: p.getString(_kGeoLang),
      h24: p.getBool(_kH24) ?? false,
      nMorning: p.getBool('nMorning') ?? true,
      morningMin: (p.getInt('morningMin') ?? 420).clamp(0, 1439),
      nRain: p.getBool('nRain') ?? true,
      nStorm: p.getBool('nStorm') ?? true,
      nExtreme: p.getBool('nExtreme') ?? true,
      nHourly: p.getBool('nHourly') ?? true,
      motion: p.getBool('motion') ?? true,
    );
  }

  Future<void> saveSettings(Settings s) async {
    final p = await _p;
    await p.setBool(_kF, s.fahrenheit);
    await p.setBool(_kMph, s.mph);
    await p.remove(_kEn);
    await p.setBool(_kH24, s.h24);
    await p.setBool('nMorning', s.nMorning);
    await p.setInt('morningMin', s.morningMin);
    await p.setBool('nRain', s.nRain);
    await p.setBool('nStorm', s.nStorm);
    await p.setBool('nExtreme', s.nExtreme);
    await p.setBool('nHourly', s.nHourly);
    await p.setBool('motion', s.motion);
    if (s.geoLanguage != null) await p.setString(_kGeoLang, s.geoLanguage!);
    if (s.language == null) {
      await p.remove(_kLang);
    } else {
      await p.setString(_kLang, s.language!);
    }
  }

  /// Whether the first-run "drag the graph" hint was already shown.
  Future<bool> hintSeen() async => (await _p).getBool(_kHint) ?? false;
  Future<void> setHintSeen() async => (await _p).setBool(_kHint, true);

  // ---- forecast cache (instant start, offline) ----

  Future<void> saveForecast(Forecast f) async {
    try {
      final data = jsonEncode({
        'at': f.fetchedAt.toIso8601String(),
        'f': f.raw,
        'a': f.rawAir,
      });
      await (await _p).setString('$_kCache${f.place.key}', data);
    } catch (_) {}
  }

  Future<Forecast?> loadForecast(Place place) async {
    try {
      final s = (await _p).getString('$_kCache${place.key}');
      if (s == null) return null;
      final j = jsonDecode(s) as Map<String, dynamic>;
      final at = DateTime.tryParse('${j['at']}') ?? DateTime(1970);
      if (DateTime.now().difference(at) > const Duration(days: 9)) return null;
      return Forecast.fromJson(place, j['f'] as Map<String, dynamic>, j['a'] as Map<String, dynamic>?,
          fetchedAt: at);
    } catch (_) {
      return null;
    }
  }

  Future<void> removeForecast(Place place) async => (await _p).remove('$_kCache${place.key}');
}
