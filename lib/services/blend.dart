// Multi-model blending for Open-Meteo responses (pure Dart, no Flutter imports).
//
// One request asks Open-Meteo for several weather models at once
// (`models=best_match,ecmwf_ifs025,…`). Each variable then comes back with a
// model suffix, e.g. `temperature_2m_gfs_seamless`. [Blend.merge] turns that
// into the normal single-model shape the rest of the app reads:
//
// * numbers (temperature, wind, rain amount and chance, clouds …) = the median
//   of the models that have a value for that hour (one wild model cannot drag
//   the forecast away);
// * weather code = "most-severe majority": the highest severity that more than
//   half of the models agree on, then the most common code at that level;
// * wind direction, UV, visibility, sunrise/sunset, is_day and the 15-minute
//   nowcast come from `best_match` (Open-Meteo's best local model);
// * "current" = median of every model's hourly value at this 15-minute step,
//   with Open-Meteo's own current value as one extra vote, so the big number
//   and the hourly chart agree.

class Blend {
  /// Models asked for in one request. best_match is the local high-resolution
  /// mix (HRRR in the US, ICON-D2/AROME in Europe …) and the fallback for
  /// fields that are not blended.
  static const models = [
    'best_match',
    'ecmwf_ifs025',
    'gfs_seamless',
    'icon_seamless',
    'gem_seamless',
    'meteofrance_seamless',
  ];

  static const _voters = [
    'ecmwf_ifs025',
    'gfs_seamless',
    'icon_seamless',
    'gem_seamless',
    'meteofrance_seamless',
  ];

  static const _hourlyMedian = {
    'temperature_2m',
    'apparent_temperature',
    'precipitation_probability',
    'precipitation',
    'wind_speed_10m',
    'wind_gusts_10m',
    'cloud_cover',
    'relative_humidity_2m',
    'dew_point_2m',
    'pressure_msl',
  };

  static const _dailyMedian = {
    'temperature_2m_max',
    'temperature_2m_min',
    'precipitation_sum',
    'precipitation_probability_max',
    'wind_speed_10m_max',
  };

  static const _intVars = {
    'precipitation_probability',
    'cloud_cover',
    'relative_humidity_2m',
    'precipitation_probability_max',
    'wind_direction_10m',
    'is_day',
  };

  /// True when [j] is a multi-model response (suffixed keys).
  static bool isMulti(Map<String, dynamic> j) {
    final h = j['hourly'];
    return h is Map && h.keys.any((k) => '$k'.endsWith('_best_match'));
  }

  static double? _num(dynamic v) => v is num ? v.toDouble() : null;

  static double? median(List<double> v) {
    if (v.isEmpty) return null;
    v.sort();
    final n = v.length;
    return n.isOdd ? v[n ~/ 2] : (v[n ~/ 2 - 1] + v[n ~/ 2]) / 2;
  }

  /// Severity class of a WMO code (higher = more weather).
  static int severity(int c) {
    if (c >= 95) return 7; // thunder
    if ((c >= 71 && c <= 77) || c == 85 || c == 86) return 6; // snow
    if (c == 66 || c == 67 || c == 56 || c == 57) return 6; // freezing
    if ((c >= 61 && c <= 65) || (c >= 80 && c <= 82) || c == 68 || c == 69) return 5; // rain
    if (c >= 51 && c <= 55) return 4; // drizzle
    if (c == 45 || c == 48) return 3; // fog
    if (c == 3) return 2;
    if (c == 2) return 1;
    return 0;
  }

