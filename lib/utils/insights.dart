import 'package:flutter/material.dart';
import '../models/weather.dart';
import 'strings.dart';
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

/// Client-side "smart" layer: plain-language summary, alerts, advice.
class Insights {
  static bool get _ps => !S.en;

  static String summary(Forecast f) {
    final today = f.days.first;
    final c = f.current;
    final parts = <String>[];

    // Main condition today
    parts.add(_ps
        ? 'نن به ${Wmo.text(today.code)} وي، تر ${today.max.round()}° پورې.'
        : 'Today: ${Wmo.text(today.code).toLowerCase()}, up to ${today.max.round()}°.');

    // When does rain start in next 24 h
    final rainHour = f.hours.firstWhere(
      (h) => h.rainChance >= 50 || h.rain >= 0.5,
      orElse: () => HourPoint(DateTime(0), 0, 0, 0, 0, 0, 0, 0),
    );
    if (rainHour.time.year != 0) {
      final hh = rainHour.time.hour.toString().padLeft(2, '0');
      final isSnow = Wmo.sky(rainHour.code) == Sky.snow;
      parts.add(_ps
          ? 'شاوخوا $hh:00 بجې د ${isSnow ? 'واورې' : 'باران'} ${rainHour.rainChance}٪ چانس شته.'
          : '${rainHour.rainChance}% chance of ${isSnow ? 'snow' : 'rain'} around $hh:00.');
    } else {
      parts.add(_ps ? 'په راتلونکو ۲۴ ساعتونو کې ورښت نشته.' : 'No precipitation in the next 24 hours.');
    }

    // Advice
    final advice = <String>[];
    if (rainHour.time.year != 0) advice.add(_ps ? 'چتري واخلئ' : 'take an umbrella');
    if (c.feelsLike <= 5) advice.add(_ps ? 'ګرمې جامې واغوندئ' : 'wear warm clothes');
    if (today.uvMax >= 6) advice.add(_ps ? 'د لمر کریم وکاروئ' : 'use sunscreen');
    if ((f.air?.aqi ?? 0) > 100) advice.add(_ps ? 'ماسک واغوندئ' : 'wear a mask');
    if (today.min <= 0 && (Wmo.sky(today.code) == Sky.snow || today.rainSum > 0)) {
      advice.add(_ps ? 'سړکونه ښوییدونکي دي' : 'roads may be icy');
    }
    if (advice.isNotEmpty) {
      parts.add(_ps ? '${advice.join('، ')}.' : '${_cap(advice.join(', '))}.');
    }
    return parts.join(' ');
  }

  static String nowcastText(Forecast f) {
    final n = f.nowcast;
    if (n.isEmpty) return '';
    final rainingNow = n.first >= 0.1;
    final firstWet = n.indexWhere((v) => v >= 0.1);
    if (rainingNow) {
      final dry = n.indexWhere((v) => v < 0.1);
      if (dry < 0) {
        return _ps ? 'ورښت به په راتلونکو ۲ ساعتونو کې دوام ولري' : 'Precipitation continuing for the next 2 hours';
      }
      final m = dry * 15;
      return _ps ? 'ورښت به شاوخوا $m دقیقو کې ودریږي' : 'Precipitation stopping in about $m min';
    }
    if (firstWet < 0) {
      return _ps ? 'په راتلونکو ۲ ساعتونو کې ورښت نشته' : 'No precipitation in the next 2 hours';
    }
    final m = firstWet * 15;
    return _ps ? 'ورښت به شاوخوا $m دقیقو کې پیل شي' : 'Precipitation starting in about $m min';
  }

  static List<Alert> alerts(Forecast f) {
    final out = <Alert>[];
    final next = f.days.take(3).toList();
    final gust = [f.current.windGusts, ...next.map((d) => d.windMax)].reduce((a, b) => a > b ? a : b);
    if (gust >= 60) {
      out.add(Alert(_ps ? 'د سخت باد خبرداری (${gust.round()} km/h)' : 'Strong wind warning (${gust.round()} km/h)', Icons.air));
    }
    for (final d in next) {
      final day = _dayName(d.date, f);
      if (d.rainSum >= 20) {
        out.add(Alert(_ps ? '$day: د سیلاب خطر (${d.rainSum.round()} mm)' : '$day: flood risk (${d.rainSum.round()} mm)', Icons.flood));
      }
      if (d.max >= 40) out.add(Alert(_ps ? '$day: سخته ګرمي (${d.max.round()}°)' : '$day: extreme heat (${d.max.round()}°)', Icons.local_fire_department));
      if (d.min <= -10) out.add(Alert(_ps ? '$day: سخته یخني (${d.min.round()}°)' : '$day: extreme cold (${d.min.round()}°)', Icons.severe_cold));
      if (Wmo.isThunder(d.code)) out.add(Alert(_ps ? '$day: تندر او برېښنا' : '$day: thunderstorms', Icons.thunderstorm));
      if (Wmo.isHeavySnow(d.code)) out.add(Alert(_ps ? '$day: درنه واوره' : '$day: heavy snow', Icons.ac_unit));
      if (Wmo.isFreezing(d.code)) out.add(Alert(_ps ? '$day: کنګل باران، ښوییدونکي سړکونه' : '$day: freezing rain, icy roads', Icons.warning_amber));
    }
    if ((f.air?.aqi ?? 0) > 150) {
      out.add(Alert(_ps ? 'د هوا ناوړه کیفیت (AQI ${f.air!.aqi})' : 'Unhealthy air (AQI ${f.air!.aqi})', Icons.masks));
    }
    return out;
  }

