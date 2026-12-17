import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/weather.dart';
import '../utils/af_geo.dart';
import '../utils/astro.dart';

/// MET Norway Locationforecast 2.0 — Hawa's second (backup) weather source.
///
/// Used automatically when Open-Meteo cannot be reached. The MET answer is turned
/// into the same shape as an Open-Meteo answer, so the rest of the app (cache,
/// horizon, almanac, widgets, alerts) works unchanged.
///
/// MET terms: identify the app in User-Agent, honour Expires / Last-Modified
/// (If-Modified-Since → 304), and don't hammer the service.
class MetApi {
  static const _host = 'api.met.no';
  static const userAgent = 'HawaWeather/5.0 (github.com/arab123444s-glitch/hawa-weather)';

  final http.Client _client;
  MetApi(this._client);

  Map<String, String> get _headers => kIsWeb ? const {} : const {'User-Agent': userAgent};

  /// Best guess of the place's UTC offset when Open-Meteo (which tells us) is down.
  static Duration guessOffset(Place p, {Duration? known}) {
    if (known != null) return known;
    if (AfGeo.contains(p.lat, p.lon)) return const Duration(hours: 4, minutes: 30);
    if (p.gps) return DateTime.now().timeZoneOffset;
    // Solar time, rounded to the half hour.
    return Duration(minutes: ((p.lon / 15) * 2).round() * 30);
  }

  /// Fetches a forecast. [cached] is the last saved forecast for the place
  /// (re-used on HTTP 304 or while MET says the data has not expired).
  Future<Forecast> fetch(Place p, {Forecast? cached}) async {
    final prefs = await SharedPreferences.getInstance();
    final metaKey = 'met:${p.key}';
    final meta = prefs.getString(metaKey)?.split('|');
    final lastMod = (meta != null && meta.isNotEmpty && meta[0].isNotEmpty) ? meta[0] : null;
    final expires = meta != null && meta.length > 1 ? int.tryParse(meta[1]) ?? 0 : 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    final haveMet = cached != null && cached.source == 'met';
    if (haveMet && now < expires) {
      return Forecast.fromJson(p, cached.raw, null, fetchedAt: cached.fetchedAt);
    }

    var res = await _get('complete', p, haveMet ? lastMod : null);
    if (res.statusCode == 404 || res.statusCode == 422) res = await _get('compact', p, null);

    final exp = _httpDate(res.headers['expires'])?.millisecondsSinceEpoch ?? now + 30 * 60000;
    final lm = res.headers['last-modified'] ?? lastMod ?? '';
    if (res.statusCode == 304 && haveMet) {
      await prefs.setString(metaKey, '$lm|${max(exp, now + 10 * 60000)}');
      return Forecast.fromJson(p, cached.raw, null);
    }
    if (res.statusCode == 429) throw Exception('MET 429');
    if (res.statusCode != 200) throw Exception('MET ${res.statusCode}');

    final body = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final offset = guessOffset(p, known: cached?.utcOffset);
    final raw = convert(body, p.lat, p.lon, offset);
    await prefs.setString(metaKey, '$lm|${max(exp, now + 10 * 60000)}');
    return Forecast.fromJson(p, raw, null);
  }

  /// Plain fetch without caching (used by the Afghanistan map fallback).
  Future<Map<String, dynamic>> fetchConverted(double lat, double lon, Duration offset) async {
    final res = await _get('compact', Place(name: '', lat: lat, lon: lon), null);
    if (res.statusCode != 200) throw Exception('MET ${res.statusCode}');
    return convert(jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>, lat, lon, offset);
  }

  Future<http.Response> _get(String product, Place p, String? ifModifiedSince) {
    final uri = Uri.https(_host, '/weatherapi/locationforecast/2.0/$product', {
      'lat': p.lat.toStringAsFixed(4),
      'lon': p.lon.toStringAsFixed(4),
    });
    final h = {..._headers};
    if (ifModifiedSince != null && !kIsWeb) h['If-Modified-Since'] = ifModifiedSince;
    return _client.get(uri, headers: h).timeout(const Duration(seconds: 20));
  }

  static DateTime? _httpDate(String? s) {
    if (s == null) return null;
    try {
      return _parseHttpDate(s);
    } catch (_) {
      return null;
    }
  }

