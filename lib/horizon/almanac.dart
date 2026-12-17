import 'dart:math';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import '../models/weather.dart';
import '../utils/insights.dart';
import '../utils/strings.dart';
import '../utils/units.dart';

/// Paper (day) or ink (night) palette for the almanac.
class AlmanacPalette {
  final Color bg;
  final Color ink;
  final Color soft;
  final Color rule;
  final Color accent;
  const AlmanacPalette(this.bg, this.ink, this.soft, this.rule, this.accent);
  static const day = AlmanacPalette(
      Color(0xFFF5F1E8), Color(0xFF131833), Color(0xFF474C63), Color(0x33131833), Color(0xFF1F4FE0));
  static const night = AlmanacPalette(
      Color(0xFF0D1230), Color(0xFFF7F5F0), Color(0xFFC9CDE2), Color(0x33F1EEE6), Color(0xFF8FB4FF));
  static AlmanacPalette of(bool isDay) => isDay ? day : night;
}

/// The Almanac: an editorial page of weather statements instead of a tile grid.
class Almanac extends StatelessWidget {
  final Forecast f;
  final AlmanacPalette pal;
  final ScrollController? controller;
  final bool showHandle;
  const Almanac({super.key, required this.f, required this.pal, this.controller, this.showHandle = true});

