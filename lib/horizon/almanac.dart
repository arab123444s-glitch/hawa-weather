import 'dart:math';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import '../models/weather.dart';
import '../utils/insights.dart';
import '../utils/strings.dart';
import '../utils/units.dart';
import '../utils/wmo.dart';

/// Paper (day) or ink (night) palette for the almanac.
class AlmanacPalette {
  final Color bg;
  final Color ink;
  final Color soft;
  final Color rule;
  final Color accent;
  const AlmanacPalette(this.bg, this.ink, this.soft, this.rule, this.accent);
  static const day = AlmanacPalette(
      Color(0xFFF5F1E8), Color(0xFF131833), Color(0xFF5A5F78), Color(0x22131833), Color(0xFF245CFF));
  static const night = AlmanacPalette(
      Color(0xFF0D1230), Color(0xFFF1EEE6), Color(0xFFA9AEC8), Color(0x26F1EEE6), Color(0xFF8FB4FF));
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
      date = DateFormat.MMMMd(S.lang).format(now);
    } catch (_) {
      date = '${now.day}/${now.month}';
    }
    final h0 = f.hours.first;
    final rule = Divider(color: pal.rule, height: 1, thickness: 1);

    final statements = <Widget>[
      _Statement(pal, S.t('feels'), Units.temp(c.feelsLike), Wmo.text(c.code),
          _Glyph(pal, (cv, s) => _thermo(cv, s, c.feelsLike, pal))),
      _Statement(
          pal,
          S.t('wind'),
          Units.wind(c.windSpeed),
          '${S.f('windFrom', {'d': Insights.windDir(c.windDir)})} · ${S.t('gusts')} ${Units.wind(c.windGusts)}',
          _Compass(pal: pal, deg: c.windDir.toDouble(), speed: c.windSpeed)),
      _Statement(pal, S.t('humidity'), Units.pct(c.humidity), null,
          _Glyph(pal, (cv, s) => _drop(cv, s, c.humidity / 100, pal))),
      _Statement(pal, S.t('uv'), Units.num0(d.uvMax), Insights.uvLabel(d.uvMax),
          _Gauge(pal: pal, value: (d.uvMax / 11).clamp(0, 1), colors: const [Color(0xFF4CAF50), Color(0xFFFFD54F), Color(0xFFFF7043), Color(0xFFAB47BC)])),
      if (f.air != null)
        _Statement(
            pal,
            S.t('air'),
            Units.ltr('AQI ${f.air!.aqi}'),
            '${Insights.aqiLabel(f.air!.aqi)} · ${Units.ltr('PM2.5 ${f.air!.pm25.round()}')} · ${S.t('dust')} ${Units.ltr('${f.air!.dust.round()} µg/m³')}',
            _Gauge(pal: pal, value: (f.air!.aqi / 300).clamp(0, 1), colors: const [Color(0xFF4CAF50), Color(0xFFFFD54F), Color(0xFFFF9800), Color(0xFFF44336), Color(0xFF9C27B0)])),
      _Statement(pal, S.t('pressure'), Units.hPa(c.pressure), null,
          _Gauge(pal: pal, value: ((c.pressure - 970) / 70).clamp(0, 1), colors: [pal.soft, pal.accent])),
      _Statement(pal, S.t('visibility'), Units.visibility(h0.visibility), null,
          _Glyph(pal, (cv, s) => _eye(cv, s, (h0.visibility / 20000).clamp(0, 1), pal))),
      _Statement(
          pal,
          S.t('daylight'),
          '${Units.hm(d.sunrise)} – ${Units.hm(d.sunset)}',
          S.f('daylightVal', {'h': Units.num0(d.daylight.inHours), 'm': Units.num0(d.daylight.inMinutes % 60)}),
          _Glyph(pal, (cv, s) => _sunPath(cv, s, d, now, pal))),
    ];

    return Material(
      color: pal.bg,
      child: DefaultTextStyle.merge(
        style: TextStyle(color: pal.ink),
        child: ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(24, 10, 24, 32),
          children: [
            if (showHandle)
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(color: pal.rule, borderRadius: BorderRadius.circular(2)),
                ),
              ),
            Text('${S.t('almanac').toUpperCase()}  ·  ${S.weekdayLong(now)} $date',
                style: TextStyle(color: pal.soft, fontSize: 12, letterSpacing: 1.6, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text(f.place.display, style: TextStyle(color: pal.ink, fontSize: 30, fontWeight: FontWeight.w800, height: 1.1)),
            const SizedBox(height: 14),
            Text(Insights.summary(f),
                style: TextStyle(color: pal.ink, fontSize: 21, height: 1.45, fontWeight: FontWeight.w400)),
            if (alerts.isNotEmpty) ...[
              const SizedBox(height: 16),
              ...alerts.map((a) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(a.icon, color: const Color(0xFFE53935), size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                          child: Text(a.text,
                              style: const TextStyle(color: Color(0xFFE53935), fontWeight: FontWeight.w700, fontSize: 15))),
                    ]),
                  )),
            ],
            if (f.nowcast.isNotEmpty) ...[
              const SizedBox(height: 20),
              _Kicker(pal, S.t('nowcast')),
              const SizedBox(height: 6),
              Text(Insights.nowcastText(f), style: TextStyle(color: pal.ink, fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 10),
              SizedBox(height: 46, child: CustomPaint(painter: _RibbonPainter(f.nowcast, pal), size: Size.infinite)),
              const SizedBox(height: 4),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  Text(S.t('now'), style: TextStyle(color: pal.soft, fontSize: 11)),
                  Text('+1h', style: TextStyle(color: pal.soft, fontSize: 11)),
                  Text('+2h', style: TextStyle(color: pal.soft, fontSize: 11)),
                ]),
              ),
            ],
            const SizedBox(height: 18),
            rule,
            for (final s in statements) ...[s, rule],
            const SizedBox(height: 22),
            _Kicker(pal, S.t('activities')),
            const SizedBox(height: 4),
            ...Insights.activities(f).map((a) {
              final color = a.rating == Rating.good
                  ? const Color(0xFF2E9E5B)
                  : a.rating == Rating.fair
                      ? const Color(0xFFE0A400)
                      : const Color(0xFFE53935);
              final label = S.t(a.rating == Rating.good ? 'good' : a.rating == Rating.fair ? 'fair' : 'bad');
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Row(children: [
                  Icon(a.icon, color: pal.ink, size: 24),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(a.title, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700, fontSize: 15)),
                      Text(a.reason, style: TextStyle(color: pal.soft, fontSize: 13)),
                    ]),
                  ),
                  Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: 16)),
                ]),
              );
            }),
            const SizedBox(height: 22),
            Text(
              '${S.t('updated')}: ${Units.hm(f.fetchedAt)}  ·  ${S.t('source')}',
              style: TextStyle(color: pal.soft, fontSize: 11),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _Kicker extends StatelessWidget {
  final AlmanacPalette pal;
  final String text;
  const _Kicker(this.pal, this.text);
  @override
  Widget build(BuildContext context) => Text(text.toUpperCase(),
      style: TextStyle(color: pal.soft, fontSize: 12, letterSpacing: 1.4, fontWeight: FontWeight.w700));
}

/// One line of the almanac: label, big value, phrase — and an instrument glyph.
class _Statement extends StatelessWidget {
  final AlmanacPalette pal;
  final String label;
  final String value;
  final String? phrase;
  final Widget glyph;
  const _Statement(this.pal, this.label, this.value, this.phrase, this.glyph);

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$label $value ${phrase ?? ''}',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: TextStyle(color: pal.soft, fontSize: 13, fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(value,
                  style: TextStyle(
                      color: pal.ink,
                      fontSize: 30,
                      fontWeight: FontWeight.w300,
                      height: 1.15,
                      fontFeatures: const [FontFeature.tabularFigures()])),
              if (phrase != null && phrase!.isNotEmpty)
                Text(phrase!, style: TextStyle(color: pal.soft, fontSize: 13, height: 1.35)),
            ]),
          ),
          const SizedBox(width: 12),
          SizedBox(width: 62, height: 62, child: glyph),
        ]),
      ),
    );
  }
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