  /// Most-severe majority vote over the models' codes.
  static int? consensus(List<int> codes) {
    if (codes.isEmpty) return null;
    final n = codes.length;
    // Highest severity s such that more than half of the models are at >= s.
    var level = 0;
    for (var s = 7; s >= 0; s--) {
      final atLeast = codes.where((c) => severity(c) >= s).length;
      if (atLeast * 2 > n) {
        level = s;
        break;
      }
    }
    // Among models at >= level, pick the most common code at exactly that level
    // (ties: the stronger code). Snow vs rain share levels 5/6 by design.
    final pool = codes.where((c) => severity(c) == level).toList();
    if (pool.isEmpty) {
      final up = codes.where((c) => severity(c) >= level).toList()
        ..sort((a, b) => severity(a).compareTo(severity(b)));
      return up.isEmpty ? codes.first : up.first;
    }
    final count = <int, int>{};
    for (final c in pool) {
      count[c] = (count[c] ?? 0) + 1;
    }
    final best = count.entries.toList()
      ..sort((a, b) => b.value != a.value ? b.value.compareTo(a.value) : b.key.compareTo(a.key));
    return best.first.key;
  }

  static List<String> _bases(Map h) {
    final out = <String>{};
    for (final k in h.keys) {
      final s = '$k';
      if (s.endsWith('_best_match')) out.add(s.substring(0, s.length - '_best_match'.length));
    }
    return out.toList();
  }

  static List _col(Map h, String base, String model) => (h['${base}_$model'] as List?) ?? const [];

  /// Blend one section (hourly or daily).
  static Map<String, dynamic> _section(Map h, Set<String> medianVars, {required List<String> usedModels}) {
    final out = <String, dynamic>{'time': h['time']};
    final n = (h['time'] as List?)?.length ?? 0;
    for (final base in _bases(h)) {
      final bm = _col(h, base, 'best_match');
      final isCode = base == 'weather_code';
      final isMedian = medianVars.contains(base);
      if (!isCode && !isMedian) {
        out[base] = bm;
        continue;
      }
      final cols = [for (final m in _voters) _col(h, base, m)];
      final res = List<dynamic>.filled(n, null);
      for (var i = 0; i < n; i++) {
        final vals = <double>[];
        for (var m = 0; m < cols.length; m++) {
          final v = i < cols[m].length ? _num(cols[m][i]) : null;
          if (v != null) {
            vals.add(v);
            if (!usedModels.contains(_voters[m])) usedModels.add(_voters[m]);
          }
        }
        final b = i < bm.length ? _num(bm[i]) : null;
        if (vals.length < 2) {
          // Too few models for this hour (far range): trust best_match.
          if (b != null) vals.add(b);
        }
        if (vals.isEmpty) continue;
        if (isCode) {
          res[i] = consensus(vals.map((e) => e.round()).toList());
        } else {
          final med = median(vals)!;
          res[i] = _intVars.contains(base) ? med.round() : double.parse(med.toStringAsFixed(2));
        }
      }
      out[base] = res;
    }
    return out;
  }

  /// Merge a multi-model response into single-model shape (see file header).
  static Map<String, dynamic> merge(Map<String, dynamic> j) {
    if (!isMulti(j)) return j;
    final used = <String>[];
    final out = Map<String, dynamic>.from(j);
    final h = j['hourly'] as Map;
    out['hourly'] = _section(h, _hourlyMedian, usedModels: used);
    if (j['daily'] is Map) {
      final d = _section(j['daily'] as Map, _dailyMedian, usedModels: <String>[]);
      // Keep the day's high/low consistent with the blended hours where they exist.
      out['daily'] = _fixDaily(d, out['hourly'] as Map<String, dynamic>);
    }
    if (j['minutely_15'] is Map) {
      final m = j['minutely_15'] as Map;
      out['minutely_15'] = {
        'time': m['time'],
        for (final base in _bases(m)) base: _col(m, base, 'best_match'),
      };
    }
    if (j['current'] is Map) {
      out['current'] = _current(Map<String, dynamic>.from(j['current'] as Map), h, j);
    }
    out['hawa_models'] = used;
    return out;
  }

