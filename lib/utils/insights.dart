import 'dart:math' show log, max, min;
import 'package:flutter/material.dart';
import '../models/weather.dart';
import 'astro.dart';
import 'strings.dart';
import 'units.dart';
import 'wmo.dart';

class Alert {
  final String text;
  final IconData icon;
  Alert(this.text, this.icon);
}

enum Rating { good, fair, bad }

class Activity {
  final String title;
  final IconData icon;
  final Rating rating;
  final String reason;
  Activity(this.title, this.icon, this.rating, this.reason);
}

/// Client-side "smart" layer: plain-language summary, alerts, advice — in every language.
class Insights {
  static HourPoint? _firstWet(Forecast f) {
    for (final h in f.next24) {
      if (h.rainChance >= 50 || h.rain >= 0.5) return h;
    }
    return null;
  }

  static String summary(Forecast f) {
    final today = f.days.first;
    final parts = <String>[];
    parts.add(S.f('sumToday', {'c': Wmo.text(today.code), 't': Units.temp(today.max)}));

    final wet = _firstWet(f);
    if (wet != null) {
      final isSnow = Wmo.sky(wet.code) == Sky.snow;
      parts.add(S.f(isSnow ? 'sumSnow' : 'sumRain', {'p': Units.pct(wet.rainChance), 'h': Units.hour(wet.time)}));
    } else {
      parts.add(S.t('sumDry'));
    }
    final adv = advice(f);
    if (adv.isNotEmpty) parts.add(S.f('advice', {'a': adv.join(S.t('listSep'))}));
    return parts.join(' ');
  }

  /// "Today in one line": short, plain words from the data (no AI), e.g.
  /// "Rain from 3 PM, take an umbrella, cold tonight, 2°". At most 3 parts.
  static String dayLine(Forecast f) {
    final hs = f.hours.take(14).toList();
    if (hs.isEmpty) return '';
    final c = f.current;
    final now = f.localNow;
    final today = f.days.first;
    bool wet(HourPoint h) => h.rain >= 0.2 || (h.rainChance >= 50 && Wmo.intensity(h.code) > 0);
    bool snowy(int code) => Wmo.sky(code) == Sky.snow;
    final rainingNow = (c.precipitation >= 0.1 && Wmo.intensity(c.code) > 0) ||
        (f.nowcast.isNotEmpty && f.nowcast.first >= 0.1 && Wmo.intensity(c.code) > 0);
    final parts = <String>[];
    var wetAhead = rainingNow;

    final storm = hs.indexWhere((h) => Wmo.isThunder(h.code) && h.rainChance >= 40);
    if (storm >= 0) {
      parts.add(S.f('sStormFrom', {'h': Units.hour(hs[storm].time)}));
      wetAhead = true;
    } else if (rainingNow) {
      final snow = snowy(c.code);
      var line = S.t(snow ? 'sSnowNow' : 'sRainNow');
      int dry = -1;
      for (int i = 1; i + 1 < hs.length; i++) {
        if (!wet(hs[i]) && !wet(hs[i + 1])) {
          dry = i;
          break;
        }
      }
      if (dry > 0) line = '$line${S.t('listSep')}${S.f('sStops', {'h': Units.hour(hs[dry].time)})}';
      parts.add(line);
    } else {
      final first = hs.indexWhere(wet);
      if (first >= 0) {
        parts.add(S.f(snowy(hs[first].code) ? 'sSnowFrom' : 'sRainFrom', {'h': Units.hour(hs[first].time)}));
        wetAhead = true;
      } else {
        final daytime = now.isBefore(today.sunset.subtract(const Duration(hours: 1))) && now.isAfter(today.sunrise);
        final sky = Wmo.sky(daytime ? today.code : c.code);
        if (Wmo.sky(c.code) == Sky.fog) {
          parts.add(S.t('sFog'));
        } else if (!daytime) {
          parts.add(sky == Sky.clear || sky == Sky.partly ? S.t('sClearNight') : Wmo.text(c.code));
        } else {
          final key = switch (sky) { Sky.clear => 'sSunny', Sky.partly => 'sPartly', _ => 'sCloudy' };
          parts.add(S.f(key, {'t': Units.temp(today.max)}));
        }
      }
    }

    if (wetAhead) {
      parts.add(S.t('sUmbrella'));
    } else if (today.max >= 35 && now.hour < 17) {
      parts.add(S.f('sHot', {'t': Units.temp(today.max)}));
    }
    final windMax = hs.take(12).fold<double>(0, (a, h) => max(a, max(h.wind, h.gust * .7)));
    if (parts.length < 3 && windMax >= 35) parts.add(S.f('sWindy', {'v': Units.wind(windMax)}));

    // Tonight: the lowest temperature between 8 PM and 7 AM in the next day.
    final night = f.hours.take(30).where((h) => h.time.hour >= 20 || h.time.hour < 7).toList();
    if (parts.length < 3 && night.isNotEmpty) {
      final lo = night.map((h) => h.temp).reduce(min);
      if (lo <= 0) {
        parts.add(S.f('sFreezeNight', {'t': Units.temp(lo)}));
      } else if (lo <= 5) {
        parts.add(S.f('sColdNight', {'t': Units.temp(lo)}));
      }
    }
    if (parts.length < 3 && !wetAhead && c.feelsLike <= 5 && !parts.any((p) => p.contains(S.t('sWarm')))) {
      parts.add(S.t('sWarm'));
    }
    return parts.take(3).join(S.t('listSep'));
  }