  @override
  Widget build(BuildContext context) {
    final c = f.current;
    final d = f.days.first;
    final now = f.localNow;
    final alerts = Insights.alerts(f);
    String date;
    try {
      date = Units.latin(DateFormat.MMMMd(S.lang).format(now));
    } catch (_) {
      date = '${now.day}/${now.month}';
    }
    final h0 = f.hours.first;

    final cards = <Widget>[
      _Card(pal, Icons.thermostat_rounded, S.t('feels'), Units.temp(c.feelsLike), Insights.feelsReason(f),
          _Glyph(pal, (cv, s) => _thermo(cv, s, c.feelsLike, pal))),
      _Card(pal, Icons.air_rounded, S.t('wind'), Units.wind(c.windSpeed),
          '${S.f('windFrom', {'d': Insights.windDir(c.windDir)})}\n${S.t('gusts')} ${Units.wind(c.windGusts)}',
          _Compass(pal: pal, deg: c.windDir.toDouble(), speed: c.windSpeed)),
      _Card(pal, Icons.water_drop_rounded, S.t('humidity'), Units.pct(c.humidity),
          '${Insights.comfort(f)}\n${S.t('dewPoint')} ${Units.temp(Insights.dewPoint(f))}',
          _Glyph(pal, (cv, s) => _drop(cv, s, c.humidity / 100, pal))),
      _Card(pal, Icons.wb_sunny_rounded, S.t('uv'), Units.num0(d.uvMax), Insights.uvLabel(d.uvMax),
          _Gauge(pal: pal, value: (d.uvMax / 11).clamp(0, 1), colors: const [Color(0xFF4CAF50), Color(0xFFFFD54F), Color(0xFFFF7043), Color(0xFFAB47BC)])),
      _Card(pal, Icons.speed_rounded, S.t('pressure'), Units.hPa(c.pressure), Insights.pressureTrend(f),
          _Gauge(pal: pal, value: ((c.pressure - 970) / 70).clamp(0, 1), colors: [pal.soft, pal.accent])),
      _Card(pal, Icons.visibility_rounded, S.t('visibility'), Units.visibility(h0.visibility), null,
          _Glyph(pal, (cv, s) => _eye(cv, s, (h0.visibility / 20000).clamp(0, 1), pal))),
      if (f.air != null)
        _Card(
            pal,
            Icons.masks_rounded,
            S.t('air'),
            Units.ltr('AQI ${f.air!.aqi}'),
            '${Insights.aqiLabel(f.air!.aqi)}\n${S.t('dust')} ${Units.ltr('${f.air!.dust.round()} µg/m³')}',
            _Gauge(pal: pal, value: (f.air!.aqi / 300).clamp(0, 1), colors: const [Color(0xFF4CAF50), Color(0xFFFFD54F), Color(0xFFFF9800), Color(0xFFF44336), Color(0xFF9C27B0)])),
      _Card(
          pal,
          Icons.wb_twilight_rounded,
          S.t('daylight'),
          S.f('daylightVal', {'h': Units.num0(d.daylight.inHours), 'm': Units.num0(d.daylight.inMinutes % 60)}),
          '${S.t('sunrise')}: ${Units.hm(d.sunrise)}\n${S.t('sunset')}: ${Units.hm(d.sunset)}\n${Insights.daylightLeft(f)}',
          _Glyph(pal, (cv, s) => _sunPath(cv, s, d, now, pal)),
          smallValue: true),
      _Card(pal, Icons.nightlight_round, S.t('moon'), Insights.moonName(),
          S.f('moonLit', {'p': Units.pct(Insights.moonLit() * 100)}),
          _Glyph(pal, (cv, s) => _moon(cv, s, Insights.moonPhase(), pal)),
          smallValue: true),
    ];

    // Two cards per row.
    final grid = <Widget>[];
    for (int i = 0; i < cards.length; i += 2) {
      grid.add(Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: cards[i]),
            const SizedBox(width: 10),
            Expanded(child: i + 1 < cards.length ? cards[i + 1] : const SizedBox()),
          ]),
        ),
      ));
    }

    final activities = Insights.activities(f).map((a) {
      final color = a.rating == Rating.good
          ? const Color(0xFF1E8E4E)
          : a.rating == Rating.fair
              ? const Color(0xFFB07800)
              : const Color(0xFFD32F2F);
      final icon = a.rating == Rating.good
          ? Icons.check_circle_rounded
          : a.rating == Rating.fair
              ? Icons.remove_circle_rounded
              : Icons.cancel_rounded;
      final label = S.t(a.rating == Rating.good ? 'good' : a.rating == Rating.fair ? 'fair' : 'bad');
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          Icon(a.icon, color: pal.ink, size: 30),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(a.title, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w800, fontSize: 17)),
              Text(a.reason, style: TextStyle(color: pal.soft, fontSize: 15, height: 1.3)),
            ]),
          ),
          const SizedBox(width: 8),
          Column(children: [
            Icon(icon, color: color, size: 28),
            Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: 14)),
          ]),
        ]),
      );
    }).toList();

    return Material(
      color: pal.bg,
      child: DefaultTextStyle.merge(
        style: TextStyle(color: pal.ink),
        child: ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 32),
          children: [
            if (showHandle)
              Center(
                child: Container(
                  width: 44,
                  height: 5,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(color: pal.soft, borderRadius: BorderRadius.circular(3)),
                ),
              ),
            Text('${S.t('almanac')}  ·  ${S.weekdayLong(now)} $date',
                style: TextStyle(color: pal.soft, fontSize: 14, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(f.place.display, style: TextStyle(color: pal.ink, fontSize: 28, fontWeight: FontWeight.w800, height: 1.1)),
            const SizedBox(height: 10),
            Text(Insights.summary(f),
                style: TextStyle(color: pal.ink, fontSize: 18, height: 1.45, fontWeight: FontWeight.w500)),
            if (alerts.isNotEmpty) ...[
              const SizedBox(height: 12),
              ...alerts.map((a) => Container(
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                        color: const Color(0x22E53935), borderRadius: BorderRadius.circular(14)),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(a.icon, color: const Color(0xFFD32F2F), size: 24),
                      const SizedBox(width: 10),
                      Expanded(
                          child: Text(a.text,
                              style: const TextStyle(color: Color(0xFFD32F2F), fontWeight: FontWeight.w800, fontSize: 16))),
                    ]),
                  )),
            ],
            const SizedBox(height: 16),
            _Kicker(pal, S.t('activities')),
            ...activities,
            if (f.nowcast.isNotEmpty) ...[
              const SizedBox(height: 14),
              _Kicker(pal, S.t('nowcast')),
              const SizedBox(height: 4),
              Text(Insights.nowcastText(f), style: TextStyle(color: pal.ink, fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              SizedBox(height: 40, child: CustomPaint(painter: _RibbonPainter(f.nowcast, pal), size: Size.infinite)),
              const SizedBox(height: 4),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  Text(S.t('now'), style: TextStyle(color: pal.soft, fontSize: 13, fontWeight: FontWeight.w600)),
                  Text('+1h', style: TextStyle(color: pal.soft, fontSize: 13, fontWeight: FontWeight.w600)),
                  Text('+2h', style: TextStyle(color: pal.soft, fontSize: 13, fontWeight: FontWeight.w600)),
                ]),
              ),
            ],
            const SizedBox(height: 16),
            ...grid,
            const SizedBox(height: 12),
            Text(
              '${S.t('updated')}: ${Units.hm(f.fetchedAt)}  ·  ${S.t(f.source == 'met' ? 'sourceMet' : 'source')}'
              '${f.estimated ? '\n${S.t('estNote')}' : ''}',
              style: TextStyle(color: pal.soft, fontSize: 13),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

/// A compact card for the two-column grid: icon + label, big value, short note, small instrument.
class _Card extends StatelessWidget {
  final AlmanacPalette pal;
  final IconData icon;
  final String label;
  final String value;
  final String? phrase;
  final Widget glyph;
  final bool smallValue;
  const _Card(this.pal, this.icon, this.label, this.value, this.phrase, this.glyph, {this.smallValue = false});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$label $value ${phrase ?? ''}',
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        decoration: BoxDecoration(
          color: pal.ink.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: pal.rule),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, size: 18, color: pal.soft),
            const SizedBox(width: 6),
            Expanded(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: pal.soft, fontSize: 14, fontWeight: FontWeight.w700)),
            ),
          ]),
          const SizedBox(height: 6),
          Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(value,
                    style: TextStyle(
                        color: pal.ink,
                        fontSize: smallValue ? 19 : 25,
                        fontWeight: FontWeight.w700,
                        height: 1.15,
                        fontFeatures: const [FontFeature.tabularFigures()])),
              ),
            ),
            const SizedBox(width: 6),
            SizedBox(width: 40, height: 40, child: glyph),
          ]),
          if (phrase != null && phrase!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(phrase!, style: TextStyle(color: pal.soft, fontSize: 14, height: 1.3, fontWeight: FontWeight.w500)),
          ],
        ]),
      ),
    );
  }
}