  static DateTime? _parseHttpDate(String s) {
    // e.g. "Thu, 17 Dec 2026 05:21:13 GMT"
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final m = RegExp(r'(\d{1,2}) (\w{3}) (\d{4}) (\d{2}):(\d{2}):(\d{2})').firstMatch(s);
    if (m == null) return null;
    final mon = months.indexOf(m.group(2)!) + 1;
    if (mon <= 0) return null;
    return DateTime.utc(int.parse(m.group(3)!), mon, int.parse(m.group(1)!), int.parse(m.group(4)!),
        int.parse(m.group(5)!), int.parse(m.group(6)!));
  }

  // ---------------------------------------------------------------- conversion

  /// MET symbol_code → WMO weather code (the codes Open-Meteo uses).
  static int wmo(String? symbol) {
    var s = (symbol ?? 'cloudy').toLowerCase();
    s = s.replaceAll(RegExp(r'_(day|night|polartwilight)$'), '');
    s = s.replaceAll('lightssleet', 'lightsleet').replaceAll('lightssnow', 'lightsnow');
    if (s.contains('thunder')) return s.contains('heavy') ? 96 : 95;
    final showers = s.contains('showers');
    final light = s.startsWith('light');
    final heavy = s.startsWith('heavy');
    if (s.contains('sleet')) return heavy ? 69 : 68;
    if (s.contains('snow')) {
      if (showers) return heavy ? 86 : 85;
      return light ? 71 : heavy ? 75 : 73;
    }
    if (s.contains('rain')) {
      if (showers) return light ? 80 : heavy ? 82 : 81;
      return light ? 61 : heavy ? 65 : 63;
    }
    switch (s) {
      case 'clearsky':
        return 0;
      case 'fair':
        return 1;
      case 'partlycloudy':
        return 2;
      case 'fog':
        return 45;
      default:
        return 3;
    }
  }

  static bool _wetCode(int c) => c >= 51;

