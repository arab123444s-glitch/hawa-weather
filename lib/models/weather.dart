import '../utils/strings.dart';

/// Data models for Hawa weather app.
class Place {
  final String name;
  final String region;
  final String country;
  final double lat;
  final double lon;

  /// Added from the device location ("My location").
  final bool gps;

  const Place({
    required this.name,
    this.region = '',
    this.country = '',
    required this.lat,
    required this.lon,
    this.gps = false,
  });

  /// Name shown in the UI (GPS places without a resolved name follow the language).
  String get display => name.isEmpty ? S.t('myLocation') : name;

  String get subtitle => [region, country].where((s) => s.isNotEmpty).join(S.t('listSep'));

  /// Stable key for caches.
  String get key => '${lat.toStringAsFixed(2)},${lon.toStringAsFixed(2)}';

  factory Place.fromGeo(Map<String, dynamic> j) => Place(
        name: (j['name'] ?? '').toString(),
        region: (j['admin1'] ?? '').toString(),
        country: (j['country'] ?? '').toString(),
        lat: _d(j['latitude']),
        lon: _d(j['longitude']),
        gps: j['gps'] == true,
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'admin1': region,
        'country': country,
        'latitude': lat,
        'longitude': lon,
        if (gps) 'gps': true,
      };

  @override
  bool operator ==(Object other) =>
      other is Place && (other.lat - lat).abs() < 0.01 && (other.lon - lon).abs() < 0.01;

  @override
  int get hashCode => key.hashCode;
}

class CurrentWeather {
  final double temp;
  final double feelsLike;
  final int humidity;
  final bool isDay;
  final double precipitation;
  final int code;
  final int cloudCover;
  final double pressure;
  final double windSpeed;
  final int windDir;
  final double windGusts;

  const CurrentWeather({
    required this.temp,
    required this.feelsLike,
    required this.humidity,
    required this.isDay,
    required this.precipitation,
    required this.code,
    required this.cloudCover,
    required this.pressure,
    required this.windSpeed,
    required this.windDir,
    required this.windGusts,
  });

  CurrentWeather.fromJson(Map<String, dynamic> j)
      : temp = _d(j['temperature_2m']),
        feelsLike = _d(j['apparent_temperature']),
        humidity = _i(j['relative_humidity_2m']),
        isDay = _i(j['is_day']) == 1,
        precipitation = _d(j['precipitation']),
        code = _i(j['weather_code']),
        cloudCover = _i(j['cloud_cover']),
        pressure = _d(j['pressure_msl']),
        windSpeed = _d(j['wind_speed_10m']),
        windDir = _i(j['wind_direction_10m']),
        windGusts = _d(j['wind_gusts_10m']);
}

class HourPoint {
  final DateTime time;
  final double temp;
  final double feels;
  final int rainChance;
  final double rain;
  final int code;
  final double wind;
  final int windDir;
  final double uv;
  final double visibility;
  final int cloud;
  final int humidity;
  final bool isDay;

  /// Sea-level pressure (hPa), dew point (°C) and gusts (km/h); 0 when unknown.
  final double pressure;
  final double dew;
  final double gust;
  const HourPoint({
    required this.time,
    required this.temp,
    required this.feels,
    required this.rainChance,
    required this.rain,
    required this.code,
    required this.wind,
    required this.windDir,
    required this.uv,
    required this.visibility,
    required this.cloud,
    required this.humidity,
    required this.isDay,
    this.pressure = 0,
    this.dew = 0,
    this.gust = 0,
  });
}

class DayPoint {
  final DateTime date;
  final int code;
  final double max;
  final double min;
  final double rainSum;
  final int rainChance;
  final DateTime sunrise;
  final DateTime sunset;
  final double uvMax;
  final double windMax;
  DayPoint(this.date, this.code, this.max, this.min, this.rainSum, this.rainChance, this.sunrise,
      this.sunset, this.uvMax, this.windMax);

  Duration get daylight => sunset.isAfter(sunrise) ? sunset.difference(sunrise) : Duration.zero;
}

class AirQuality {
  final int aqi;
  final double pm25;
  final double pm10;
  final double dust;
  AirQuality(this.aqi, this.pm25, this.pm10, this.dust);

