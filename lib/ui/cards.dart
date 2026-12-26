import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/weather.dart';
import '../utils/astro.dart';
import '../utils/insights.dart';
import '../utils/strings.dart';
import '../utils/units.dart';
import '../utils/wmo.dart';
import 'style.dart';
import 'wx_icon.dart';

bool _rtl(BuildContext c) => Directionality.of(c) == TextDirection.rtl;

// =====================================================================
// Next hours: smooth temperature area chart, rain bars, hour labels,
// icons row and a draggable scrubber.
// =====================================================================
class HourlyCard extends StatefulWidget {
  final Forecast f;
  const HourlyCard({super.key, required this.f});
  @override
  State<HourlyCard> createState() => _HourlyCardState();
}

class _HourlyCardState extends State<HourlyCard> {
  int _sel = 0;
  static const _n = 25;

  List<HourPoint> get _hours => widget.f.hours.take(_n).toList();

  void _pick(double dx, double width, bool rtl) {
    final hs = _hours;
    if (hs.length < 2) return;
    var x = dx.clamp(0.0, width);
    if (rtl) x = width - x;
    final i = ((x / width) * (hs.length - 1)).round().clamp(0, hs.length - 1);
    if (i != _sel) {
      HapticFeedback.selectionClick();
      setState(() => _sel = i);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hs = _hours;
    if (hs.isEmpty) return const SizedBox.shrink();
    final h = hs[_sel.clamp(0, hs.length - 1)];
    final rtl = _rtl(context);
    final f = widget.f;
    final timeLabel = _sel == 0 ? S.t('now') : '${Insights.dayName(h.time, f)} · ${Units.hour(h.time)}';
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        CardTitle(S.t('nextHours'), icon: Icons.schedule_rounded),
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          WxIcon(h.code, day: h.isDay, size: 44),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(Wmo.text(h.code), maxLines: 1, overflow: TextOverflow.ellipsis, style: Hw.t(17, w: FontWeight.w700)),
              Text(timeLabel, maxLines: 1, overflow: TextOverflow.ellipsis, style: Hw.t(14, c: Hw.faint)),
            ]),
          ),
          Text(Units.tempRaw(h.temp), textDirection: TextDirection.ltr, style: Hw.num(36, w: FontWeight.w300)),
          const SizedBox(width: 12),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.water_drop_rounded, size: 15, color: Hw.rain),
              const SizedBox(width: 3),
              Text('${Units.pct(h.rainChance)}${f.estimated ? '≈' : ''} · ${Units.mm(h.rain)}', style: Hw.t(13.5, c: Hw.soft)),
            ]),
            const SizedBox(height: 2),
            Row(mainAxisSize: MainAxisSize.min, children: [
              Transform.rotate(
                angle: (h.windDir + 180) * pi / 180,
                child: const Icon(Icons.navigation_rounded, size: 15, color: Hw.soft),
              ),
              const SizedBox(width: 3),
              Text(Units.wind(h.wind), style: Hw.t(13.5, c: Hw.soft)),
            ]),
          ]),
        ]),
        const SizedBox(height: 8),
        LayoutBuilder(builder: (context, cons) {
          final w = cons.maxWidth;
          const chartH = 150.0;
          double xOf(int i) {
            final x = hs.length < 2 ? 0.0 : i / (hs.length - 1) * (w - 16) + 8;
            return rtl ? w - x : x;
          }

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => _pick(d.localPosition.dx - 8, w - 16, rtl),
            onHorizontalDragStart: (d) => _pick(d.localPosition.dx - 8, w - 16, rtl),
            onHorizontalDragUpdate: (d) => _pick(d.localPosition.dx - 8, w - 16, rtl),
            child: SizedBox(
              height: chartH + 62,
              child: Stack(clipBehavior: Clip.none, children: [
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: chartH,
                  child: CustomPaint(painter: _HourChart(hs, _sel, rtl, xOf)),
                ),
                for (int i = 0; i < hs.length; i += 3)
                  Positioned(
                    left: xOf(i) - 22,
                    width: 44,
                    top: chartH + 4,
                    child: Column(children: [
                      WxIcon(hs[i].code, day: hs[i].isDay, size: 22),
                      const SizedBox(height: 2),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(i == 0 ? S.t('now') : Units.hour(hs[i].time),
                            maxLines: 1, style: Hw.t(11.5, c: Hw.faint, w: FontWeight.w600)),
                      ),
                    ]),
                  ),
              ]),
            ),
          );
        }),
        const SizedBox(height: 6),
        Text(
          '${S.t('dragExplore')}${f.estimated ? '\n${S.t('estNote')}' : ''}',
          style: Hw.t(12, c: Hw.faint, h: 1.35),
        ),
      ]),
    );
  }
}

class _HourChart extends CustomPainter {
  final List<HourPoint> hs;
  final int sel;
  final bool rtl;
  final double Function(int) xOf;
  _HourChart(this.hs, this.sel, this.rtl, this.xOf);