class _Kicker extends StatelessWidget {
  final AlmanacPalette pal;
  final String text;
  const _Kicker(this.pal, this.text);
  @override
  Widget build(BuildContext context) =>
      Text(text, style: TextStyle(color: pal.ink, fontSize: 19, fontWeight: FontWeight.w800));
}

typedef _Draw = void Function(Canvas c, Size s);

class _Glyph extends StatelessWidget {
  final AlmanacPalette pal;
  final _Draw draw;
  const _Glyph(this.pal, this.draw);
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeOutCubic,
        builder: (_, v, __) => Opacity(opacity: v, child: CustomPaint(painter: _FnPainter(draw))),
      );
}

class _FnPainter extends CustomPainter {
  final _Draw draw;
  _FnPainter(this.draw);
  @override
  void paint(Canvas canvas, Size size) => draw(canvas, size);
  @override
  bool shouldRepaint(covariant _FnPainter old) => true;
}

void _thermo(Canvas c, Size s, double t, AlmanacPalette pal) {
  final col = t < 0
      ? const Color(0xFF6FA8FF)
      : t < 18
          ? const Color(0xFF3FBF9A)
          : t < 30
              ? const Color(0xFFFFA62B)
              : const Color(0xFFFF4F5E);
  final cx = s.width / 2;
  final tube = RRect.fromRectAndRadius(Rect.fromLTWH(cx - 6, 4, 12, s.height - 20), const Radius.circular(6));
  c.drawRRect(tube, Paint()..color = pal.rule);
  final level = ((t + 20) / 60).clamp(0.05, 1.0);
  final top = 4 + (s.height - 20) * (1 - level);
  c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(cx - 3.5, top, cx + 3.5, s.height - 14), const Radius.circular(4)),
      Paint()..color = col);
  c.drawCircle(Offset(cx, s.height - 11), 9, Paint()..color = col);
}

void _drop(Canvas c, Size s, double v, AlmanacPalette pal) {
  final w = s.width * 0.62, h = s.height * 0.86;
  final ox = (s.width - w) / 2, oy = (s.height - h) / 2;
  final p = Path()
    ..moveTo(ox + w / 2, oy)
    ..cubicTo(ox + w * 0.9, oy + h * 0.42, ox + w, oy + h * 0.6, ox + w, oy + h * 0.68)
    ..arcToPoint(Offset(ox, oy + h * 0.68), radius: Radius.circular(w / 2))
    ..cubicTo(ox, oy + h * 0.6, ox + w * 0.1, oy + h * 0.42, ox + w / 2, oy)
    ..close();
  c.drawPath(p, Paint()..color = pal.rule);
  c.save();
  c.clipPath(p);
  c.drawRect(Rect.fromLTRB(0, oy + h * (1 - v), s.width, s.height), Paint()..color = const Color(0xFF3D8BFF));
  c.restore();
  c.drawPath(
      p,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = pal.soft);
}