  /// Daily high/low: the median of each model's own high/low, but never inside
  /// the range of the blended hours of that day (keeps chart and list in step).
  static Map<String, dynamic> _fixDaily(Map<String, dynamic> d, Map<String, dynamic> h) {
    final times = ((d['time'] as List?) ?? const []).map((e) => '$e').toList();
    final hTimes = ((h['time'] as List?) ?? const []).map((e) => '$e').toList();
    final hT = (h['temperature_2m'] as List?) ?? const [];
    final mx = List<dynamic>.from((d['temperature_2m_max'] as List?) ?? const []);
    final mn = List<dynamic>.from((d['temperature_2m_min'] as List?) ?? const []);
    for (var i = 0; i < times.length && i < mx.length && i < mn.length; i++) {
      final day = times[i];
      final vals = <double>[];
      for (var k = 0; k < hTimes.length && k < hT.length; k++) {
        if (hTimes[k].startsWith(day)) {
          final v = _num(hT[k]);
          if (v != null) vals.add(v);
        }
      }
      if (vals.length < 20) continue;
      final hi = vals.reduce((a, b) => a > b ? a : b);
      final lo = vals.reduce((a, b) => a < b ? a : b);
      final x = _num(mx[i]), n = _num(mn[i]);
      if (x != null && x < hi) mx[i] = hi;
      if (n != null && n > lo) mn[i] = lo;
    }
    return {...d, 'temperature_2m_max': mx, 'temperature_2m_min': mn};
  }

  /// Current conditions: median of the models' hourly values interpolated to the
  /// current time, plus Open-Meteo's current value as one vote.
  static Map<String, dynamic> _current(Map<String, dynamic> cur, Map h, Map<String, dynamic> j) {
    final t = DateTime.tryParse('${cur['time']}');
    final times = ((h['time'] as List?) ?? const []).map((e) => DateTime.tryParse('$e')).toList();
    if (t == null || times.isEmpty) return cur;
    var k = -1;
    for (var i = 0; i < times.length; i++) {
      final ti = times[i];
      if (ti != null && !ti.isAfter(t)) k = i;
    }
    if (k < 0) return cur;
    final frac = ((t.difference(times[k]!).inMinutes) / 60).clamp(0.0, 1.0);
    double? at(List col) {
      final a = k < col.length ? _num(col[k]) : null;
      final b = k + 1 < col.length ? _num(col[k + 1]) : null;
      if (a == null) return null;
      if (b == null) return a;
      return a + (b - a) * frac;
    }

    const blend = {
      'temperature_2m',
      'apparent_temperature',
      'wind_speed_10m',
      'wind_gusts_10m',
      'cloud_cover',
      'relative_humidity_2m',
      'pressure_msl',
    };
    final out = Map<String, dynamic>.from(cur);
    for (final base in blend) {
      final vals = <double>[];
      for (final m in _voters) {
        final v = at(_col(h, base, m));
        if (v != null) vals.add(v);
      }
      final own = _num(cur[base]);
      if (own != null) vals.add(own);
      if (vals.length < 2) continue;
      final med = median(vals)!;
      out[base] = _intVars.contains(base) || base == 'cloud_cover' || base == 'relative_humidity_2m'
          ? med.round()
          : double.parse(med.toStringAsFixed(1));
    }
    // Weather code now: rain/snow from the 15-minute nowcast wins; otherwise the
    // models' consensus for this hour (with the current code as one vote).
    final own = _num(cur['weather_code'])?.round();
    final codes = <int>[
      for (final m in _voters)
        if (k < _col(h, 'weather_code', m).length && _num(_col(h, 'weather_code', m)[k]) != null)
          _num(_col(h, 'weather_code', m)[k])!.round(),
      if (own != null) own,
    ];
    final wet = (_num(cur['precipitation']) ?? 0) >= 0.1;
    if (wet && own != null && severity(own) >= 4) {
      out['weather_code'] = own;
    } else if (codes.length >= 2) {
      var c = consensus(codes)!;
      // The nowcast says dry right now: show the cloud level instead of rain.
      if (!wet && severity(c) >= 4 && severity(c) < 7) c = 3;
      out['weather_code'] = c;
    }
    return out;
  }
}