  @override
  void paint(Canvas c, Size s) {
    final temps = hs.map((h) => h.temp).toList();
    var lo = temps.reduce(min), hi = temps.reduce(max);
    if (hi - lo < 4) {
      final m = (hi + lo) / 2;
      lo = m - 2;
      hi = m + 2;
    }
    const top = 22.0;
    final bottom = s.height - 46;
    double yOf(double t) => bottom - (t - lo) / (hi - lo) * (bottom - top);

    // rain bars (chance), along the bottom
    const barMaxH = 40.0;
    final barW = max(2.0, (s.width - 16) / hs.length * .55);
    for (int i = 0; i < hs.length; i++) {
      final v = max(hs[i].rainChance / 100, min(1.0, hs[i].rain / 4));
      if (v <= 0.02) continue;
      final bh = barMaxH * v;
      c.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(xOf(i) - barW / 2, s.height - bh, barW, bh), const Radius.circular(2)),
        Paint()..color = Hw.rain.withValues(alpha: .35 + .5 * v),
      );
    }

    // smooth line
    final pts = [for (int i = 0; i < hs.length; i++) Offset(xOf(i), yOf(hs[i].temp))];
    final line = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (int i = 1; i < pts.length; i++) {
      final p0 = pts[i - 1], p1 = pts[i];
      final mx = (p0.dx + p1.dx) / 2;
      line.cubicTo(mx, p0.dy, mx, p1.dy, p1.dx, p1.dy);
    }
    final area = Path.from(line)
      ..lineTo(pts.last.dx, s.height)
      ..lineTo(pts.first.dx, s.height)
      ..close();
    final rect = Offset.zero & s;
    c.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white.withValues(alpha: .22), Colors.white.withValues(alpha: .02)],
        ).createShader(rect),
    );
    c.drawPath(
      line,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..shader = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [Hw.tempColor(lo), Hw.tempColor(hi)],
        ).createShader(Rect.fromLTRB(0, top, s.width, bottom)),
    );

    // high / low labels
    final iHi = temps.indexOf(temps.reduce(max)), iLo = temps.indexOf(temps.reduce(min));
    _label(c, Units.tempRaw(temps[iHi]), Offset(xOf(iHi), yOf(temps[iHi]) - 18), s);
    if (iLo != iHi) _label(c, Units.tempRaw(temps[iLo]), Offset(xOf(iLo), yOf(temps[iLo]) + 4), s);

    // scrubber
    final x = xOf(sel);
    c.drawLine(Offset(x, 0), Offset(x, s.height),
        Paint()
          ..color = Colors.white.withValues(alpha: .35)
          ..strokeWidth = 1.2);
    final p = Offset(x, yOf(hs[sel].temp));
    c.drawCircle(p, 11, Paint()..color = Colors.white.withValues(alpha: .18));
    c.drawCircle(p, 6.5, Paint()..color = Colors.white);
    c.drawCircle(p, 3.5, Paint()..color = Hw.tempColor(hs[sel].temp));
  }

  void _label(Canvas c, String t, Offset at, Size s) {
    final tp = TextPainter(
      text: TextSpan(text: t, style: const TextStyle(fontFamily: Hw.numFamily, fontSize: 13, color: Hw.soft, fontWeight: FontWeight.w600)),
      textDirection: TextDirection.ltr,
    )..layout();
    final dx = (at.dx - tp.width / 2).clamp(0.0, s.width - tp.width);
    tp.paint(c, Offset(dx, at.dy.clamp(0.0, s.height - tp.height)));
  }

  @override
  bool shouldRepaint(_HourChart o) => o.sel != sel || o.hs != hs || o.rtl != rtl;
}

// =====================================================================
// 10-day forecast: day · icon · rain % · low · colour range bar · high
// =====================================================================
class DaysCard extends StatefulWidget {
  final Forecast f;
  const DaysCard({super.key, required this.f});
  @override
  State<DaysCard> createState() => _DaysCardState();
}

class _DaysCardState extends State<DaysCard> {
  int? _open;