  factory AirQuality.fromJson(Map<String, dynamic> j) {
    final c = j['current'] as Map<String, dynamic>? ?? {};
    return AirQuality(_i(c['us_aqi']), _d(c['pm2_5']), _d(c['pm10']), _d(c['dust']));
  }
}

class Forecast {
  final Place place;
  final CurrentWeather current;
  final List<double> nowcast; // 15-minute precipitation, next 2h (8 values)
  final DateTime nowcastStart;
  final List<HourPoint> hours; // from the current hour to the end of the range (≈10 days)
  final List<DayPoint> days;
  final AirQuality? air;
  final DateTime fetchedAt;
  final Duration utcOffset;

  /// Raw API responses, kept so the forecast can be cached and re-sliced later.
  final Map<String, dynamic> raw;
  final Map<String, dynamic>? rawAir;

  /// 'om' = Open-Meteo (main source), 'met' = MET Norway (backup source).
  final String source;

  /// Rain chances were estimated from amounts (MET gives no probability here).
  final bool estimated;

  /// "Current" was worked out from the saved hourly / 15-minute forecast for the
  /// time now, because the last download is older than [liveFor].
  final bool derived;

  /// Downloaded data counts as "live" for this long; after that the app shows
  /// the forecast for the current time instead of the old "current" values.
  static const liveFor = Duration(minutes: 30);

  /// Weather models blended into this forecast (empty = one model).
  final List<String> models;

  Forecast({
    required this.place,
    required this.current,
    required this.nowcast,
    required this.nowcastStart,
    required this.hours,
    required this.days,
    required this.air,
    required this.fetchedAt,
    required this.utcOffset,
    required this.raw,
    required this.rawAir,
    this.source = 'om',
    this.estimated = false,
    this.derived = false,
    this.models = const [],
  });

  /// How old the downloaded data is.
  Duration get age => DateTime.now().difference(fetchedAt);

  /// The same forecast re-cut for the time now (hours from now on, current
  /// derived from the forecast when the download is old). Cheap; call every minute.
  Forecast resliced() {
    try {
      return Forecast.fromJson(place, raw, rawAir, fetchedAt: fetchedAt);
    } catch (_) {
      return this;
    }
  }

  /// "Now" at the place (naive local wall-clock time).
  DateTime get localNow {
    final u = DateTime.now().toUtc().add(utcOffset);
    return DateTime(u.year, u.month, u.day, u.hour, u.minute);
  }

  List<HourPoint> get next24 => hours.take(24).toList();

  DayPoint? dayFor(DateTime t) {
    for (final d in days) {
      if (d.date.year == t.year && d.date.month == t.month && d.date.day == t.day) return d;
    }
    return null;
  }

  /// Whether the cached copy is too old to show as "current".
  bool get stale => DateTime.now().difference(fetchedAt) > const Duration(hours: 3);

