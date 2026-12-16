import 'dart:math';
import 'package:flutter/material.dart';
import '../models/weather.dart';
import '../utils/insights.dart';
import '../utils/strings.dart';
import '../utils/units.dart';
import '../utils/wmo.dart';
import 'glass_card.dart';

const _w = TextStyle(color: Colors.white);

class CurrentHero extends StatelessWidget {
  final Forecast f;
  const CurrentHero(this.f, {super.key});

  @override
  Widget build(BuildContext context) {
    final c = f.current;
    final d = f.days.first;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(children: [
        Text(f.place.name, style: _w.copyWith(fontSize: 30, fontWeight: FontWeight.w600)),
        if (f.place.subtitle.isNotEmpty)
          Text(f.place.subtitle, style: _w.copyWith(color: Colors.white70, fontSize: 13)),
        const SizedBox(height: 12),
        Icon(Wmo.icon(c.code, day: c.isDay), size: 72, color: Wmo.iconColor(c.code, day: c.isDay)),
        Text(Units.temp(c.temp), style: _w.copyWith(fontSize: 96, fontWeight: FontWeight.w200, height: 1)),
        Text(Wmo.text(c.code), style: _w.copyWith(fontSize: 20)),
        const SizedBox(height: 4),
        Text(
          '${S.t('high')} ${Units.temp(d.max)}   ${S.t('low')} ${Units.temp(d.min)}   ·   ${S.t('feels')} ${Units.temp(c.feelsLike)}',
          style: _w.copyWith(color: Colors.white70),
        ),
      ]),
    );
  }
}

class AlertsBanner extends StatelessWidget {
  final List<Alert> alerts;
  const AlertsBanner(this.alerts, {super.key});

  @override
  Widget build(BuildContext context) {
    if (alerts.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFE53935).withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: alerts
            .map((a) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(children: [
                    Icon(a.icon, color: Colors.white, size: 20),
                    const SizedBox(width: 8),
                    Expanded(child: Text(a.text, style: _w.copyWith(fontWeight: FontWeight.w600))),
                  ]),
                ))
            .toList(),
      ),
    );
  }
}

class SummaryCard extends StatelessWidget {
  final Forecast f;
  const SummaryCard(this.f, {super.key});
  @override
  Widget build(BuildContext context) => GlassCard(
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.auto_awesome, color: Colors.white, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(Insights.summary(f), style: _w.copyWith(fontSize: 15, height: 1.6))),
        ]),
      );
}

class NowcastCard extends StatelessWidget {
  final Forecast f;
  const NowcastCard(this.f, {super.key});

  @override
  Widget build(BuildContext context) {
    if (f.nowcast.isEmpty) return const SizedBox.shrink();
    final maxV = max(1.0, f.nowcast.reduce(max));
    return GlassCard(
      title: S.t('nowcast'),
      icon: Icons.umbrella,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(Insights.nowcastText(f), style: _w.copyWith(fontSize: 15)),
        const SizedBox(height: 12),
        SizedBox(
          height: 60,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: List.generate(f.nowcast.length, (i) {
              final v = f.nowcast[i];
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Container(
                    height: max(4, 56 * v / maxV),
                    decoration: BoxDecoration(
                      color: v >= 0.1 ? const Color(0xFF8FD3FF) : Colors.white24,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
        const SizedBox(height: 6),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(S.t('now'), style: _w.copyWith(color: Colors.white60, fontSize: 11)),
          Text('+1h', style: _w.copyWith(color: Colors.white60, fontSize: 11)),
          Text('+2h', style: _w.copyWith(color: Colors.white60, fontSize: 11)),
        ]),
      ]),
    );
  }
}

class HourlyCard extends StatelessWidget {
  final Forecast f;
  const HourlyCard(this.f, {super.key});