  @override
  Widget build(BuildContext context) {
    final f = widget.f;
    final t = f.localNow;
    final today = DateTime(t.year, t.month, t.day);
    final days =
        f.days.where((d) => !DateTime(d.date.year, d.date.month, d.date.day).isBefore(today)).take(10).toList();
    if (days.isEmpty) return const SizedBox.shrink();
    final lo = days.map((d) => d.min).reduce(min), hi = days.map((d) => d.max).reduce(max);
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        CardTitle(S.t('days10'), icon: Icons.calendar_month_rounded),
        const SizedBox(height: 4),
        for (int i = 0; i < days.length; i++) ...[
          if (i > 0) Divider(height: 1, color: Colors.white.withValues(alpha: .08)),
          _row(days[i], i, lo, hi, i == 0 ? f.current.temp : null),
        ],
      ]),
    );
  }

  Widget _row(DayPoint d, int i, double lo, double hi, double? now) {
    final open = _open == i;
    final f = widget.f;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => setState(() => _open = open ? null : i),
      child: AnimatedSize(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: Column(children: [
          SizedBox(
            height: 54,
            child: Row(children: [
              SizedBox(
                width: 92,
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(Insights.dayName(d.date, f), maxLines: 1, style: Hw.t(16.5, w: FontWeight.w600)),
                  ),
                ),
              ),
              WxIcon(d.code, size: 30),
              SizedBox(
                width: 44,
                child: d.rainChance >= 15
                    ? Text(Units.pct(d.rainChance),
                        textAlign: TextAlign.center, style: Hw.t(13, c: Hw.rain, w: FontWeight.w700))
                    : null,
              ),
              SizedBox(
                width: 36,
                child: Text(Units.tempRaw(d.min), textDirection: TextDirection.ltr,
                    textAlign: TextAlign.center, style: Hw.num(17, c: Hw.faint, w: FontWeight.w400)),
              ),
              Expanded(
                child: SizedBox(
                  height: 8,
                  child: CustomPaint(painter: _RangeBar(lo, hi, d.min, d.max, now, _rtl(context))),
                ),
              ),
              SizedBox(
                width: 40,
                child: Text(Units.tempRaw(d.max), textDirection: TextDirection.ltr,
                    textAlign: TextAlign.center, style: Hw.num(17, w: FontWeight.w600)),
              ),
            ]),
          ),
          if (open)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                _chip(Icons.wb_twilight_rounded, '${S.t('sunrise')} ${Units.hm(d.sunrise)}'),
                _chip(Icons.nights_stay_rounded, '${S.t('sunset')} ${Units.hm(d.sunset)}'),
                _chip(Icons.water_drop_rounded, '${S.t('precip')} ${Units.mm(d.rainSum)}'),
                _chip(Icons.air_rounded, '${S.t('wind')} ${Units.wind(d.windMax)}'),
                _chip(Icons.wb_sunny_rounded, '${S.t('uv')} ${Units.num0(d.uvMax)} · ${Insights.uvLabel(d.uvMax)}'),
                _chip(Icons.cloud_rounded, Wmo.text(d.code)),
              ]),
            ),
        ]),
      ),
    );
  }

  Widget _chip(IconData i, String t) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: .08), borderRadius: BorderRadius.circular(12)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(i, size: 16, color: Hw.soft),
          const SizedBox(width: 5),
          Text(t, style: Hw.t(13.5, c: Hw.soft)),
        ]),
      );
}

class _RangeBar extends CustomPainter {
  final double lo, hi, a, b;
  final double? now;
  final bool rtl;
  _RangeBar(this.lo, this.hi, this.a, this.b, this.now, this.rtl);

  @override
  void paint(Canvas c, Size s) {
    final span = max(1.0, hi - lo);
    double x(double v) {
      final f = ((v - lo) / span).clamp(0.0, 1.0) * s.width;
      return rtl ? s.width - f : f;
    }

    final r = Radius.circular(s.height / 2);
    c.drawRRect(RRect.fromRectAndRadius(Offset.zero & s, r), Paint()..color = Colors.white.withValues(alpha: .10));
    final x1 = x(a), x2 = x(b);
    final seg = Rect.fromLTRB(min(x1, x2), 0, max(max(x1, x2), min(x1, x2) + s.height), s.height);
    c.drawRRect(
      RRect.fromRectAndRadius(seg, r),
      Paint()
        ..shader = LinearGradient(
          colors: rtl ? [Hw.tempColor(b), Hw.tempColor(a)] : [Hw.tempColor(a), Hw.tempColor(b)],
        ).createShader(seg),
    );
    if (now != null) {
      final o = Offset(x(now!.clamp(a, b)), s.height / 2);
      c.drawCircle(o, s.height * .85, Paint()..color = Colors.white);
      c.drawCircle(o, s.height * .45, Paint()..color = const Color(0xFF1A2340));
    }
  }

  @override
  bool shouldRepaint(_RangeBar o) => true;
}

// =====================================================================
// Sun & moon: dashed arc with the sun (day) or moon (night) on it
// =====================================================================
class SunMoonCard extends StatelessWidget {
  final Forecast f;
  const SunMoonCard({super.key, required this.f});

  @override
  Widget build(BuildContext context) {
    final d = f.days.first;
    final now = f.localNow;
    final next = f.days.length > 1 ? f.days[1] : null;
    final isDay = now.isAfter(d.sunrise) && now.isBefore(d.sunset);
    double frac;
    if (isDay) {
      frac = now.difference(d.sunrise).inMinutes / max(1, d.sunset.difference(d.sunrise).inMinutes);
    } else {
      final start = now.isBefore(d.sunrise) ? d.sunrise.subtract(const Duration(hours: 13)) : d.sunset;
      final end = now.isBefore(d.sunrise) ? d.sunrise : (next?.sunrise ?? d.sunrise.add(const Duration(days: 1)));
      frac = now.difference(start).inMinutes / max(1, end.difference(start).inMinutes);
    }
    final age = Astro.moonAge(DateTime.now().toUtc()) / 29.530588853;
    final daylight = S.f('daylightVal', {'h': Units.num0(d.daylight.inHours), 'm': Units.num0(d.daylight.inMinutes % 60)});
    Widget col(String label, String value, CrossAxisAlignment a) => Column(crossAxisAlignment: a, children: [
          Text(label, style: Hw.t(13.5, c: Hw.faint)),
          const SizedBox(height: 2),
          Text(value, style: Hw.num(22, w: FontWeight.w600)),
        ]);
    return GlassCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        CardTitle(S.t('sunMoon'), icon: Icons.wb_twilight_rounded),
        SizedBox(
          height: 120,
          child: CustomPaint(painter: _ArcPainter(frac.clamp(0.0, 1.0), isDay, age, _rtl(context))),
        ),
        Row(children: [
          col(S.t('sunrise'), Units.hm(d.sunrise), CrossAxisAlignment.start),
          Expanded(
            child: Column(children: [
              Text(S.t('daylight'), style: Hw.t(13.5, c: Hw.faint), textAlign: TextAlign.center),
              Text(daylight, style: Hw.t(15, w: FontWeight.w700), textAlign: TextAlign.center),
            ]),
          ),
          col(S.t('sunset'), Units.hm(d.sunset), CrossAxisAlignment.end),
        ]),
        const SizedBox(height: 10),
        Divider(height: 1, color: Colors.white.withValues(alpha: .1)),
        const SizedBox(height: 10),
        Row(children: [
          Icon(isDay ? Icons.hourglass_bottom_rounded : Icons.bedtime_rounded, size: 18, color: Hw.soft),
          const SizedBox(width: 6),
          Expanded(child: Text(Insights.daylightLeft(f), style: Hw.t(14.5, c: Hw.soft))),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          const Icon(Icons.nightlight_round, size: 18, color: Color(0xFFF3EFD8)),
          const SizedBox(width: 6),
          Expanded(
            child: Text('${S.t('moon')}: ${Insights.moonName()} · ${S.f('moonLit', {'p': Units.pct(Insights.moonLit() * 100)})}',
                style: Hw.t(14.5, c: Hw.soft)),
          ),
        ]),
      ]),
    );
  }
}