  /// Parses an Open-Meteo forecast response. Throws FormatException if unusable.
  factory Forecast.fromJson(Place place, Map<String, dynamic> j, Map<String, dynamic>? airJson,
      {DateTime? fetchedAt}) {
    final cur = j['current'];
    final h = j['hourly'];
    final d = j['daily'];
    if (cur is! Map<String, dynamic> || h is! Map<String, dynamic> || d is! Map<String, dynamic>) {
      throw const FormatException('incomplete forecast');
    }
    final offset = Duration(seconds: _i(j['utc_offset_seconds']));
    final u = DateTime.now().toUtc().add(offset);
    final nowLocal = DateTime(u.year, u.month, u.day, u.hour, u.minute);
    final fetched = fetchedAt ?? DateTime.now();
    final derived = DateTime.now().difference(fetched) > Forecast.liveFor;
    var current = CurrentWeather.fromJson(cur);

    // Minutely (15 min) nowcast
    final m = j['minutely_15'] as Map<String, dynamic>? ?? const {};
    final mTimes = _times(m['time']);
    final mVals = _list(m['precipitation']);
    int mStart = mTimes.indexWhere((t) => !t.isBefore(nowLocal.subtract(const Duration(minutes: 14))));
    if (mStart < 0) mStart = mTimes.length;
    final nowcast = <double>[];
    for (int k = mStart; k < mStart + 8 && k < mVals.length; k++) {
      nowcast.add(_d(mVals[k]));
    }

    // Hourly — everything from the current hour on.
    final hTimes = _times(h['time']);
    final hourStart = DateTime(nowLocal.year, nowLocal.month, nowLocal.day, nowLocal.hour);
    int hStart = hTimes.indexWhere((t) => !t.isBefore(hourStart));
    if (hStart < 0) hStart = hTimes.length;
    final temp = _list(h['temperature_2m']);
    final feels = _list(h['apparent_temperature']);
    final pp = _list(h['precipitation_probability']);
    final pr = _list(h['precipitation']);
    final wc = _list(h['weather_code']);
    final ws = _list(h['wind_speed_10m']);
    final wd = _list(h['wind_direction_10m']);
    final uv = _list(h['uv_index']);
    final vis = _list(h['visibility']);
    final cc = _list(h['cloud_cover']);
    final rh = _list(h['relative_humidity_2m']);
    final day = _list(h['is_day']);
    final pres = _list(h['pressure_msl']);
    final dew = _list(h['dew_point_2m']);
    final gust = _list(h['wind_gusts_10m']);
    dynamic at(List l, int k) => k < l.length ? l[k] : null;
    final hours = <HourPoint>[];
    for (int k = hStart; k < hTimes.length; k++) {
      if (at(temp, k) == null) continue;
      final t = _d(at(temp, k));
      hours.add(HourPoint(
        time: hTimes[k],
        temp: t,
        feels: at(feels, k) == null ? t : _d(at(feels, k)),
        rainChance: _i(at(pp, k)),
        rain: _d(at(pr, k)),
        code: _i(at(wc, k)),
        wind: _d(at(ws, k)),
        windDir: _i(at(wd, k)),
        uv: _d(at(uv, k)),
        visibility: at(vis, k) == null ? 10000 : _d(at(vis, k)),
        cloud: _i(at(cc, k)),
        humidity: _i(at(rh, k)),
        isDay: at(day, k) == null ? (hTimes[k].hour >= 6 && hTimes[k].hour < 18) : _i(at(day, k)) == 1,
        pressure: _d(at(pres, k)),
        dew: _d(at(dew, k)),
        gust: _d(at(gust, k)),
      ));
    }

    // Daily — from today on.
    final dTimes = _times(d['time']);
    final today = DateTime(nowLocal.year, nowLocal.month, nowLocal.day);
    final days = <DayPoint>[];
    final dCode = _list(d['weather_code']);
    final dMax = _list(d['temperature_2m_max']);
    final dMin = _list(d['temperature_2m_min']);
    final dSum = _list(d['precipitation_sum']);
    final dPp = _list(d['precipitation_probability_max']);
    final dRise = _list(d['sunrise']);
    final dSet = _list(d['sunset']);
    final dUv = _list(d['uv_index_max']);
    final dWind = _list(d['wind_speed_10m_max']);
    for (int k = 0; k < dTimes.length; k++) {
      final date = dTimes[k];
      if (date.isBefore(today)) continue;
      if (at(dMax, k) == null || at(dMin, k) == null) continue;
      DateTime parseOr(dynamic v, int hour) =>
          DateTime.tryParse('${v ?? ''}') ?? DateTime(date.year, date.month, date.day, hour);
      days.add(DayPoint(
        date,
        _i(at(dCode, k)),
        _d(at(dMax, k)),
        _d(at(dMin, k)),
        _d(at(dSum, k)),
        _i(at(dPp, k)),
        parseOr(at(dRise, k), 6),
        parseOr(at(dSet, k), 18),
        _d(at(dUv, k)),
        _d(at(dWind, k)),
      ));
    }
    if (hours.isEmpty || days.isEmpty) throw const FormatException('forecast out of range');

    if (derived) {
      current = _deriveCurrent(nowLocal, hTimes, h, mTimes, m, days.first) ?? current;
    }

    AirQuality? air;
    if (airJson != null) {
      try {
        air = AirQuality.fromJson(airJson);
      } catch (_) {}
    }

    return Forecast(
      place: place,
      current: current,
      nowcast: nowcast,
      nowcastStart: mStart < mTimes.length ? mTimes[mStart] : nowLocal,
      hours: hours,
      days: days,
      air: air,
      fetchedAt: fetched,
      utcOffset: offset,
      raw: j,
      rawAir: airJson,
      source: j['hawa_source'] == 'met' ? 'met' : 'om',
      estimated: j['hawa_est'] == true,
      derived: derived,
      models: _list(j['hawa_models']).map((e) => '$e').toList(),
    );
  }

