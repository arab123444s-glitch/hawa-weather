import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart' show kIsWeb, debugPrint;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/weather.dart';
import '../utils/af_geo.dart';
import '../utils/countries.dart';
import '../utils/strings.dart';
import 'blend.dart';
import 'met_api.dart';
import 'storage.dart';

/// One city on the Afghanistan map.
class MapPoint {
  final AfCity city;
  final double temp;
  final int code;
  final bool isDay;
  final List<double> max; // today, tomorrow
  final List<double> min;
  final List<int> dayCode;
  MapPoint(this.city, this.temp, this.code, this.isDay, this.max, this.min, this.dayCode);
}

/// Open-Meteo (main source: ECMWF, GFS, ICON …) with MET Norway as automatic backup.
class WeatherApi {
  static const _forecastHost = 'api.open-meteo.com';
  static const _geoHost = 'geocoding-api.open-meteo.com';
  static const _airHost = 'air-quality-api.open-meteo.com';

  final http.Client _client;
  WeatherApi([http.Client? client]) : _client = client ?? http.Client();

  // ------------------------------------------------------------------ search

  static DateTime _lastOsm = DateTime(2000);

  /// City search: Open-Meteo geocoding + OpenStreetMap Nominatim (which understands
  /// Pashto/Dari script and answers in the app language). Results are merged.
  Future<List<Place>> searchCities(String query) async {
    final q = query.trim();
    if (q.length < 2) return [];
    // A country name / code / alias ("UK", "USA", "Britain") → its capital first,
    // so "Uk" means London, United Kingdom — not the village of Uk in Siberia.
    final capital = Countries.capitalFor(q);
    final nonLatin = RegExp(r'[^\u0000-\u024F\s\d\-.,]').hasMatch(q);
    final results = await Future.wait([
      _searchOpenMeteo(q).then<List<(Place, double)>?>((v) => v, onError: (_) => null),
      _searchOsm(q).then<List<(Place, double)>?>((v) => v, onError: (_) => null),
    ]);
    final om = results[0], osm = results[1];
    if (om == null && osm == null && capital == null) throw Exception('search failed');
    // Non-Latin queries keep Nominatim's names (they come in the app language).
    final first = nonLatin ? (osm ?? []) : (om ?? []);
    final second = nonLatin ? (om ?? []) : (osm ?? []);
    bool near(Place a, Place b) => (a.lat - b.lat).abs() < 0.08 && (a.lon - b.lon).abs() < 0.08;
    final out = <(Place, double)>[];
    for (final r in [...first, ...second]) {
      final i = out.indexWhere((o) => near(o.$1, r.$1));
      if (i < 0) {
        out.add(r);
      } else if (r.$2 > out[i].$2) {
        out[i] = (out[i].$1, r.$2); // keep the first name, take the better rank
      }
    }
    // Rank by size/importance (stable: equal ranks keep the source order).
    final ranked = [for (var i = 0; i < out.length; i++) (out[i].$1, out[i].$2, i)]
      ..sort((a, b) => a.$2 != b.$2 ? b.$2.compareTo(a.$2) : a.$3.compareTo(b.$3));
    final places = [for (final r in ranked) r.$1];
    if (capital != null) {
      places.removeWhere((p) => near(p, capital));
      places.insert(0, capital);
    }
    return places.take(14).toList();
  }