class _ArcPainter extends CustomPainter {
  final double frac;
  final bool day;
  final double age;
  final bool rtl;
  _ArcPainter(this.frac, this.day, this.age, this.rtl);

  @override
  void paint(Canvas c, Size s) {
    final base = s.height - 14;
    final rect = Rect.fromLTRB(s.width * .08, 14, s.width * .92, base * 2 - 14);
    // horizon
    c.drawLine(Offset(0, base), Offset(s.width, base),
        Paint()
          ..color = Colors.white.withValues(alpha: .18)
          ..strokeWidth = 1);
    // dashed arc
    final dash = Paint()
      ..color = Colors.white.withValues(alpha: .45)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    const n = 34;
    for (int i = 0; i < n; i += 2) {
      c.drawArc(rect, pi + pi * i / n, pi / n * .9, false, dash);
    }
    // body position
    final f = rtl ? 1 - frac : frac;
    final ang = pi + pi * f;
    final o = Offset(rect.center.dx + rect.width / 2 * cos(ang), rect.center.dy + rect.height / 2 * sin(ang));
    // start marker
    final start = rtl ? Offset(rect.right, base) : Offset(rect.left, base);
    c.drawCircle(start, 5, Paint()..color = const Color(0xFFFFC94D).withValues(alpha: .7));
    if (day) {
      c.drawCircle(o, 22, Paint()..color = const Color(0xFFFFC94D).withValues(alpha: .25));
      c.drawCircle(o, 12, Paint()..color = const Color(0xFFFFC94D));
    } else {
      c.drawCircle(o, 22, Paint()..color = const Color(0xFFF3EFD8).withValues(alpha: .15));
      c.drawCircle(o, 13, Paint()..color = const Color(0xFF4A4F66));
      final lit = (1 - cos(2 * pi * age)) / 2;
      // simple phase: a lit disc shifted by the phase
      final waxing = age < .5;
      final clip = Path()..addOval(Rect.fromCircle(center: o, radius: 13));
      c.save();
      c.clipPath(clip);
      final shift = (1 - lit) * 26 * (waxing ? 1 : -1);
      c.drawCircle(o + Offset(shift, 0), 13, Paint()..color = const Color(0xFFF6F1DA));
      c.restore();
    }
  }

  @override
  bool shouldRepaint(_ArcPainter o) => o.frac != frac || o.day != day || o.rtl != rtl;
}

// =====================================================================
// Detail tiles (2 columns)
// =====================================================================
class Tile extends StatelessWidget {
  final String title;
  final IconData icon;
  final Widget body;
  final String? note;
  const Tile({super.key, required this.title, required this.icon, required this.body, this.note});

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      height: 224,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        CardTitle(title, icon: icon),
        const SizedBox(height: 6),
        Expanded(child: body),
        if (note != null) ...[
          const SizedBox(height: 6),
          Text(note!, maxLines: 2, overflow: TextOverflow.ellipsis, style: Hw.t(13.5, c: Hw.soft, h: 1.3)),
        ],
      ]),
    );
  }
}

class TileRow extends StatelessWidget {
  final Widget a;
  final Widget? b;
  const TileRow(this.a, this.b, {super.key});
  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: a),
        const SizedBox(width: 12),
        Expanded(child: b ?? const SizedBox.shrink()),
      ]);
}