  /// Turns a MET Locationforecast answer into an Open-Meteo-shaped map.
  static Map<String, dynamic> convert(Map<String, dynamic> met, double lat, double lon, Duration offset) {
    final series = ((met['properties'] as Map?)?['timeseries'] as List?) ?? const [];
    final entries = <_Entry>[];
    for (final e in series) {
      if (e is! Map) continue;
      final t = DateTime.tryParse('${e['time']}')?.toUtc();
      final data = e['data'] as Map?;
      if (t == null || data == null) continue;
      final inst = ((data['instant'] as Map?)?['details'] as Map?) ?? const {};
      _Period? per(String k, int hours) {
        final n = data[k] as Map?;
        if (n == null) return null;
        final d = (n['details'] as Map?) ?? const {};
        return _Period(
          hours,
          (n['summary'] as Map?)?['symbol_code']?.toString(),
          _n(d['precipitation_amount']) ?? 0,
          _n(d['precipitation_amount_max']),
          _n(d['probability_of_precipitation']),
        );
      }

      entries.add(_Entry(t, inst, per('next_1_hours', 1) ?? per('next_6_hours', 6) ?? per('next_12_hours', 12)));
    }
    if (entries.isEmpty) throw const FormatException('empty MET answer');
    entries.sort((a, b) => a.t.compareTo(b.t));

    // ---- hourly grid (MET is hourly for ~2.5 days, then 6-hourly) ----
    // Grid on whole local hours (e.g. Kabul is UTC+4:30, so UTC xx:30).
    var start = entries.first.t;
    final lm = start.add(offset).minute;
    if (lm != 0) start = start.add(Duration(minutes: 60 - lm));
    final end = entries.last.t;
    final hours = <DateTime>[];
    for (var t = start; !t.isAfter(end); t = t.add(const Duration(hours: 1))) {
      hours.add(t);
    }
    double? interp(DateTime t, String key) {
      _Entry? a, b;
      for (final e in entries) {
        if (!e.t.isAfter(t)) a = e;
        if (e.t.isAfter(t)) {
          b = e;
          break;
        }
      }
      final va = a == null ? null : _n(a.inst[key]);
      final vb = b == null ? null : _n(b.inst[key]);
      if (va == null) return vb;
      if (vb == null || a!.t == t) return va;
      final f = t.difference(a.t).inMinutes / b!.t.difference(a.t).inMinutes;
      return va + (vb - va) * f;
    }

    _Period? periodAt(DateTime t) {
      _Period? best;
      for (final e in entries) {
        if (e.t.isAfter(t)) break;
        final p = e.p;
        if (p != null && t.difference(e.t).inHours < p.hours) best = p;
      }
      return best;
    }

    String local(DateTime utc) {
      final l = utc.add(offset);
      String two(int v) => v.toString().padLeft(2, '0');
      return '${l.year}-${two(l.month)}-${two(l.day)}T${two(l.hour)}:${two(l.minute)}';
    }

    final hTime = <String>[], hTemp = <double>[], hFeels = <double>[], hProb = <int>[], hRain = <double>[];
    final hCode = <int>[], hWind = <double>[], hDir = <int>[], hUv = <double>[], hVis = <double>[];
    final hCloud = <int>[], hRh = <int>[], hDay = <int>[], hPres = <double>[], hDew = <double>[], hGust = <double>[];
    final hRainMax = <double?>[];
    var estimated = false;

    for (final t in hours) {
      final temp = interp(t, 'air_temperature') ?? 0;
      final rh = (interp(t, 'relative_humidity') ?? 50).clamp(0, 100).toDouble();
      final ws = interp(t, 'wind_speed') ?? 0; // m/s
      final cloud = (interp(t, 'cloud_area_fraction') ?? 0).clamp(0, 100).toDouble();
      final p = periodAt(t);
      final perHour = p == null ? 0.0 : p.amount / p.hours;
      final code = wmo(p?.symbol);
      final fog = interp(t, 'fog_area_fraction') ?? 0;
      final uvClear = interp(t, 'ultraviolet_index_clear_sky') ?? 0;
      final elev = Astro.elevation(t, lat, lon);
      // Steadman apparent temperature (shade).
      final e = rh / 100 * 6.105 * exp(17.27 * temp / (237.7 + temp));
      final feels = temp + 0.33 * e - 0.70 * ws - 4.0;
      hTime.add(local(t));
      hTemp.add(_r1(temp));
      hFeels.add(_r1(feels));
      hRain.add(_r1(perHour));
      hRainMax.add(p?.amountMax == null ? null : p!.amountMax! / p.hours);
      if (p?.probability != null) {
        hProb.add(p!.probability!.round());
      } else {
        hProb.add(-1);
        estimated = true;
      }
      hCode.add(code);
      hWind.add(_r1(ws * 3.6));
      hDir.add((interp(t, 'wind_from_direction') ?? 0).round() % 360);
      hUv.add(_r1(elev <= 0 ? 0 : uvClear * (1 - 0.75 * pow(cloud / 100, 3.4))));
      hVis.add(code == 45 || fog > 50 ? 800 : fog > 10 ? 5000 : 20000);
      hCloud.add(cloud.round());
      hRh.add(rh.round());
      hDay.add(elev > -0.833 ? 1 : 0);
      hPres.add(_r1(interp(t, 'air_pressure_at_sea_level') ?? 0));
      final dew = interp(t, 'dew_point_temperature') ?? _dewPoint(temp, rh);
      hDew.add(_r1(dew));
      hGust.add(_r1((interp(t, 'wind_speed_of_gust') ?? ws * 1.5) * 3.6));
    }

    // Estimated chance of precipitation where MET gives none: from amounts,
    // the upper amount, cloud cover and the neighbouring hours.
    if (estimated) {
      final base = List<double>.generate(hours.length, (i) {
        if (hProb[i] >= 0) return hProb[i].toDouble();
        final a = hRain[i], mx = hRainMax[i] ?? 0;
        if (a >= 0.1) return 60 + 35 * min(1.0, a / 2);
        if (mx >= 0.1) return 30 + 20 * min(1.0, mx);
        if (_wetCode(hCode[i]) && hCode[i] != 45) return 35;
        return ((hCloud[i] - 60) / 40 * 15).clamp(0, 15).toDouble();
      });
      for (int i = 0; i < hours.length; i++) {
        if (hProb[i] >= 0) continue;
        final nb = max(i > 0 ? base[i - 1] : 0.0, i + 1 < base.length ? base[i + 1] : 0.0);
        final v = max(base[i], nb * 0.7);
        hProb[i] = ((v / 5).round() * 5).clamp(0, 100);
      }
    }

    // ---- daily ----
    final dTime = <String>[], dCode = <int>[], dMax = <double>[], dMin = <double>[], dSum = <double>[];
    final dProb = <int>[], dRise = <String>[], dSet = <String>[], dUv = <double>[], dWind = <double>[];
    final byDay = <String, List<int>>{};
    for (int i = 0; i < hTime.length; i++) {
      byDay.putIfAbsent(hTime[i].substring(0, 10), () => []).add(i);
    }
    const sev = [95, 96, 86, 75, 85, 73, 71, 69, 68, 82, 65, 81, 63, 80, 61, 45, 3, 2, 1, 0];
    final firstDay = byDay.keys.isEmpty ? '' : byDay.keys.first;
    for (final entry in byDay.entries) {
      final idx = entry.value;
      if (idx.length < 3 && entry.key != firstDay) continue; // a sliver of a day at the end of the range
      final date = DateTime.parse(entry.key);
      final temps = idx.map((i) => hTemp[i]);
      final sum = idx.fold<double>(0, (a, i) => a + hRain[i]);
      final dayIdx = idx.where((i) => hDay[i] == 1).toList();
      final pool = dayIdx.isEmpty ? idx : dayIdx;
      int code;
      final wet = idx.where((i) => _wetCode(hCode[i]) && hCode[i] != 45).toList();
      if (sum >= 0.5 && wet.isNotEmpty) {
        code = wet.map((i) => hCode[i]).reduce((a, b) => sev.indexOf(a) <= sev.indexOf(b) ? a : b);
      } else {
        final counts = <int, int>{};
        for (final i in pool) {
          final c = _wetCode(hCode[i]) && hCode[i] != 45 ? 3 : hCode[i];
          counts[c] = (counts[c] ?? 0) + 1;
        }
        code = counts.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
      }
      final (rise, set) = Astro.sunTimes(date, lat, lon, offset);
      dTime.add(entry.key);
      dCode.add(code);
      dMax.add(temps.reduce(max));
      dMin.add(temps.reduce(min));
      dSum.add(_r1(sum));
      dProb.add(idx.map((i) => hProb[i]).reduce(max));
      dRise.add(rise == null ? '${entry.key}T06:00' : local(rise));
      dSet.add(set == null ? '${entry.key}T18:00' : local(set));
      dUv.add(idx.map((i) => hUv[i]).reduce(max));
      dWind.add(idx.map((i) => hWind[i]).reduce(max));
    }

    // ---- current: the hour nearest to now ----
    final nowUtc = DateTime.now().toUtc();
    var ci = 0;
    for (int i = 0; i < hours.length; i++) {
      if (!hours[i].isAfter(nowUtc)) ci = i;
    }
    final current = {
      'temperature_2m': hTemp[ci],
      'relative_humidity_2m': hRh[ci],
      'apparent_temperature': hFeels[ci],
      'is_day': hDay[ci],
      'precipitation': hRain[ci],
      'weather_code': hCode[ci],
      'cloud_cover': hCloud[ci],
      'pressure_msl': hPres[ci],
      'wind_speed_10m': hWind[ci],
      'wind_direction_10m': hDir[ci],
      'wind_gusts_10m': hGust[ci],
    };

    return {
      'hawa_source': 'met',
      'hawa_est': estimated,
      'utc_offset_seconds': offset.inSeconds,
      'current': current,
      'hourly': {
        'time': hTime,
        'temperature_2m': hTemp,
        'apparent_temperature': hFeels,
        'precipitation_probability': hProb,
        'precipitation': hRain,
        'weather_code': hCode,
        'wind_speed_10m': hWind,
        'wind_direction_10m': hDir,
        'uv_index': hUv,
        'visibility': hVis,
        'cloud_cover': hCloud,
        'relative_humidity_2m': hRh,
        'is_day': hDay,
        'pressure_msl': hPres,
        'dew_point_2m': hDew,
        'wind_gusts_10m': hGust,
      },
      'daily': {
        'time': dTime,
        'weather_code': dCode,
        'temperature_2m_max': dMax,
        'temperature_2m_min': dMin,
        'precipitation_sum': dSum,
        'precipitation_probability_max': dProb,
        'sunrise': dRise,
        'sunset': dSet,
        'uv_index_max': dUv,
        'wind_speed_10m_max': dWind,
      },
    };
  }

  static double _dewPoint(double t, double rh) {
    const a = 17.27, b = 237.7;
    final g = a * t / (b + t) + log(max(rh, 1) / 100);
    return b * g / (a - g);
  }

  static double? _n(dynamic v) => v is num ? v.toDouble() : null;
  static double _r1(double v) => (v * 10).roundToDouble() / 10;
}

class _Entry {
  final DateTime t;
  final Map inst;
  final _Period? p;
  _Entry(this.t, this.inst, this.p);
}

class _Period {
  final int hours;
  final String? symbol;
  final double amount;
  final double? amountMax;
  final double? probability;
  _Period(this.hours, this.symbol, this.amount, this.amountMax, this.probability);
}