  /// Results with a rank: the population (0 when unknown).
  Future<List<(Place, double)>> _searchOpenMeteo(String q) async {
    // Open-Meteo geocoding supports these language codes; fall back to English.
    final lang = S.lang == 'ps' ? 'en' : S.lang;
    final uri = Uri.https(_geoHost, '/v1/search', {'name': q, 'count': '10', 'language': lang, 'format': 'json'});
    final res = await _client.get(uri).timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) throw Exception('geo ${res.statusCode}');
    final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final list = (j['results'] as List?) ?? [];
    return list
        .whereType<Map<String, dynamic>>()
        .where((e) => e['latitude'] is num && e['longitude'] is num)
        .map((e) => (Place.fromGeo(e), ((e['population'] as num?) ?? 0).toDouble()))
        .toList();
  }

  /// Nominatim usage policy: max 1 request/second, identify the app.
  /// Results with a rank comparable to a population: 10^(importance × 8)
  /// (importance 0.88 ≈ 10 M like London, 0.3 ≈ a village).
  Future<List<(Place, double)>> _searchOsm(String q) async {
    final wait = const Duration(milliseconds: 1100) - DateTime.now().difference(_lastOsm);
    if (wait > Duration.zero) await Future.delayed(wait);
    _lastOsm = DateTime.now();
    final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
      'q': q,
      'format': 'jsonv2',
      'addressdetails': '1',
      'limit': '8',
      'featureType': 'settlement',
      'accept-language': '${S.lang},en',
    });
    final res = await _client
        .get(uri, headers: kIsWeb ? const {} : const {'User-Agent': MetApi.userAgent})
        .timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) throw Exception('osm ${res.statusCode}');
    final list = jsonDecode(utf8.decode(res.bodyBytes));
    if (list is! List) return [];
    final out = <(Place, double)>[];
    for (final e in list.whereType<Map<String, dynamic>>()) {
      // A whole country or province is not a forecast point (its centre can be anywhere).
      final type = '${e['addresstype'] ?? ''}';
      if (type == 'country' || type == 'state' || type == 'province' || type == 'region') continue;
      final lat = double.tryParse('${e['lat']}');
      final lon = double.tryParse('${e['lon']}');
      if (lat == null || lon == null) continue;
      final a = (e['address'] as Map?) ?? const {};
      final name = (e['name'] ?? a['city'] ?? a['town'] ?? a['village'] ?? '').toString().trim();
      if (name.isEmpty) continue;
      out.add((
        Place(
          name: name,
          region: (a['state'] ?? a['province'] ?? a['county'] ?? '').toString(),
          country: (a['country'] ?? '').toString(),
          lat: lat,
          lon: lon,
        ),
        pow(10, ((e['importance'] as num?) ?? 0).toDouble().clamp(0, 1) * 8).toDouble(),
      ));
    }
    return out;
  }

  /// Best-effort place name for coordinates (free BigDataCloud client endpoint, no key).
  Future<String?> reverseName(double lat, double lon) async => (await reverse(lat, lon)).$1;

  /// Place name and ISO country code for coordinates (both may be null).
  /// Inside Afghanistan the country is known offline from the border outline.
  Future<(String?, String?)> reverse(double lat, double lon) async {
    final inAf = AfGeo.contains(lat, lon);
    try {
      final uri = Uri.https('api.bigdatacloud.net', '/data/reverse-geocode-client', {
        'latitude': '$lat',
        'longitude': '$lon',
        'localityLanguage': 'en',
      });
      final res = await _client.get(uri).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return (null, inAf ? 'AF' : null);
      final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      final n = (j['city'] ?? j['locality'] ?? j['principalSubdivision'] ?? '').toString().trim();
      final cc = (j['countryCode'] ?? '').toString().trim();
      return (n.isEmpty ? null : n, cc.isEmpty ? (inAf ? 'AF' : null) : cc);
    } catch (_) {
      return (null, inAf ? 'AF' : null);
    }
  }

  // ---------------------------------------------------------------- forecast

  /// Raw forecast + air-quality JSON (air may be null).
  Future<(Map<String, dynamic>, Map<String, dynamic>?)> fetchRaw(Place p) async {
    final params = {
      'latitude': '${p.lat}',
      'longitude': '${p.lon}',
      'current': 'temperature_2m,relative_humidity_2m,apparent_temperature,is_day,'
          'precipitation,weather_code,cloud_cover,pressure_msl,wind_speed_10m,'
          'wind_direction_10m,wind_gusts_10m',
      'minutely_15': 'precipitation,temperature_2m,weather_code',
      'hourly': 'temperature_2m,apparent_temperature,precipitation_probability,precipitation,'
          'weather_code,wind_speed_10m,wind_direction_10m,uv_index,visibility,cloud_cover,'
          'relative_humidity_2m,is_day,pressure_msl,dew_point_2m,wind_gusts_10m',
      'daily': 'weather_code,temperature_2m_max,temperature_2m_min,precipitation_sum,'
          'precipitation_probability_max,sunrise,sunset,uv_index_max,wind_speed_10m_max',
      'timezone': 'auto',
      'forecast_days': '10',
    };
    // Several models in one call (ECMWF, GFS, ICON, GEM, Météo-France + best_match),
    // blended to the per-hour median (see Blend). One model if that call fails.
    final multiUri = Uri.https(_forecastHost, '/v1/forecast', {...params, 'models': Blend.models.join(',')});
    final fUri = Uri.https(_forecastHost, '/v1/forecast', params);
    final aUri = Uri.https(_airHost, '/v1/air-quality', {
      'latitude': '${p.lat}',
      'longitude': '${p.lon}',
      'current': 'us_aqi,pm2_5,pm10,dust',
      'timezone': 'auto',
    });

    final airFuture = _client
        .get(aUri)
        .timeout(const Duration(seconds: 15))
        .then<http.Response?>((r) => r, onError: (_) => null);
    Map<String, dynamic>? fj;
    try {
      final r = await _client.get(multiUri).timeout(const Duration(seconds: 20));
      if (r.statusCode == 200) {
        fj = Blend.merge(jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>);
      } else {
        debugPrint('multi-model forecast ${r.statusCode}, falling back to best_match');
      }
    } on FormatException catch (e) {
      debugPrint('multi-model parse failed: $e');
    } on TimeoutException catch (_) {
      debugPrint('multi-model timed out');
    }
    if (fj == null) {
      final fRes = await _client.get(fUri).timeout(const Duration(seconds: 15));
      if (fRes.statusCode != 200) throw Exception('forecast ${fRes.statusCode}');
      fj = jsonDecode(utf8.decode(fRes.bodyBytes)) as Map<String, dynamic>;
    }
    Map<String, dynamic>? aj;
    final aRes = await airFuture;
    if (aRes != null && aRes.statusCode == 200) {
      try {
        aj = jsonDecode(utf8.decode(aRes.bodyBytes)) as Map<String, dynamic>;
      } catch (_) {}
    }
    return (fj, aj);
  }

  /// QA only (`--dart-define=HAWA_DEMO_AGE=120`): pretend downloads are this many
  /// minutes old, to preview the offline "forecast" mode. 0 in real builds.
  static const _demoAge = int.fromEnvironment('HAWA_DEMO_AGE');

  /// Open-Meteo first; if it fails, MET Norway. Throws only if both fail.
  Future<Forecast> fetch(Place p) async {
    try {
      final (f, a) = await fetchRaw(p);
      final fc = Forecast.fromJson(p, f, a,
          fetchedAt: _demoAge > 0 ? DateTime.now().subtract(const Duration(minutes: _demoAge)) : null);
      await _rememberToday(fc);
      return fc;
    } catch (e) {
      debugPrint('Open-Meteo failed ($e), trying MET Norway');
      try {
        final cached = await Storage().loadForecast(p);
        final m = await MetApi(_client).fetch(p, cached: cached);
        return await _withTodayMemory(m);
      } catch (e2) {
        debugPrint('MET Norway failed too: $e2');
        rethrow;
      }
    }
  }

  // Today's high/low memory: MET only covers the hours from now on, so keep the
  // day's extremes seen so far — today's high must not shrink in the evening.
  static String _extKey(Place p) => 'ext:${p.key}';
  static String _ymd(DateTime d) => '${d.year}-${d.month}-${d.day}';

  Future<void> _rememberToday(Forecast f) async {
    try {
      if (f.days.isEmpty) return;
      final d = f.days.first;
      final p = await SharedPreferences.getInstance();
      final old = p.getString(_extKey(f.place))?.split('|');
      var lo = d.min, hi = d.max;
      if (old != null && old.length == 3 && old[0] == _ymd(d.date)) {
        lo = min(lo, double.tryParse(old[1]) ?? lo);
        hi = max(hi, double.tryParse(old[2]) ?? hi);
      }
      await p.setString(_extKey(f.place), '${_ymd(d.date)}|$lo|$hi');
    } catch (_) {}
  }

  Future<Forecast> _withTodayMemory(Forecast f) async {
    await _rememberToday(f);
    try {
      final p = await SharedPreferences.getInstance();
      final v = p.getString(_extKey(f.place))?.split('|');
      if (v == null || v.length != 3 || f.days.isEmpty || v[0] != _ymd(f.days.first.date)) return f;
      final daily = Map<String, dynamic>.from(f.raw['daily'] as Map);
      final mx = List<dynamic>.from(daily['temperature_2m_max'] as List);
      final mn = List<dynamic>.from(daily['temperature_2m_min'] as List);
      final times = (daily['time'] as List).map((e) => '$e').toList();
      final d0 = f.days.first.date;
      final i = times.indexWhere((t) => DateTime.tryParse(t)?.day == d0.day && DateTime.tryParse(t)?.month == d0.month);
      if (i < 0) return f;
      mx[i] = max((mx[i] as num).toDouble(), double.parse(v[2]));
      mn[i] = min((mn[i] as num).toDouble(), double.parse(v[1]));
      daily['temperature_2m_max'] = mx;
      daily['temperature_2m_min'] = mn;
      final raw = Map<String, dynamic>.from(f.raw)..['daily'] = daily;
      return Forecast.fromJson(f.place, raw, null, fetchedAt: f.fetchedAt);
    } catch (_) {
      return f;
    }
  }

  // ------------------------------------------------------------ Afghanistan map

  /// Current temperature and two-day highs/lows for the map cities, in one request.
  Future<List<MapPoint>> fetchMap(List<AfCity> cities) async {
    try {
      final uri = Uri.https(_forecastHost, '/v1/forecast', {
        'latitude': cities.map((c) => c.lat.toStringAsFixed(3)).join(','),
        'longitude': cities.map((c) => c.lon.toStringAsFixed(3)).join(','),
        'current': 'temperature_2m,weather_code,is_day',
        'daily': 'weather_code,temperature_2m_max,temperature_2m_min',
        'timezone': 'Asia/Kabul',
        'forecast_days': '2',
      });
      final res = await _client.get(uri).timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) throw Exception('map ${res.statusCode}');
      var j = jsonDecode(utf8.decode(res.bodyBytes));
      if (j is Map) j = [j];
      final list = (j as List).whereType<Map<String, dynamic>>().toList();
      if (list.length != cities.length) throw Exception('map size');
      return [
        for (int i = 0; i < cities.length; i++) _mapPoint(cities[i], list[i]),
      ];
    } catch (e) {
      debugPrint('map via Open-Meteo failed ($e), trying MET');
      final met = MetApi(_client);
      final out = <MapPoint>[];
      // A few at a time, to stay polite.
      for (int i = 0; i < cities.length; i += 4) {
        final batch = cities.skip(i).take(4).toList();
        final got = await Future.wait(batch.map((c) => met
            .fetchConverted(c.lat, c.lon, const Duration(hours: 4, minutes: 30))
            .then<MapPoint?>((raw) => _mapPoint(c, raw), onError: (_) => null)));
        out.addAll(got.whereType<MapPoint>());
      }
      if (out.isEmpty) rethrow;
      return out;
    }
  }

  static MapPoint _mapPoint(AfCity c, Map<String, dynamic> j) {
    final cur = (j['current'] as Map?) ?? const {};
    final d = (j['daily'] as Map?) ?? const {};
    List<double> dl(String k) => ((d[k] as List?) ?? const []).map((e) => e is num ? e.toDouble() : 0.0).toList();
    final codes = ((d['weather_code'] as List?) ?? const []).map((e) => e is num ? e.round() : 3).toList();
    return MapPoint(
      c,
      (cur['temperature_2m'] as num?)?.toDouble() ?? 0,
      (cur['weather_code'] as num?)?.round() ?? 3,
      (cur['is_day'] as num?)?.round() != 0,
      dl('temperature_2m_max'),
      dl('temperature_2m_min'),
      codes,
    );
  }
}