/// Pressure gauge (960–1050 hPa) with the 3-hour trend.
class PressureTile extends StatelessWidget {
  final Forecast f;
  const PressureTile({super.key, required this.f});
  @override
  Widget build(BuildContext context) {
    final p = f.current.pressure;
    final trend = Insights.pressureTrend(f);
    return Tile(
      title: S.t('pressure'),
      icon: Icons.speed_rounded,
      note: trend,
      body: CustomPaint(
        painter: _GaugePainter(((p - 960) / 90).clamp(0.0, 1.0)),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.only(top: 18),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('${p.round()}', style: Hw.num(26, w: FontWeight.w600)),
              Text('hPa', style: Hw.t(12, c: Hw.faint).copyWith(fontFamily: Hw.numFamily)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  final double v;
  _GaugePainter(this.v);
  @override
  void paint(Canvas c, Size s) {
    final r = min(s.width, s.height * 1.1) / 2 - 6;
    final o = Offset(s.width / 2, s.height / 2 + 6);
    final rect = Rect.fromCircle(center: o, radius: r);
    const start = pi * .75, sweep = pi * 1.5;
    c.drawArc(rect, start, sweep, false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7
          ..strokeCap = StrokeCap.round
          ..color = Colors.white.withValues(alpha: .14));
    c.drawArc(rect, start, sweep * v, false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7
          ..strokeCap = StrokeCap.round
          ..shader = const SweepGradient(
            startAngle: pi * .75,
            endAngle: pi * 2.25,
            colors: [Color(0xFFC8E86B), Color(0xFFFFC75A), Color(0xFF7FB8FF)],
          ).createShader(rect));
    final tick = Paint()
      ..color = Colors.white.withValues(alpha: .35)
      ..strokeWidth = 1.4;
    for (int i = 0; i <= 10; i++) {
      final a = start + sweep * i / 10;
      c.drawLine(o + Offset(cos(a), sin(a)) * (r - 12), o + Offset(cos(a), sin(a)) * (r - 17), tick);
    }
    final a = start + sweep * v;
    c.drawLine(o + Offset(cos(a), sin(a)) * (r - 30), o + Offset(cos(a), sin(a)) * (r - 8),
        Paint()
          ..color = Colors.white
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(_GaugePainter o) => o.v != v;
}

/// Wind compass with direction and speed.
class WindTile extends StatelessWidget {
  final Forecast f;
  const WindTile({super.key, required this.f});

  static String beaufort(double kmh) {
    if (kmh < 2) return S.t('windCalm');
    if (kmh < 20) return S.t('windLight');
    if (kmh < 39) return S.t('windModerate');
    if (kmh < 62) return S.t('windStrong');
    return S.t('windGale');
  }

  @override
  Widget build(BuildContext context) {
    final c = f.current;
    // Ring letters: one letter for long words (e.g. Pashto ش خ س ل), as on a real compass.
    final dirs = S.lang == 'ps'
        ? const ['ش', '', 'خ', '', 'س', '', 'ل', '']
        : S.t('dirs').split(',').map((d) => d.runes.length > 4 ? String.fromCharCode(d.runes.first) : d).toList();
    final speed = Units.mph ? c.windSpeed * 0.621371 : c.windSpeed;
    return Tile(
      title: S.t('wind'),
      icon: Icons.air_rounded,
      note: '${S.f('windFrom', {'d': Insights.windDir(c.windDir)})} · ${beaufort(c.windSpeed)}\n'
          '${S.t('gusts')} ${Units.wind(c.windGusts)}',
      body: Directionality(
        textDirection: TextDirection.ltr, // a compass is geography: north up, east right
        child: CustomPaint(
          painter: _CompassPainter(c.windDir.toDouble(), [dirs[0], dirs[2], dirs[4], dirs[6]], Hw.family),
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('${speed.round()}', style: Hw.num(24, w: FontWeight.w700)),
              Text(Units.mph ? 'mph' : 'km/h', style: Hw.t(11, c: Hw.faint).copyWith(fontFamily: Hw.numFamily)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _CompassPainter extends CustomPainter {
  final double from;
  final List<String> labels;
  final String? family;
  _CompassPainter(this.from, this.labels, this.family);
  @override
  void paint(Canvas c, Size s) {
    final r = min(s.width, s.height) / 2 - 4;
    final o = s.center(Offset.zero);
    final tick = Paint()..color = Colors.white.withValues(alpha: .3);
    for (int i = 0; i < 72; i++) {
      final a = i * pi / 36;
      tick.strokeWidth = i % 18 == 0 ? 2 : 1;
      final len = i % 18 == 0 ? 7.0 : 3.5;
      c.drawLine(o + Offset(sin(a), -cos(a)) * (r - 15), o + Offset(sin(a), -cos(a)) * (r - 15 - len), tick);
    }
    for (int i = 0; i < 4; i++) {
      final a = i * pi / 2;
      final tp = TextPainter(
        text: TextSpan(
            text: labels[i],
            style: TextStyle(fontFamily: family, fontSize: 13, color: Hw.soft, fontWeight: FontWeight.w700)),
        textDirection: TextDirection.ltr,
      )..layout();
      final p = o + Offset(sin(a), -cos(a)) * (r - 4);
      tp.paint(c, p - Offset(tp.width / 2, tp.height / 2));
    }
    c.drawCircle(o, r * .42, Paint()..color = Colors.black.withValues(alpha: .25));
    // arrow points to where the wind goes
    final a = (from + 180) * pi / 180;
    final dir = Offset(sin(a), -cos(a));
    final tip = o + dir * (r - 20);
    final tail = o - dir * (r - 20);
    final arrow = Paint()
      ..color = Colors.white
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    c.drawLine(tail, o - dir * (r * .44), arrow);
    c.drawLine(o + dir * (r * .44), tip, arrow);
    final perp = Offset(-dir.dy, dir.dx);
    final head = Path()
      ..moveTo(tip.dx + dir.dx * 4, tip.dy + dir.dy * 4)
      ..lineTo(tip.dx - dir.dx * 8 + perp.dx * 6, tip.dy - dir.dy * 8 + perp.dy * 6)
      ..lineTo(tip.dx - dir.dx * 8 - perp.dx * 6, tip.dy - dir.dy * 8 - perp.dy * 6)
      ..close();
    c.drawPath(head, Paint()..color = Colors.white);
    c.drawCircle(tail, 4, Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_CompassPainter o) => o.from != from;
}

/// Humidity ring + dew point and comfort words.
class HumidityTile extends StatelessWidget {
  final Forecast f;
  const HumidityTile({super.key, required this.f});
  @override
  Widget build(BuildContext context) {
    final h = f.current.humidity;
    return Tile(
      title: S.t('humidity'),
      icon: Icons.water_drop_rounded,
      note: '${S.t('dewPoint')} ${Units.temp(Insights.dewPoint(f))}\n${Insights.comfort(f)}',
      body: CustomPaint(
        painter: _RingPainter(h / 100),
        child: Center(child: Text('$h%', style: Hw.num(22, w: FontWeight.w700))),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double v;
  _RingPainter(this.v);
  @override
  void paint(Canvas c, Size s) {
    final r = min(s.width, s.height) / 2 - 8;
    final o = s.center(Offset.zero);
    final rect = Rect.fromCircle(center: o, radius: r);
    c.drawCircle(o, r, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 9
      ..color = Colors.white.withValues(alpha: .12));
    c.drawArc(rect, -pi / 2, 2 * pi * v.clamp(0.0, 1.0), false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 9
          ..strokeCap = StrokeCap.round
          ..shader = const SweepGradient(
            startAngle: -pi / 2,
            endAngle: pi * 1.5,
            colors: [Color(0xFF8FD3FF), Color(0xFF4F8DFF)],
          ).createShader(rect));
  }

  @override
  bool shouldRepaint(_RingPainter o) => o.v != v;
}

/// Feels like + why, with a slider showing actual vs. felt temperature.
class FeelsTile extends StatelessWidget {
  final Forecast f;
  const FeelsTile({super.key, required this.f});
  @override
  Widget build(BuildContext context) {
    final c = f.current;
    return Tile(
      title: S.t('feels'),
      icon: Icons.thermostat_rounded,
      note: Insights.feelsReason(f),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FittedBox(child: Text(Units.tempRaw(c.feelsLike), textDirection: TextDirection.ltr, style: Hw.num(44, w: FontWeight.w300))),
          ),
        ),
        SizedBox(
          height: 16,
          child: CustomPaint(painter: _FeelsBar(c.temp, c.feelsLike, _rtl(context))),
        ),
        const SizedBox(height: 4),
        Text('${S.t('actual')} ${Units.temp(c.temp)}', style: Hw.t(12.5, c: Hw.faint)),
      ]),
    );
  }
}

class _FeelsBar extends CustomPainter {
  final double actual, feels;
  final bool rtl;
  _FeelsBar(this.actual, this.feels, this.rtl);
  @override
  void paint(Canvas c, Size s) {
    final lo = min(actual, feels) - 6, hi = max(actual, feels) + 6;
    double x(double v) {
      final f = (v - lo) / (hi - lo) * s.width;
      return rtl ? s.width - f : f;
    }

    final y = s.height / 2;
    final rect = Rect.fromLTWH(0, y - 3, s.width, 6);
    c.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(3)),
        Paint()
          ..shader = LinearGradient(
            colors: rtl ? [Hw.tempColor(hi), Hw.tempColor(lo)] : [Hw.tempColor(lo), Hw.tempColor(hi)],
          ).createShader(rect));
    c.drawCircle(Offset(x(actual), y), 5,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Colors.white);
    c.drawCircle(Offset(x(feels), y), 7, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_FeelsBar o) => true;
}

/// Clouds & visibility bars with a plain-language word.
class CloudsTile extends StatelessWidget {
  final Forecast f;
  const CloudsTile({super.key, required this.f});

  static String visWord(double m, int code) {
    if (Wmo.sky(code) == Sky.fog || m < 1000) return S.t('visFog');
    if (m < 5000) return S.t('visHaze');
    if (m < 20000) return S.t('visGood');
    return S.t('visClear');
  }

  @override
  Widget build(BuildContext context) {
    final cl = f.current.cloudCover;
    final vis = f.hours.isNotEmpty ? f.hours.first.visibility : 10000.0;
    Widget bar(String label, String value, double v) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Hw.t(13.5, c: Hw.soft))),
            Text(value, style: Hw.t(14, w: FontWeight.w700)),
          ]),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: v.clamp(0.0, 1.0),
              minHeight: 7,
              backgroundColor: Colors.white.withValues(alpha: .12),
              valueColor: const AlwaysStoppedAnimation(Color(0xFFDCE6F5)),
            ),
          ),
        ]);
    return Tile(
      title: S.t('cloudsVis'),
      icon: Icons.cloud_rounded,
      note: visWord(vis, f.current.code),
      body: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        bar(S.t('clouds'), Units.pct(cl), cl / 100),
        const SizedBox(height: 14),
        bar(S.t('visibility'), Units.visibility(vis), vis / 20000),
      ]),
    );
  }
}

/// UV index with its colour bar.
class UvTile extends StatelessWidget {
  final Forecast f;
  const UvTile({super.key, required this.f});
  @override
  Widget build(BuildContext context) {
    final now = f.hours.isNotEmpty ? f.hours.first.uv : 0.0;
    final maxUv = f.days.first.uvMax;
    return Tile(
      title: S.t('uv'),
      icon: Icons.wb_sunny_rounded,
      note: 'max ${Units.num0(maxUv)} · ${S.t('uvIfClear')}',
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisAlignment: MainAxisAlignment.center, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('${now.round()}', style: Hw.num(40, w: FontWeight.w400, h: 1)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(Insights.uvLabel(now),
                maxLines: 1, overflow: TextOverflow.ellipsis, style: Hw.t(16, w: FontWeight.w700)),
          ),
        ]),
        const SizedBox(height: 14),
        SizedBox(height: 14, child: CustomPaint(painter: _UvBar(now / 11, _rtl(context)))),
      ]),
    );
  }
}

