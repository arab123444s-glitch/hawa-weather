import 'dart:convert';
import 'dart:math';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/weather.dart';
import '../utils/strings.dart';
import '../utils/units.dart';
import '../utils/wmo.dart';
import 'storage.dart';

enum AlertType { precip, storm, wind, heat, cold, precipStop, colder }

class WeatherAlert {
  final AlertType type;
  final String title;
  final String body;

  /// When the event ends (device clock).
  final DateTime end;

  /// Emoji shown before the title.
  final String emoji;
  WeatherAlert(this.type, this.title, this.body, this.end, {this.emoji = '⚠️'});
}

/// Looks at the coming hours and decides which notifications are worth sending:
/// rain/snow starting within ~1 h (15-minute nowcast + hourly), rain/snow
/// stopping within ~1 h, thunderstorms and strong wind within 6 h, extreme heat
/// (≥ 40°) or cold (≤ −10°) within 24 h, and a big drop (≥ 8°) in tomorrow's
/// high. Each event is sent once (memory shared with the background worker).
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
      final n = f.nowcast; // 15-minute steps from now
      final wetNow = f.current.precipitation >= 0.1 || (n.isNotEmpty && n.first >= 0.1);
      final soon = localNow.add(const Duration(minutes: 75));
      final first = hs.indexWhere((h) => _wet(h) && h.time.isBefore(soon));
      final ncStart = n.indexWhere((v) => v >= 0.1);
      if (!wetNow && (first >= 0 || (ncStart > 0 && ncStart <= 4))) {
        final i0 = first >= 0 ? first : 0;
        var last = i0;
        for (int i = i0 + 1; i < hs.length && i - i0 < 12; i++) {
          if (_wet(hs[i])) {
            last = i;
          } else if (!(i + 1 < hs.length && _wet(hs[i + 1]))) {
            break;
          }
        }
        final spell = hs.sublist(i0, last + 1);
        final total = spell.fold<double>(0, (a, h) => a + h.rain);
        final kind = _kind(spell);
        final start = ncStart > 0
            ? f.nowcastStart.add(Duration(minutes: 15 * ncStart))
            : (hs[i0].time.isBefore(localNow) ? localNow : hs[i0].time);
        var body = S.f('alPrecipStart', {'place': place, 't': Units.hm(start)});
        if (total >= 0.1) body = '$body ${S.f('alAmount', {'v': Units.mm(total)})}';
        out.add(WeatherAlert(AlertType.precip, S.t('al${kind}Title'), body,
            dev(hs[last].time.add(const Duration(hours: 1))),
            emoji: kind == 'Rain' ? '🌧️' : '🌨️'));
      } else if (wetNow) {
        // Stopping within ~1 hour and staying dry for a while.
        final dry = n.indexWhere((v) => v < 0.05);
        final staysDry = dry > 0 && n.skip(dry).every((v) => v < 0.05) && hs.skip(1).take(2).every((h) => !_wet(h));
        if (dry > 0 && dry <= 4 && staysDry) {
          final at = f.nowcastStart.add(Duration(minutes: 15 * dry));
          final snow = Wmo.sky(f.current.code) == Sky.snow;
          out.add(WeatherAlert(AlertType.precipStop, S.t(snow ? 'evSnowStopTitle' : 'evStopTitle'),
              S.f('evStopBody', {'place': place, 't': Units.hm(at)}), dev(at.add(const Duration(hours: 3))),
              emoji: '🌤️'));
        }
      }
    }

    if (s.nStorm) {
      final six = within(6);
      final storm = six.where((h) => Wmo.isThunder(h.code)).toList();
      if (storm.isNotEmpty) {
        out.add(WeatherAlert(AlertType.storm, S.t('alStormTitle'),
            S.f('alStormBody', {'place': place, 't': Units.hm(storm.first.time)}),
            dev(storm.last.time.add(const Duration(hours: 1))),
            emoji: '⛈️'));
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
            dev(windy.last.time.add(const Duration(hours: 1))),
            emoji: '💨'));
      }
    }

    if (s.nExtreme) {
      final day = within(24);
      final hot = day.where((h) => h.temp >= 40).toList();
      if (hot.isNotEmpty) {
        final peak = hot.reduce((a, b) => a.temp >= b.temp ? a : b);
        out.add(WeatherAlert(AlertType.heat, S.t('alHeatTitle'),
            S.f('alHeatBody', {'place': place, 'v': Units.temp(peak.temp), 't': Units.hm(peak.time)}),
            dev(hot.last.time.add(const Duration(hours: 1))),
            emoji: '🔥'));
      }
      final cold = day.where((h) => h.temp <= -10).toList();
      if (cold.isNotEmpty) {
        final low = cold.reduce((a, b) => a.temp <= b.temp ? a : b);
        out.add(WeatherAlert(AlertType.cold, S.t('alColdTitle'),
            S.f('alColdBody', {'place': place, 'v': Units.temp(low.temp), 't': Units.hm(low.time)}),
            dev(cold.last.time.add(const Duration(hours: 1))),
            emoji: '🥶'));
      }
      // Cold front: tomorrow's high much lower than today's.
      if (f.days.length >= 2 && f.days[0].max - f.days[1].max >= 8) {
        final a = f.days[0].max, b = f.days[1].max;
        out.add(WeatherAlert(AlertType.colder, S.t('evColderTitle'),
            S.f('evColderBody', {'place': place, 'a': Units.temp(a), 'b': Units.temp(b)}),
            dev(DateTime(f.days[1].date.year, f.days[1].date.month, f.days[1].date.day, 23)),
            emoji: '🌡️'));
      }
    }
    return out;
  }

  static String _kind(List<HourPoint> spell) {
    final peak = spell.reduce((a, b) => (a.rain + Wmo.intensity(a.code) * .01) >= (b.rain + Wmo.intensity(b.code) * .01) ? a : b);
    if (peak.code == 68 || peak.code == 69) return 'Sleet';
    return Wmo.sky(peak.code) == Sky.snow ? 'Snow' : 'Rain';
  }

  static Duration _cooldown(AlertType t) {
    switch (t) {
      case AlertType.precip:
      case AlertType.precipStop:
        return const Duration(hours: 4);
      case AlertType.colder:
        return const Duration(hours: 20);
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
    await p.reload(); // the app and the background worker share this memory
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
