/// Data models for Hawa weather app.
class Place {
  final String name;
  final String region;
  final String country;
  final double lat;
  final double lon;

  const Place({
    required this.name,
    this.region = '',
    this.country = '',
    required this.lat,
    required this.lon,
  });

  String get subtitle =>
      [region, country].where((s) => s.isNotEmpty).join('، ');

  factory Place.fromGeo(Map<String, dynamic> j) => Place(
        name: j['name'] ?? '',
        region: j['admin1'] ?? '',
        country: j['country'] ?? '',
        lat: (j['latitude'] as num).toDouble(),
        lon: (j['longitude'] as num).toDouble(),
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'admin1': region,
        'country': country,
        'latitude': lat,
        'longitude': lon,
      };

  @override
  bool operator ==(Object other) =>
      other is Place &&
      (other.lat - lat).abs() < 0.01 &&
      (other.lon - lon).abs() < 0.01;

  @override
  int get hashCode => Object.hash(lat.toStringAsFixed(2), lon.toStringAsFixed(2));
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
  final int rainChance;
  final double rain;
  final int code;
  final double wind;
  final double uv;
  final double visibility;
  HourPoint(this.time, this.temp, this.rainChance, this.rain, this.code,
      this.wind, this.uv, this.visibility);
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
  DayPoint(this.date, this.code, this.max, this.min, this.rainSum,
      this.rainChance, this.sunrise, this.sunset, this.uvMax, this.windMax);
}

class AirQuality {
  final int aqi;
  final double pm25;
  final double pm10;
  final double dust;
  AirQuality(this.aqi, this.pm25, this.pm10, this.dust);

  factory AirQuality.fromJson(Map<String, dynamic> j) {
    final c = j['current'] as Map<String, dynamic>? ?? {};
    return AirQuality(_i(c['us_aqi']), _d(c['pm2_5']), _d(c['pm10']),
        _d(c['dust']));
  }
}

class Forecast {
  final Place place;
  final CurrentWeather current;
  final List<double> nowcast; // 15-minute precipitation, next 2h (8 values)
  final DateTime nowcastStart;
  final List<HourPoint> hours; // next 24h
  final List<DayPoint> days;
  final AirQuality? air;
  final DateTime fetchedAt;

  Forecast({
    required this.place,
    required this.current,
    required this.nowcast,
    required this.nowcastStart,
    required this.hours,
    required this.days,
    required this.air,
    required this.fetchedAt,
  });

  factory Forecast.fromJson(Place place, Map<String, dynamic> j, AirQuality? air) {
    final current = CurrentWeather.fromJson(j['current']);
    final nowLocal = DateTime.parse(j['current']['time']);

    // Minutely (15 min) nowcast
    final m = j['minutely_15'] as Map<String, dynamic>? ?? {};
    final mTimes = (m['time'] as List? ?? []).map((e) => DateTime.parse(e)).toList();
    final mVals = (m['precipitation'] as List? ?? []).map(_d).toList();
    int mStart = mTimes.indexWhere((t) => !t.isBefore(nowLocal.subtract(const Duration(minutes: 14))));
    if (mStart < 0) mStart = 0;
    final nowcast = <double>[];
    for (int k = mStart; k < mStart + 8 && k < mVals.length; k++) {
      nowcast.add(mVals[k]);
    }

    // Hourly
    final h = j['hourly'] as Map<String, dynamic>;
    final hTimes = (h['time'] as List).map((e) => DateTime.parse(e)).toList();
    int hStart = hTimes.indexWhere((t) => !t.isBefore(DateTime(nowLocal.year, nowLocal.month, nowLocal.day, nowLocal.hour)));
    if (hStart < 0) hStart = 0;
    final hours = <HourPoint>[];
    for (int k = hStart; k < hStart + 24 && k < hTimes.length; k++) {
      hours.add(HourPoint(
        hTimes[k],
        _d(h['temperature_2m'][k]),
        _i(h['precipitation_probability'][k]),
        _d(h['precipitation'][k]),
        _i(h['weather_code'][k]),
        _d(h['wind_speed_10m'][k]),
        _d(h['uv_index'][k]),
        _d(h['visibility'][k]),
      ));
    }

    // Daily
    final d = j['daily'] as Map<String, dynamic>;
    final days = <DayPoint>[];
    for (int k = 0; k < (d['time'] as List).length; k++) {
      days.add(DayPoint(
        DateTime.parse(d['time'][k]),
        _i(d['weather_code'][k]),
        _d(d['temperature_2m_max'][k]),
        _d(d['temperature_2m_min'][k]),
        _d(d['precipitation_sum'][k]),
        _i(d['precipitation_probability_max'][k]),
        DateTime.parse(d['sunrise'][k]),
        DateTime.parse(d['sunset'][k]),
        _d(d['uv_index_max'][k]),
        _d(d['wind_speed_10m_max'][k]),
      ));
    }

    return Forecast(
      place: place,
      current: current,
      nowcast: nowcast,
      nowcastStart: mStart < mTimes.length ? mTimes[mStart] : nowLocal,
      hours: hours,
      days: days,
      air: air,
      fetchedAt: DateTime.now(),
    );
  }
}

double _d(dynamic v) => v == null ? 0 : (v as num).toDouble();
int _i(dynamic v) => v == null ? 0 : (v as num).round();