class _UvBar extends CustomPainter {
  final double v;
  final bool rtl;
  _UvBar(this.v, this.rtl);
  @override
  void paint(Canvas c, Size s) {
    final y = s.height / 2;
    final rect = Rect.fromLTWH(0, y - 3, s.width, 6);
    const cols = [Color(0xFF6BD66B), Color(0xFFFFE15A), Color(0xFFFFA142), Color(0xFFFF5A5A), Color(0xFFB57CFF)];
    c.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(3)),
        Paint()..shader = LinearGradient(colors: rtl ? cols.reversed.toList() : cols).createShader(rect));
    final f = v.clamp(0.0, 1.0) * s.width;
    c.drawCircle(Offset(rtl ? s.width - f : f, y), 7, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_UvBar o) => o.v != v;
}

/// Air quality (when available).
class AirTile extends StatelessWidget {
  final AirQuality air;
  const AirTile({super.key, required this.air});
  @override
  Widget build(BuildContext context) {
    final col = Insights.aqiColor(air.aqi);
    return Tile(
      title: S.t('air'),
      icon: Icons.masks_rounded,
      note: '${S.t('dust')} ${Units.ltr('${air.dust.round()} µg/m³')} · PM2.5 ${Units.ltr('${air.pm25.round()}')}',
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisAlignment: MainAxisAlignment.center, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('${air.aqi}', style: Hw.num(40, w: FontWeight.w400, h: 1)),
          const SizedBox(width: 8),
          Text('AQI', style: Hw.t(13, c: Hw.faint).copyWith(fontFamily: Hw.numFamily)),
        ]),
        const SizedBox(height: 6),
        Text(Insights.aqiLabel(air.aqi),
            maxLines: 2, overflow: TextOverflow.ellipsis, style: Hw.t(15, w: FontWeight.w700, c: col)),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: (air.aqi / 300).clamp(0.0, 1.0),
            minHeight: 7,
            backgroundColor: Colors.white.withValues(alpha: .12),
            valueColor: AlwaysStoppedAnimation(col),
          ),
        ),
      ]),
    );
  }
}