void _eye(Canvas c, Size s, double v, AlmanacPalette pal) {
  final paint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.6
    ..strokeCap = StrokeCap.round;
  for (int i = 0; i < 4; i++) {
    final y = s.height * (0.3 + i * 0.14);
    final len = s.width * (0.95 - i * 0.18) * (0.3 + 0.7 * v);
    paint.color = pal.ink.withValues(alpha: 0.8 - i * 0.17);
    c.drawLine(Offset((s.width - len) / 2, y), Offset((s.width + len) / 2, y), paint);
  }
}

void _sunPath(Canvas c, Size s, DayPoint d, DateTime now, AlmanacPalette pal) {
  final base = s.height * 0.78;
  final r = s.width * 0.44;
  final cx = s.width / 2;
  c.drawLine(Offset(0, base), Offset(s.width, base), Paint()..color = pal.soft..strokeWidth = 1);
  c.drawArc(Rect.fromCircle(center: Offset(cx, base), radius: r), pi, pi, false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = pal.soft.withValues(alpha: 0.6));
  final total = d.sunset.difference(d.sunrise).inMinutes;
  if (total <= 0) return;
  final f = (now.difference(d.sunrise).inMinutes / total).clamp(0.0, 1.0);
  final a = pi + pi * f;
  final p = Offset(cx + r * cos(a), base + r * sin(a));
  c.drawCircle(p, 6, Paint()..color = const Color(0xFFFFB02E));
}

/// Moon glyph: lit part grows from the right (waxing) and shrinks to the left (waning).
void _moon(Canvas c, Size s, int phase, AlmanacPalette pal) {
  final o = s.center(Offset.zero);
  final r = s.shortestSide / 2 - 3;
  c.drawCircle(o, r, Paint()..color = pal.rule);
  final lit = Paint()..color = const Color(0xFFF3E6B5);
  if (phase == 0) {
    c.drawCircle(o, r, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = pal.soft);
    return;
  }
  if (phase == 4) {
    c.drawCircle(o, r, lit);
    return;
  }
  // Terminator as an ellipse: width from the phase.
  final waxing = phase < 4;
  final k = [0.0, 0.5, 0.0, -0.5, 0.0, -0.5, 0.0, 0.5][phase]; // ellipse half-width factor
  final rect = Rect.fromCircle(center: o, radius: r);
  final half = Path()..addArc(rect, waxing ? -pi / 2 : pi / 2, pi);
  final ell = Rect.fromCenter(center: o, width: (2 * r * k).abs(), height: 2 * r);
  final p = Path();
  if (k > 0) {
    // crescent: half disc minus ellipse
    p.addPath(Path.combine(PathOperation.difference, half, Path()..addOval(ell)), Offset.zero);
  } else if (k < 0) {
    // gibbous: half disc plus ellipse
    p.addPath(Path.combine(PathOperation.union, half, Path()..addOval(ell)), Offset.zero);
  } else {
    p.addPath(half, Offset.zero);
  }
  c.drawPath(p, lit);
}

class _Gauge extends StatelessWidget {
  final AlmanacPalette pal;
  final double value;
  final List<Color> colors;
  const _Gauge({required this.pal, required this.value, required this.colors});
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value),
        duration: const Duration(milliseconds: 1100),
        curve: Curves.easeOutBack,
        builder: (_, v, __) => CustomPaint(painter: _GaugePainter(pal, v, colors)),
      );
}

class _GaugePainter extends CustomPainter {
  final AlmanacPalette pal;
  final double v;
  final List<Color> colors;
  _GaugePainter(this.pal, this.v, this.colors);
  @override
  void paint(Canvas c, Size s) {
    final rect = Rect.fromCircle(center: Offset(s.width / 2, s.height * 0.62), radius: s.width * 0.42);
    const start = pi * 0.8, sweep = pi * 1.4;
    c.drawArc(rect, start, sweep, false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..strokeCap = StrokeCap.round
          ..color = pal.rule);
    c.drawArc(
        rect,
        start,
        sweep * v.clamp(0.0, 1.0),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..strokeCap = StrokeCap.round
          ..shader = SweepGradient(
                  startAngle: start,
                  endAngle: start + sweep,
                  colors: colors.length > 1 ? colors : [colors.first, colors.first])
              .createShader(rect));
    final a = start + sweep * v.clamp(0.0, 1.0);
    final c0 = rect.center;
    c.drawCircle(Offset(c0.dx + cos(a) * rect.width / 2, c0.dy + sin(a) * rect.width / 2), 4.5, Paint()..color = pal.ink);
  }