  @override
  Widget build(BuildContext context) {
    final today = f.days.first;
    return GlassCard(
      title: S.t('hourly'),
      icon: Icons.schedule,
      child: SizedBox(
        height: 110,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: f.hours.length,
          separatorBuilder: (_, __) => const SizedBox(width: 18),
          itemBuilder: (_, i) {
            final h = f.hours[i];
            final day = h.time.isAfter(today.sunrise) && h.time.isBefore(today.sunset) ||
                (f.days.length > 1 && h.time.isAfter(f.days[1].sunrise) && h.time.isBefore(f.days[1].sunset));
            return Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text(i == 0 ? S.t('now') : '${h.time.hour.toString().padLeft(2, '0')}:00',
                  style: _w.copyWith(fontSize: 13, color: Colors.white70)),
              Icon(Wmo.icon(h.code, day: day), color: Wmo.iconColor(h.code, day: day), size: 26),
              Text(h.rainChance >= 20 ? '${h.rainChance}%' : ' ',
                  style: _w.copyWith(fontSize: 11, color: const Color(0xFF8FD3FF))),
              Text(Units.temp(h.temp), style: _w.copyWith(fontSize: 17, fontWeight: FontWeight.w600)),
            ]);
          },
        ),
      ),
    );
  }
}

class DailyCard extends StatelessWidget {
  final Forecast f;
  const DailyCard(this.f, {super.key});

  @override
  Widget build(BuildContext context) {
    final lo = f.days.map((d) => d.min).reduce(min);
    final hi = f.days.map((d) => d.max).reduce(max);
    final span = max(1.0, hi - lo);
    return GlassCard(
      title: S.t('daily'),
      icon: Icons.calendar_month,
      child: Column(
        children: List.generate(f.days.length, (i) {
          final d = f.days[i];
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(children: [
              SizedBox(
                width: 78,
                child: Text(i == 0 ? S.t('today') : S.weekday(d.date),
                    style: _w.copyWith(fontSize: 15, fontWeight: FontWeight.w500)),
              ),
              Icon(Wmo.icon(d.code), color: Wmo.iconColor(d.code), size: 24),
              SizedBox(
                width: 40,
                child: Text(d.rainChance >= 20 ? '${d.rainChance}%' : '',
                    textAlign: TextAlign.center,
                    style: _w.copyWith(fontSize: 11, color: const Color(0xFF8FD3FF))),
              ),
              SizedBox(width: 36, child: Text(Units.temp(d.min), style: _w.copyWith(color: Colors.white60))),
              Expanded(
                child: LayoutBuilder(builder: (_, c) {
                  final start = (d.min - lo) / span * c.maxWidth;
                  final width = max(6.0, (d.max - d.min) / span * c.maxWidth);
                  return Container(
                    height: 5,
                    decoration: BoxDecoration(color: Colors.white12, borderRadius: BorderRadius.circular(3)),
                    child: Stack(children: [
                      PositionedDirectional(
                        start: start,
                        width: width,
                        top: 0,
                        bottom: 0,
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(3),
                            gradient: const LinearGradient(colors: [Color(0xFF8FD3FF), Color(0xFFFFC94D)]),
                          ),
                        ),
                      ),
                    ]),
                  );
                }),
              ),
              SizedBox(
                width: 40,
                child: Text(Units.temp(d.max),
                    textAlign: TextAlign.end, style: _w.copyWith(fontWeight: FontWeight.w600)),
              ),
            ]),
          );
        }),
      ),
    );
  }
}

class DetailsGrid extends StatelessWidget {
  final Forecast f;
  const DetailsGrid(this.f, {super.key});