  /// Weather code that matches the day line (for its icon).
  static int dayLineCode(Forecast f) {
    final hs = f.hours.take(14);
    for (final h in hs) {
      if (Wmo.isThunder(h.code) && h.rainChance >= 40) return h.code;
    }
    if (Wmo.intensity(f.current.code) > 0 && f.current.precipitation >= 0.1) return f.current.code;
    for (final h in hs) {
      if (h.rain >= 0.2 || (h.rainChance >= 50 && Wmo.intensity(h.code) > 0)) return h.code;
    }
    return f.current.code;
  }

  /// One short line for the bottom "insight" strip.
  static String headline(Forecast f) {
    final n = nowcastText(f);
    final wetSoon = f.nowcast.any((v) => v >= 0.1);
    if (wetSoon && n.isNotEmpty) return n;
    final wet = _firstWet(f);
    final adv = advice(f);
    final first = wet != null
        ? S.f(Wmo.sky(wet.code) == Sky.snow ? 'sumSnow' : 'sumRain',
            {'p': Units.pct(wet.rainChance), 'h': Units.hour(wet.time)})
        : S.t('sumDry');
    return adv.isEmpty ? first : '$first ${S.f('advice', {'a': adv.first})}';
  }

  static List<String> advice(Forecast f) {
    final today = f.days.first;
    final c = f.current;
    final out = <String>[];
    if (_firstWet(f) != null) out.add(S.t('advUmbrella'));
    if (c.feelsLike <= 5) out.add(S.t('advWarm'));
    if (today.uvMax >= 6) out.add(S.t('advSun'));
    if ((f.air?.aqi ?? 0) > 100) out.add(S.t('advMask'));
    if (today.min <= 0 && (Wmo.sky(today.code) == Sky.snow || today.rainSum > 0)) out.add(S.t('advIcy'));
    return out;
  }

  static String nowcastText(Forecast f) {
    final n = f.nowcast;
    if (n.isEmpty) return '';
    final rainingNow = n.first >= 0.1;
    final firstWet = n.indexWhere((v) => v >= 0.1);
    if (rainingNow) {
      final dry = n.indexWhere((v) => v < 0.1);
      if (dry < 0) return S.t('ncContinue');
      return S.f('ncStop', {'m': Units.num0(dry * 15)});
    }
    if (firstWet < 0) return S.t('ncNone');
    return S.f('ncStart', {'m': Units.num0(firstWet * 15)});
  }