/// Precipitation: next 24 h bars, total and the 2-hour nowcast sentence.
class PrecipCard extends StatelessWidget {
  final Forecast f;
  const PrecipCard({super.key, required this.f});
  @override
  Widget build(BuildContext context) {
    final hs = f.hours.take(24).toList();
    final total = hs.fold<double>(0, (a, h) => a + h.rain);
    final peak = hs.isEmpty ? 0 : hs.map((h) => h.rainChance).reduce(max);
    final nc = Insights.nowcastText(f);
    return GlassCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        CardTitle(S.t('precip'), icon: Icons.umbrella_rounded),
        const SizedBox(height: 8),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(Units.mm(total), style: Hw.num(30, w: FontWeight.w500)),
          const SizedBox(width: 10),
          Expanded(
            child: Text('${S.t('precip24')} · ${S.t('rainChance')} ${Units.pct(peak)}${f.estimated ? '≈' : ''}',
                style: Hw.t(13.5, c: Hw.soft)),
          ),
        ]),
        const SizedBox(height: 12),
        SizedBox(height: 70, child: CustomPaint(painter: _PrecipBars(hs, _rtl(context)))),
        const SizedBox(height: 6),
        if (hs.isNotEmpty)
          Row(children: [
            Text(S.t('now'), style: Hw.t(12, c: Hw.faint)),
            const Spacer(),
            Text(Units.hour(hs[hs.length ~/ 2].time), style: Hw.t(12, c: Hw.faint)),
            const Spacer(),
            Text(Units.hour(hs.last.time), style: Hw.t(12, c: Hw.faint)),
          ]),
        if (nc.isNotEmpty) ...[
          const SizedBox(height: 10),
          Row(children: [
            const Icon(Icons.radar_rounded, size: 18, color: Hw.rain),
            const SizedBox(width: 6),
            Expanded(child: Text('${S.t('nowcast')}: $nc', style: Hw.t(14, c: Hw.soft))),
          ]),
        ],
      ]),
    );
  }
}

