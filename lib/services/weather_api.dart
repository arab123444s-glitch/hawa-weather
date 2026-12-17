import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/weather.dart';
import '../utils/strings.dart';

/// Open-Meteo: free, no API key, blends ECMWF, GFS, ICON and national models.
class WeatherApi {
  static const _forecastHost = 'api.open-meteo.com';
  static const _geoHost = 'geocoding-api.open-meteo.com';
  static const _airHost = 'air-quality-api.open-meteo.com';

  final http.Client _client;
  WeatherApi([http.Client? client]) : _client = client ?? http.Client();

  Future<List<Place>> searchCities(String query) async {
    final q = query.trim();
    if (q.length < 2) return [];
    // Open-Meteo geocoding supports these language codes; fall back to English.
    final lang = S.lang == 'ps' ? 'en' : S.lang;
    final uri = Uri.https(_geoHost, '/v1/search', {
      'name': q,
      'count': '12',
      'language': lang,
      'format': 'json',
    });
    final res = await _client.get(uri).timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) throw Exception('geo ${res.statusCode}');
    final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final list = (j['results'] as List?) ?? [];
    return list
        .whereType<Map<String, dynamic>>()
        .where((e) => e['latitude'] is num && e['longitude'] is num)
        .map(Place.fromGeo)
        .toList();
  }

  /// Best-effort place name for coordinates (free BigDataCloud client endpoint, no key).
  Future<String?> reverseName(double lat, double lon) async => (await reverse(lat, lon)).$1;

  /// Place name and ISO country code for coordinates (both may be null).
  Future<(String?, String?)> reverse(double lat, double lon) async {
    try {
      final uri = Uri.https('api.bigdatacloud.net', '/data/reverse-geocode-client', {
        'latitude': '$lat',
        'longitude': '$lon',
        'localityLanguage': 'en',
      });
      final res = await _client.get(uri).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return (null, null);
      final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      final n = (j['city'] ?? j['locality'] ?? j['principalSubdivision'] ?? '').toString().trim();
      final cc = (j['countryCode'] ?? '').toString().trim();
      return (n.isEmpty ? null : n, cc.isEmpty ? null : cc);
    } catch (_) {
      return (null, null);
    }
  }

  /// Raw forecast + air-quality JSON (air may be null).
  Future<(Map<String, dynamic>, Map<String, dynamic>?)> fetchRaw(Place p) async {
    final fUri = Uri.https(_forecastHost, '/v1/forecast', {
      'latitude': '${p.lat}',
      'longitude': '${p.lon}',
      'current': 'temperature_2m,relative_humidity_2m,apparent_temperature,is_day,'
          'precipitation,weather_code,cloud_cover,pressure_msl,wind_speed_10m,'
          'wind_direction_10m,wind_gusts_10m',
      'minutely_15': 'precipitation',
      'hourly': 'temperature_2m,apparent_temperature,precipitation_probability,precipitation,'
          'weather_code,wind_speed_10m,wind_direction_10m,uv_index,visibility,cloud_cover,'
          'relative_humidity_2m,is_day',
      'daily': 'weather_code,temperature_2m_max,temperature_2m_min,precipitation_sum,'
          'precipitation_probability_max,sunrise,sunset,uv_index_max,wind_speed_10m_max',
      'timezone': 'auto',
      'forecast_days': '10',
    });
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
    final fRes = await _client.get(fUri).timeout(const Duration(seconds: 15));
    if (fRes.statusCode != 200) throw Exception('forecast ${fRes.statusCode}');
    final fj = jsonDecode(utf8.decode(fRes.bodyBytes)) as Map<String, dynamic>;
    Map<String, dynamic>? aj;
    final aRes = await airFuture;
    if (aRes != null && aRes.statusCode == 200) {
      try {
        aj = jsonDecode(utf8.decode(aRes.bodyBytes)) as Map<String, dynamic>;
      } catch (_) {}
    }
    return (fj, aj);
  }

  Future<Forecast> fetch(Place p) async {
    final (f, a) = await fetchRaw(p);
    return Forecast.fromJson(p, f, a);
  }
}