  @override
  bool shouldRepaint(covariant _GaugePainter o) => o.v != v || o.pal != pal;
}

/// Wind compass: the needle swings in and keeps trembling with the wind speed.
class _Compass extends StatefulWidget {
  final AlmanacPalette pal;
  final double deg;
  final double speed;
  const _Compass({required this.pal, required this.deg, required this.speed});
  @override
  State<_Compass> createState() => _CompassState();
}

class _CompassState extends State<_Compass> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: widget.deg - 140, end: widget.deg),
        duration: const Duration(milliseconds: 1400),
        curve: Curves.elasticOut,
        builder: (_, d, __) => AnimatedBuilder(
          animation: _c,
          builder: (_, __) {
            final wobble = sin(_c.value * 2 * pi) * min(6.0, widget.speed / 8);
            return CustomPaint(painter: _CompassPainter(widget.pal, d + wobble));
          },
        ),
      );
}

class _CompassPainter extends CustomPainter {
  final AlmanacPalette pal;
  final double deg;
  _CompassPainter(this.pal, this.deg);
  @override
  void paint(Canvas c, Size s) {
    final o = s.center(Offset.zero);
    final r = s.shortestSide / 2 - 2;
    c.drawCircle(o, r, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = pal.soft);
    for (int i = 0; i < 12; i++) {
      final a = i * pi / 6;
      final p1 = o + Offset(sin(a), -cos(a)) * (r - (i % 3 == 0 ? 7 : 4));
      final p2 = o + Offset(sin(a), -cos(a)) * r;
      c.drawLine(p1, p2, Paint()..color = pal.soft..strokeWidth = 1);
    }
    final tp = TextPainter(
        text: TextSpan(text: S.direction(0), style: TextStyle(color: pal.soft, fontSize: 9, fontWeight: FontWeight.w700)),
        textDirection: TextDirection.ltr)
      ..layout();
    tp.paint(c, o + Offset(-tp.width / 2, -r + 8));
    // Arrow points where the wind blows TO (from + 180°).
    final a = (deg + 180) * pi / 180;
    final dir = Offset(sin(a), -cos(a));
    final perp = Offset(-dir.dy, dir.dx);
    final tip = o + dir * (r - 9);
    final tail = o - dir * (r - 12);
    final head = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo((tip - dir * 12 + perp * 6).dx, (tip - dir * 12 + perp * 6).dy)
      ..lineTo((tip - dir * 12 - perp * 6).dx, (tip - dir * 12 - perp * 6).dy)
      ..close();
    c.drawLine(tail, tip - dir * 8, Paint()
      ..color = pal.accent
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round);
    c.drawPath(head, Paint()..color = pal.accent);
    c.drawCircle(o, 3, Paint()..color = pal.ink);
  }

  @override
  bool shouldRepaint(covariant _CompassPainter o) => o.deg != deg || o.pal != pal;
}

/// Next-2-hours rain ribbon.
class _RibbonPainter extends CustomPainter {
  final List<double> v;
  final AlmanacPalette pal;
  _RibbonPainter(this.v, this.pal);
  @override
  void paint(Canvas c, Size s) {
    if (v.isEmpty) return;
    final mx = max(1.0, v.reduce(max));
    final base = s.height - 2;
    c.drawLine(Offset(0, base), Offset(s.width, base), Paint()..color = pal.rule..strokeWidth = 2);
    final p = Path()..moveTo(0, base);
    for (int i = 0; i < v.length; i++) {
      final x = v.length == 1 ? s.width / 2 : s.width * i / (v.length - 1);
      final y = base - (s.height - 6) * (v[i] / mx);
      p.lineTo(x, y);
    }
    p
      ..lineTo(s.width, base)
      ..close();
    c.drawPath(p, Paint()..color = const Color(0xFF3D8BFF).withValues(alpha: 0.75));
  }

  @override
  bool shouldRepaint(covariant _RibbonPainter o) => o.v != v || o.pal != pal;
}