class _PrecipBars extends CustomPainter {
  final List<HourPoint> hs;
  final bool rtl;
  _PrecipBars(this.hs, this.rtl);
  @override
  void paint(Canvas c, Size s) {
    if (hs.isEmpty) return;
    final maxMm = max(2.0, hs.map((h) => h.rain).reduce(max));
    final step = s.width / hs.length;
    c.drawLine(Offset(0, s.height), Offset(s.width, s.height),
        Paint()
          ..color = Colors.white.withValues(alpha: .15)
          ..strokeWidth = 1);
    for (int i = 0; i < hs.length; i++) {
      final h = hs[i];
      final v = max(h.rain / maxMm, h.rainChance / 100 * .25);
      final x = (rtl ? hs.length - 1 - i : i) * step + step * .2;
      final bh = max(3.0, v * s.height);
      c.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, s.height - bh, step * .6, bh), const Radius.circular(3)),
        Paint()..color = Hw.rain.withValues(alpha: h.rain > 0.05 ? .9 : .28),
      );
    }
  }

  @override
  bool shouldRepaint(_PrecipBars o) => o.hs != hs;
}

/// Weather warnings for the next days (only when there are any).
class AlertsCard extends StatelessWidget {
  final List<Alert> alerts;
  const AlertsCard({super.key, required this.alerts});
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0x33FFB300),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: const Color(0x66FFC94D)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        CardTitle(S.t('chAlerts'), icon: Icons.warning_amber_rounded),
        const SizedBox(height: 8),
        for (final a in alerts)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(a.icon, size: 22, color: const Color(0xFFFFD54F)),
              const SizedBox(width: 10),
              Expanded(child: Text(a.text, style: Hw.t(15.5, w: FontWeight.w600, h: 1.35))),
            ]),
          ),
      ]),
    );
  }
}

/// "Your day": farming, travel, outdoors.
class ActivitiesCard extends StatelessWidget {
  final Forecast f;
  const ActivitiesCard({super.key, required this.f});
  @override
  Widget build(BuildContext context) {
    final acts = Insights.activities(f);
    Color col(Rating r) => switch (r) {
          Rating.good => const Color(0xFF6BD66B),
          Rating.fair => const Color(0xFFFFC75A),
          Rating.bad => const Color(0xFFFF6B6B),
        };
    String word(Rating r) => S.t(switch (r) { Rating.good => 'good', Rating.fair => 'fair', Rating.bad => 'bad' });
    return GlassCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        CardTitle(S.t('activities'), icon: Icons.today_rounded),
        const SizedBox(height: 6),
        for (final a in acts)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: col(a.rating).withValues(alpha: .18), shape: BoxShape.circle),
                child: Icon(a.icon, color: col(a.rating), size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(a.title, style: Hw.t(15.5, w: FontWeight.w700)),
                  Text(a.reason, style: Hw.t(13.5, c: Hw.soft)),
                ]),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: col(a.rating).withValues(alpha: .22), borderRadius: BorderRadius.circular(10)),
                child: Text(word(a.rating), style: Hw.t(13, w: FontWeight.w700, c: col(a.rating))),
              ),
            ]),
          ),
      ]),
    );
  }
}

/// Button card that opens the Afghanistan weather map.
class MapCard extends StatelessWidget {
  final VoidCallback onTap;
  const MapCard({super.key, required this.onTap});
  @override
  Widget build(BuildContext context) {
    return GlassCard(
      onTap: onTap,
      child: Row(children: [
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(color: Hw.accent.withValues(alpha: .22), borderRadius: BorderRadius.circular(16)),
          child: const Icon(Icons.map_rounded, color: Colors.white, size: 30),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(S.t('mapBtn'), style: Hw.t(17, w: FontWeight.w700)),
            Text(S.t('mapHint'), style: Hw.t(13.5, c: Hw.soft)),
          ]),
        ),
        const Icon(Icons.chevron_right_rounded, color: Hw.soft, size: 30), // mirrors itself in RTL
      ]),
    );
  }
}


/// Button card that opens the rain radar.
class RadarCard extends StatelessWidget {
  final VoidCallback onTap;
  final bool wet;
  const RadarCard({super.key, required this.onTap, this.wet = false});
  @override
  Widget build(BuildContext context) {
    return GlassCard(
      onTap: onTap,
      child: Row(children: [
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [Color(0xFF2F7BFF), Color(0xFF39C6E8)]),
            borderRadius: BorderRadius.circular(16),
          ),
          child: const Icon(Icons.radar_rounded, color: Colors.white, size: 30),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(child: Text(S.t('radar'), style: Hw.t(17, w: FontWeight.w700))),
              if (wet) ...[
                const SizedBox(width: 8),
                Container(width: 8, height: 8, decoration: const BoxDecoration(color: Hw.rain, shape: BoxShape.circle)),
              ],
            ]),
            Text(S.t('radarSub'), style: Hw.t(13.5, c: Hw.soft)),
          ]),
        ),
        const Icon(Icons.chevron_right_rounded, color: Hw.soft, size: 30),
      ]),
    );
  }
}
