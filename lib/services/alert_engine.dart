import 'dart:convert';
import 'dart:math';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/weather.dart';
import '../utils/strings.dart';
import '../utils/units.dart';
import '../utils/wmo.dart';
import 'storage.dart';

enum AlertType { precip, storm, wind, heat, cold }

class WeatherAlert {
  final AlertType type;
  final String title;
  final String body;

  /// When the event ends (device clock).
  final DateTime end;
  WeatherAlert(this.type, this.title, this.body, this.end);
}

/// Looks at the coming hours and decides which notifications are worth sending:
/// rain/snow starting within ~3 h, thunderstorms and strong wind within 6 h,
/// extreme heat (≥ 40°) or cold (≤ −10°) within 24 h. Each event is sent once.
class AlertEngine {
  static const _memKey = 'alertMemory';

  static bool _wet(HourPoint h) => h.rain >= 0.1 || (Wmo.intensity(h.code) > 0 && h.rainChance >= 50);

  static List<WeatherAlert> find(Forecast f, Settings s) {
    final out = <WeatherAlert>[];
    final hs = f.hours;
    if (hs.isEmpty) return out;
    final localNow = f.localNow;
    final shift = DateTime.now().difference(localNow); // place time → device time
    DateTime dev(DateTime local) => local.add(shift);
    final place = f.place.display;
    List<HourPoint> within(int h) => hs.where((x) => x.time.isBefore(localNow.add(Duration(hours: h)))).toList();

    if (s.nRain) {
      final first = hs.indexWhere((h) => _wet(h) && h.time.isBefore(localNow.add(const Duration(hours: 3))));
      if (first >= 0) {
        var last = first;
        for (int i = first + 1; i < hs.length && i - first < 12; i++) {
          if (_wet(hs[i]) || (i + 1 < hs.length && _wet(hs[i + 1]))) {
            if (_wet(hs[i])) last = i;
          } else {
            break;
          }
        }
        final spell = hs.sublist(first, last + 1);
        final total = spell.fold<double>(0, (a, h) => a + h.rain);
        final peak = spell.reduce((a, b) => (a.rain + Wmo.intensity(a.code) * .01) >= (b.rain + Wmo.intensity(b.code) * .01) ? a : b);
        final kind = (peak.code == 68 || peak.code == 69)
            ? 'Sleet'
            : Wmo.sky(peak.code) == Sky.snow
                ? 'Snow'
                : 'Rain';
        final started = first == 0 && f.current.precipitation >= 0.1;
        var body = started
            ? S.f('alPrecipNow', {'place': place})
            : S.f('alPrecipStart', {'place': place, 't': Units.hm(hs[first].time)});
        if (total >= 0.1) body = '$body ${S.f('alAmount', {'v': Units.mm(total)})}';
        out.add(WeatherAlert(AlertType.precip, S.t('al${kind}Title'), body,
            dev(hs[last].time.add(const Duration(hours: 1)))));
      }
    }

    if (s.nStorm) {
      final six = within(6);
      final storm = six.where((h) => Wmo.isThunder(h.code)).toList();
      if (storm.isNotEmpty) {
        out.add(WeatherAlert(AlertType.storm, S.t('alStormTitle'),
            S.f('alStormBody', {'place': place, 't': Units.hm(storm.first.time)}),
            dev(storm.last.time.add(const Duration(hours: 1)))));
      }
      final windy = six.where((h) => h.gust >= 60 || h.wind >= 45).toList();
      if (windy.isNotEmpty) {
        final gustMax = windy.map((h) => h.gust).reduce(max);
        final windMax = windy.map((h) => h.wind).reduce(max);
        final gusty = gustMax >= 60;
        out.add(WeatherAlert(
            AlertType.wind,
            S.t('alWindTitle'),
            S.f(gusty ? 'alGustBody' : 'alWindBodyN',
                {'place': place, 'v': Units.wind(gusty ? gustMax : windMax), 't': Units.hm(windy.first.time)}),
            dev(windy.last.time.add(const Duration(hours: 1)))));
      }
    }

    if (s.nExtreme) {
      final day = within(24);
      final hot = day.where((h) => h.temp >= 40).toList();
      if (hot.isNotEmpty) {
        final peak = hot.reduce((a, b) => a.temp >= b.temp ? a : b);
        out.add(WeatherAlert(AlertType.heat, S.t('alHeatTitle'),
            S.f('alHeatBody', {'place': place, 'v': Units.temp(peak.temp), 't': Units.hm(peak.time)}),
            dev(hot.last.time.add(const Duration(hours: 1)))));
      }
      final cold = day.where((h) => h.temp <= -10).toList();
      if (cold.isNotEmpty) {
        final low = cold.reduce((a, b) => a.temp <= b.temp ? a : b);
        out.add(WeatherAlert(AlertType.cold, S.t('alColdTitle'),
            S.f('alColdBody', {'place': place, 'v': Units.temp(low.temp), 't': Units.hm(low.time)}),
            dev(cold.last.time.add(const Duration(hours: 1)))));
      }
    }
    return out;
  }

  static Duration _cooldown(AlertType t) {
    switch (t) {
      case AlertType.precip:
        return const Duration(hours: 4);
      case AlertType.storm:
      case AlertType.wind:
        return const Duration(hours: 6);
      case AlertType.heat:
      case AlertType.cold:
        return const Duration(hours: 12);
    }
  }

  /// Keeps only alerts for events not notified yet, and remembers them.
  static Future<List<WeatherAlert>> fresh(List<WeatherAlert> alerts) async {
    final p = await SharedPreferences.getInstance();
    Map<String, dynamic> mem;
    try {
      mem = jsonDecode(p.getString(_memKey) ?? '{}') as Map<String, dynamic>;
    } catch (_) {
      mem = {};
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final out = <WeatherAlert>[];
    for (final a in alerts) {
      final rec = mem[a.type.name];
      final end = a.end.millisecondsSinceEpoch;
      if (rec is List && rec.length == 2) {
        final first = (rec[0] as num).toInt(), oldEnd = (rec[1] as num).toInt();
        final quietUntil = max(oldEnd, first + _cooldown(a.type).inMilliseconds);
        if (now < quietUntil) {
          // Same event still going on: extend it, don't notify again.
          mem[a.type.name] = [first, max(oldEnd, end)];
          continue;
        }
      }
      mem[a.type.name] = [now, end];
      out.add(a);
    }
    await p.setString(_memKey, jsonEncode(mem));
    return out;
  }
}