  static List<Activity> activities(Forecast f) {
    final d = f.days.first;
    final c = f.current;
    final rainSoon = f.hours.take(6).any((h) => h.rainChance >= 50);

    // Farming: spraying/irrigation needs calm, dry weather
    Rating farm;
    String farmWhy;
    if (rainSoon || c.windSpeed > 20) {
      farm = Rating.bad;
      farmWhy = _ps ? (rainSoon ? 'ژر باران راځي، سپرې مه کوئ' : 'باد تېز دی، سپرې مه کوئ') : (rainSoon ? 'Rain soon, avoid spraying' : 'Too windy to spray');
    } else if (d.max > 35 || d.min < 0) {
      farm = Rating.fair;
      farmWhy = _ps ? (d.max > 35 ? 'سهار وختي یا ماښام اوبه ورکړئ' : 'یخ وهنه، نازک بوټي پوښئ') : (d.max > 35 ? 'Irrigate early or late' : 'Frost risk, cover crops');
    } else {
      farm = Rating.good;
      farmWhy = _ps ? 'د سپرې او اوبو ورکولو لپاره ښه ورځ' : 'Good day to spray and irrigate';
    }

    // Travel
    Rating trav;
    String travWhy;
    final vis = f.hours.isNotEmpty ? f.hours.first.visibility : 10000;
    final snowy = Wmo.sky(d.code) == Sky.snow || Wmo.isFreezing(d.code);
    if (snowy || vis < 1000 || Wmo.isThunder(d.code)) {
      trav = Rating.bad;
      travWhy = _ps ? (snowy ? 'واوره یا یخ، د کوتل لارې خطرناکې' : 'لید کم دی، احتیاط وکړئ') : (snowy ? 'Snow or ice on roads and passes' : 'Low visibility, drive carefully');
    } else if (d.rainChance >= 50 || c.windGusts > 50) {
      trav = Rating.fair;
      travWhy = _ps ? 'لوند سړکونه یا تېز باد' : 'Wet roads or gusty wind';
    } else {
      trav = Rating.good;
      travWhy = _ps ? 'سړکونه وچ او لید ښه' : 'Dry roads, good visibility';
    }

    // Outdoor
    Rating out;
    String outWhy;
    if (rainSoon || c.feelsLike < -5 || c.feelsLike > 38 || (f.air?.aqi ?? 0) > 150) {
      out = Rating.bad;
      outWhy = _ps ? 'هوا د بهر فعالیت لپاره مناسبه نه ده' : 'Not great for outdoor activity';
    } else if (c.feelsLike < 5 || c.feelsLike > 32 || d.uvMax >= 8) {
      out = Rating.fair;
      outWhy = _ps ? (c.feelsLike < 5 ? 'یخ دی، ګرمې جامې' : 'ګرمي او لمر، اوبه وڅښئ') : (c.feelsLike < 5 ? 'Cold, dress warmly' : 'Hot and sunny, hydrate');
    } else {
      out = Rating.good;
      outWhy = _ps ? 'د ګرځېدو او سپورت لپاره ښه هوا' : 'Great for a walk or sport';
    }

    return [
      Activity(S.t('farming'), Icons.agriculture, farm, farmWhy),
      Activity(S.t('travel'), Icons.directions_car, trav, travWhy),
      Activity(S.t('outdoor'), Icons.directions_run, out, outWhy),
    ];
  }

  static String aqiLabel(int aqi) {
    if (aqi <= 50) return _ps ? 'ښه' : 'Good';
    if (aqi <= 100) return _ps ? 'منځنی' : 'Moderate';
    if (aqi <= 150) return _ps ? 'حساسو خلکو ته ناوړه' : 'Unhealthy for sensitive';
    if (aqi <= 200) return _ps ? 'ناوړه' : 'Unhealthy';
    if (aqi <= 300) return _ps ? 'ډېر ناوړه' : 'Very unhealthy';
    return _ps ? 'خطرناک' : 'Hazardous';
  }

  static Color aqiColor(int aqi) {
    if (aqi <= 50) return const Color(0xFF4CAF50);
    if (aqi <= 100) return const Color(0xFFFFEB3B);
    if (aqi <= 150) return const Color(0xFFFF9800);
    if (aqi <= 200) return const Color(0xFFF44336);
    if (aqi <= 300) return const Color(0xFF9C27B0);
    return const Color(0xFF7E0023);
  }

  static String uvLabel(double uv) {
    if (uv < 3) return _ps ? 'ټیټ' : 'Low';
    if (uv < 6) return _ps ? 'منځنی' : 'Moderate';
    if (uv < 8) return _ps ? 'لوړ' : 'High';
    if (uv < 11) return _ps ? 'ډېر لوړ' : 'Very high';
    return _ps ? 'خطرناک' : 'Extreme';
  }

  static String windDir(int deg) {
    const ps = ['شمال', 'شمال ختیځ', 'ختیځ', 'سویل ختیځ', 'سویل', 'سویل لویدیځ', 'لویدیځ', 'شمال لویدیځ'];
    const en = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
    final i = ((deg % 360) / 45).round() % 8;
    return (_ps ? ps : en)[i];
  }

  static String _dayName(DateTime d, Forecast f) =>
      d.day == f.days.first.date.day ? S.t('today') : S.weekday(d);

  static String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}