  static List<Alert> alerts(Forecast f) {
    final out = <Alert>[];
    final next = f.days.take(3).toList();
    final gust = [f.current.windGusts, ...next.map((d) => d.windMax)].reduce((a, b) => a > b ? a : b);
    if (gust >= 60) out.add(Alert(S.f('alWind', {'v': Units.wind(gust)}), Icons.air));
    for (final d in next) {
      final day = dayName(d.date, f);
      if (d.rainSum >= 20) out.add(Alert(S.f('alFlood', {'d': day, 'v': Units.mm(d.rainSum)}), Icons.flood));
      if (d.max >= 40) out.add(Alert(S.f('alHeat', {'d': day, 'v': Units.temp(d.max)}), Icons.local_fire_department));
      if (d.min <= -10) out.add(Alert(S.f('alCold', {'d': day, 'v': Units.temp(d.min)}), Icons.severe_cold));
      if (Wmo.isThunder(d.code)) out.add(Alert(S.f('alThunder', {'d': day}), Icons.thunderstorm));
      if (Wmo.isHeavySnow(d.code)) out.add(Alert(S.f('alSnow', {'d': day}), Icons.ac_unit));
      if (Wmo.isFreezing(d.code)) out.add(Alert(S.f('alFreeze', {'d': day}), Icons.warning_amber));
    }
    if ((f.air?.aqi ?? 0) > 150) out.add(Alert(S.f('alAir', {'v': Units.num0(f.air!.aqi)}), Icons.masks));
    return out;
  }

  static List<Activity> activities(Forecast f) {
    final d = f.days.first;
    final c = f.current;
    final rainSoon = f.hours.take(6).any((h) => h.rainChance >= 50);

    Rating farm;
    String farmWhy;
    if (rainSoon || c.windSpeed > 20) {
      farm = Rating.bad;
      farmWhy = S.t(rainSoon ? 'farmRain' : 'farmWind');
    } else if (d.max > 35 || d.min < 0) {
      farm = Rating.fair;
      farmWhy = S.t(d.max > 35 ? 'farmHeat' : 'farmFrost');
    } else {
      farm = Rating.good;
      farmWhy = S.t('farmGood');
    }

    Rating trav;
    String travWhy;
    final vis = f.hours.isNotEmpty ? f.hours.first.visibility : 10000.0;
    final snowy = Wmo.sky(d.code) == Sky.snow || Wmo.isFreezing(d.code);
    if (snowy || vis < 1000 || Wmo.isThunder(d.code)) {
      trav = Rating.bad;
      travWhy = S.t(snowy ? 'travSnow' : 'travVis');
    } else if (d.rainChance >= 50 || c.windGusts > 50) {
      trav = Rating.fair;
      travWhy = S.t('travWet');
    } else {
      trav = Rating.good;
      travWhy = S.t('travGood');
    }

    Rating out;
    String outWhy;
    if (rainSoon || c.feelsLike < -5 || c.feelsLike > 38 || (f.air?.aqi ?? 0) > 150) {
      out = Rating.bad;
      outWhy = S.t('outBad');
    } else if (c.feelsLike < 5 || c.feelsLike > 32 || d.uvMax >= 8) {
      out = Rating.fair;
      outWhy = S.t(c.feelsLike < 5 ? 'outCold' : 'outHot');
    } else {
      out = Rating.good;
      outWhy = S.t('outGood');
    }

    return [
      Activity(S.t('farming'), Icons.agriculture, farm, farmWhy),
      Activity(S.t('travel'), Icons.directions_car, trav, travWhy),
      Activity(S.t('outdoor'), Icons.directions_run, out, outWhy),
    ];
  }

