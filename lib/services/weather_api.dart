import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/weather.dart';

/// Open-Meteo: free, no API key, blends ECMWF, GFS, ICON and national models.
class WeatherApi {
  static const _forecastHost = 'api.open-meteo.com';
  static const _geoHost = 'geocoding-api.open-meteo.com';
  static const _airHost = 'air-quality-api.open-meteo.com';

  final http.Client _client;
  WeatherApi([http.Client? client]) : _client = client ?? http.Client();

  Future<List<Place>> searchCities(String query) async {
    if (query.trim().length < 2) return [];
    final uri = Uri.https(_geoHost, '/v1/search', {
      'name': query.trim(),
      'count': '10',
      'language': 'en',
      'format': 'json',
    });
    final res = await _client.get(uri).timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) throw Exception('geo ${res.statusCode}');
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    final list = (j['results'] as List?) ?? [];
    return list.map((e) => Place.fromGeo(e as Map<String, dynamic>)).toList();
  }

  Future<Forecast> fetch(Place p) async {
    final fUri = Uri.https(_forecastHost, '/v1/forecast', {
      'latitude': '${p.lat}',
      'longitude': '${p.lon}',
      'current': 'temperature_2m,relative_humidity_2m,apparent_temperature,is_day,'
          'precipitation,weather_code,cloud_cover,pressure_msl,wind_speed_10m,'
          'wind_direction_10m,wind_gusts_10m',
      'minutely_15': 'precipitation',
      'hourly': 'temperature_2m,precipitation_probability,precipitation,weather_code,'
          'wind_speed_10m,uv_index,visibility',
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

    final results = await Future.wait([
      _client.get(fUri).timeout(const Duration(seconds: 15)),
      _client.get(aUri).timeout(const Duration(seconds: 15)).then<http.Response?>((r) => r,
          onError: (_) => null),
    ]);
    final fRes = results[0]!;
    if (fRes.statusCode != 200) throw Exception('forecast ${fRes.statusCode}');
    AirQuality? air;
    final aRes = results[1];
    if (aRes != null && aRes.statusCode == 200) {
      try {
        air = AirQuality.fromJson(jsonDecode(aRes.body));
      } catch (_) {}
    }
    return Forecast.fromJson(p, jsonDecode(fRes.body), air);
  }
}
