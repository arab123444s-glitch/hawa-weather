import 'dart:math' show log;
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