  @override
  Widget build(BuildContext context) {
    final c = f.current;
    final d = f.days.first;
    final vis = f.hours.isNotEmpty ? f.hours.first.visibility : 0.0;
    final tiles = <Widget>[
      _tile(Icons.water_drop_outlined, S.t('humidity'), '${c.humidity}%', null),
      _windTile(c),
      _tile(Icons.wb_sunny_outlined, S.t('uv'), d.uvMax.toStringAsFixed(0), Insights.uvLabel(d.uvMax)),
      _tile(Icons.speed, S.t('pressure'), '${c.pressure.round()} hPa', null),
      _tile(Icons.visibility_outlined, S.t('visibility'), Units.visibility(vis), null),
      _sunTile(d),
      if (f.air != null) _airTile(f.air!),
    ];
    return LayoutBuilder(builder: (_, cons) {
      final cols = cons.maxWidth > 700 ? 4 : (cons.maxWidth > 450 ? 3 : 2);
      final w = (cons.maxWidth - (cols - 1) * 12) / cols;
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        children: tiles.map((t) => SizedBox(width: w, height: 140, child: t)).toList(),
      );
    });
  }

  Widget _tile(IconData icon, String title, String value, String? sub) => GlassCard(
        title: title,
        icon: icon,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(value, style: _w.copyWith(fontSize: 26, fontWeight: FontWeight.w600)),
          if (sub != null) Text(sub, style: _w.copyWith(color: Colors.white70)),
        ]),
      );

  Widget _windTile(CurrentWeather c) => GlassCard(
        title: S.t('wind'),
        icon: Icons.air,
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(Units.wind(c.windSpeed), style: _w.copyWith(fontSize: 20, fontWeight: FontWeight.w600)),
              Text('${S.t('gusts')}: ${Units.wind(c.windGusts)}', style: _w.copyWith(color: Colors.white70, fontSize: 12)),
              Text(Insights.windDir(c.windDir), style: _w.copyWith(color: Colors.white70, fontSize: 12)),
            ]),
          ),
          // Arrow points where the wind blows to
          Transform.rotate(
            angle: (c.windDir + 180) * pi / 180,
            child: const Icon(Icons.navigation_rounded, color: Colors.white, size: 30),
          ),
        ]),
      );

  Widget _sunTile(DayPoint d) => GlassCard(
        title: '${S.t('sunrise')} / ${S.t('sunset')}',
        icon: Icons.wb_twilight,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.arrow_upward, color: Color(0xFFFFC94D), size: 18),
            const SizedBox(width: 4),
            Text(Units.hm(d.sunrise), style: _w.copyWith(fontSize: 20, fontWeight: FontWeight.w600)),
          ]),
          Row(children: [
            const Icon(Icons.arrow_downward, color: Color(0xFFFF8A65), size: 18),
            const SizedBox(width: 4),
            Text(Units.hm(d.sunset), style: _w.copyWith(fontSize: 20, fontWeight: FontWeight.w600)),
          ]),
        ]),
      );

  Widget _airTile(AirQuality a) => GlassCard(
        title: S.t('air'),
        icon: Icons.masks_outlined,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(width: 12, height: 12, decoration: BoxDecoration(color: Insights.aqiColor(a.aqi), shape: BoxShape.circle)),
            const SizedBox(width: 6),
            Text('AQI ${a.aqi}', style: _w.copyWith(fontSize: 20, fontWeight: FontWeight.w600)),
          ]),
          Text(Insights.aqiLabel(a.aqi), style: _w.copyWith(color: Colors.white70, fontSize: 12)),
          Text('PM2.5 ${a.pm25.round()} · PM10 ${a.pm10.round()}', style: _w.copyWith(color: Colors.white70, fontSize: 11)),
          Text('${S.t('dust')}: ${a.dust.round()} µg/m³', style: _w.copyWith(color: Colors.white70, fontSize: 11)),
        ]),
      );
}

class ActivitiesCard extends StatelessWidget {
  final Forecast f;
  const ActivitiesCard(this.f, {super.key});

  @override
  Widget build(BuildContext context) {
    final list = Insights.activities(f);
    return GlassCard(
      title: S.t('activities'),
      icon: Icons.event_available,
      child: Column(
        children: list.map((a) {
          final color = a.rating == Rating.good
              ? const Color(0xFF66BB6A)
              : a.rating == Rating.fair
                  ? const Color(0xFFFFCA28)
                  : const Color(0xFFEF5350);
          final label = S.t(a.rating == Rating.good ? 'good' : a.rating == Rating.fair ? 'fair' : 'bad');
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              Icon(a.icon, color: Colors.white, size: 26),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(a.title, style: _w.copyWith(fontWeight: FontWeight.w600)),
                  Text(a.reason, style: _w.copyWith(color: Colors.white70, fontSize: 12)),
                ]),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: color.withValues(alpha: 0.9), borderRadius: BorderRadius.circular(12)),
                child: Text(label, style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.w700, fontSize: 12)),
              ),
            ]),
          );
        }).toList(),
      ),
    );
  }
}