  /// Current conditions for [now] from the saved forecast: hourly values
  /// interpolated between the two surrounding hours, and the 15-minute step
  /// (rain amount, temperature, weather code) where it exists.
  static CurrentWeather? _deriveCurrent(DateTime now, List<DateTime> hTimes, Map<String, dynamic> h,
      List<DateTime> mTimes, Map<String, dynamic> m, DayPoint today) {
    if (hTimes.isEmpty) return null;
    var k = -1;
    for (int i = 0; i < hTimes.length; i++) {
      if (!hTimes[i].isAfter(now)) k = i;
    }
    if (k < 0) return null;
    final frac = k + 1 < hTimes.length ? (now.difference(hTimes[k]).inMinutes / 60).clamp(0.0, 1.0) : 0.0;
    double? lerp(String key) {
      final l = _list(h[key]);
      final a = k < l.length && l[k] is num ? (l[k] as num).toDouble() : null;
      final b = k + 1 < l.length && l[k + 1] is num ? (l[k + 1] as num).toDouble() : null;
      if (a == null) return b;
      if (b == null) return a;
      return a + (b - a) * frac;
    }

    int? nearestInt(String key) {
      final l = _list(h[key]);
      final i = frac > 0.5 && k + 1 < l.length ? k + 1 : k;
      return i < l.length && l[i] is num ? (l[i] as num).round() : null;
    }

    final temp = lerp('temperature_2m');
    if (temp == null) return null;
    var code = nearestInt('weather_code') ?? 3;
    var rain = (lerp('precipitation') ?? 0) / 4; // hourly mm → per 15 minutes
    final t = temp;

    // The 15-minute step that contains "now".
    var q = -1;
    for (int i = 0; i < mTimes.length; i++) {
      if (!mTimes[i].isAfter(now)) q = i;
    }
    if (q >= 0 && now.difference(mTimes[q]).inMinutes < 15) {
      final mp = _list(m['precipitation']);
      final mc = _list(m['weather_code']);
      if (q < mp.length && mp[q] is num) rain = (mp[q] as num).toDouble();
      // (15-minute temperature is single-model; keep the blended hourly value so
      // the big number and the hourly chart agree.)
      if (q < mc.length && mc[q] is num) code = (mc[q] as num).round();
    }
    // Rain/snow code but nothing falling in this step: show the clouds instead.
    final precipCode = (code >= 51 && code <= 69) || (code >= 71 && code <= 86);
    if (precipCode && rain < 0.05) code = 3;
    if (!precipCode && code < 95 && rain >= 0.2) code = t <= 0.5 ? 71 : 61;

    final isDay = now.isAfter(today.sunrise) && now.isBefore(today.sunset);
    final feels = lerp('apparent_temperature');
    return CurrentWeather(
      temp: t,
      feelsLike: feels == null ? t : feels + (t - temp),
      humidity: (lerp('relative_humidity_2m') ?? 50).round(),
      isDay: isDay,
      precipitation: rain,
      code: code,
      cloudCover: (lerp('cloud_cover') ?? 50).round(),
      pressure: lerp('pressure_msl') ?? 0,
      windSpeed: lerp('wind_speed_10m') ?? 0,
      windDir: nearestInt('wind_direction_10m') ?? 0,
      windGusts: lerp('wind_gusts_10m') ?? 0,
    );
  }
}

List _list(dynamic v) => v is List ? v : const [];
List<DateTime> _times(dynamic v) =>
    _list(v).map((e) => DateTime.tryParse('$e') ?? DateTime(1970)).toList();
double _d(dynamic v) => v is num ? v.toDouble() : (double.tryParse('${v ?? ''}') ?? 0);
int _i(dynamic v) => v is num ? v.round() : (int.tryParse('${v ?? ''}') ?? 0);