  static String aqiLabel(int aqi) => S.t('aqi${aqiLevel(aqi)}');
  static int aqiLevel(int aqi) => aqi <= 50
      ? 0
      : aqi <= 100
          ? 1
          : aqi <= 150
              ? 2
              : aqi <= 200
                  ? 3
                  : aqi <= 300
                      ? 4
                      : 5;

  static Color aqiColor(int aqi) => const [
        Color(0xFF4CAF50),
        Color(0xFFFFD54F),
        Color(0xFFFF9800),
        Color(0xFFF44336),
        Color(0xFF9C27B0),
        Color(0xFF7E0023),
      ][aqiLevel(aqi)];

  static String uvLabel(double uv) => S.t(uv < 3
      ? 'uv0'
      : uv < 6
          ? 'uv1'
          : uv < 8
              ? 'uv2'
              : uv < 11
                  ? 'uv3'
                  : 'uv4');

  static String windDir(int deg) => S.direction(((deg % 360) / 45).round() % 8);

  static String dayName(DateTime d, Forecast f) {
    final t = f.localNow;
    final today = DateTime(t.year, t.month, t.day);
    final day = DateTime(d.year, d.month, d.day);
    final diff = day.difference(today).inDays;
    if (diff == 0) return S.t('today');
    if (diff == 1) return S.t('tomorrow');
    return S.weekday(d);
  }

  // ---- plain-language explanations (feels-like, comfort, trends, sun & moon) ----

  /// Why it feels different from the thermometer.
  static String feelsReason(Forecast f) {
    final c = f.current;
    final d = c.feelsLike - c.temp;
    if (d <= -2 && c.windSpeed >= 10) return S.t('feelsWind');
    if (d >= 2 && c.humidity >= 40) return S.t('feelsHumid');
    if (d <= -2) return S.t('feelsWind');
    if (d >= 2) return S.t('feelsHumid');
    return S.t('feelsSame');
  }

  /// Dew point now (°C): from the forecast when known, else computed.
  static double dewPoint(Forecast f) {
    final h = f.hours.isNotEmpty ? f.hours.first : null;
    if (h != null && (h.dew != 0 || h.pressure != 0)) return h.dew;
    final t = f.current.temp;
    final rh = f.current.humidity.clamp(1, 100).toDouble();
    const a = 17.27, b = 237.7;
    final g = a * t / (b + t) + log(rh / 100);
    return b * g / (a - g);
  }

  /// How the air feels, from the dew point.
  static String comfort(Forecast f) {
    final dp = dewPoint(f);
    if (dp < 5) return S.t('comfDry');
    if (dp < 13) return S.t('comfOk');
    if (dp < 17) return S.t('comfSticky');
    if (dp < 21) return S.t('comfMuggy');
    return S.t('comfOppressive');
  }

  /// Pressure over the next three hours: rising, falling or steady.
  static String? pressureTrend(Forecast f) {
    final hs = f.hours;
    if (hs.length < 4 || hs[0].pressure == 0 || hs[3].pressure == 0) return null;
    final d = hs[3].pressure - hs[0].pressure;
    if (d >= 1) return S.t('pressRising');
    if (d <= -1) return S.t('pressFalling');
    return S.t('pressSteady');
  }

  /// "Daylight left: 3 h 20 min" or "The sun has set".
  static String daylightLeft(Forecast f) {
    final d = f.days.first;
    final now = f.localNow;
    if (now.isAfter(d.sunset)) return S.t('sunDown');
    final from = now.isBefore(d.sunrise) ? d.sunrise : now;
    final left = d.sunset.difference(from);
    return S.f('daylightLeft', {
      'v': S.f('daylightVal', {'h': Units.num0(left.inHours), 'm': Units.num0(left.inMinutes % 60)})
    });
  }

  static int moonPhase() => Astro.moonPhase(DateTime.now().toUtc());
  static double moonLit() => Astro.moonLit(DateTime.now().toUtc());
  static String moonName() => S.t('moon${moonPhase()}');
}
