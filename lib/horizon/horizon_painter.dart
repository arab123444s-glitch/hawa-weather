import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../utils/insights.dart';
import '../utils/strings.dart';
import '../utils/units.dart';
import 'horizon_model.dart';

/// Small cache so labels are laid out once, not every frame.
class _Labels {
  static final Map<String, TextPainter> _m = {};
  static TextPainter get(String text, TextStyle style, TextDirection dir) {
    if (HorizonPainter.fontFamily != null) style = style.copyWith(fontFamily: HorizonPainter.fontFamily);
    final k = '$text|${style.fontSize}|${style.fontWeight}|${style.color?.toARGB32()}|$dir';
    final hit = _m[k];
    if (hit != null) return hit;
    if (_m.length > 400) _m.clear();
    return _m[k] = TextPainter(text: TextSpan(text: text, style: style), textDirection: dir)..layout();
  }
}

const _shadow = [Shadow(color: Color(0xAA000000), blurRadius: 6), Shadow(color: Color(0x66000000), blurRadius: 2)];

/// Static layer: sky, sun path, land (= temperature), labels, lens.
/// Repaints only when scrolled or when data / language / time format change.
class HorizonPainter extends CustomPainter {
  /// Font for canvas labels; null = platform default (set only by preview tests).
  static String? fontFamily;

  final HorizonModel m;
  final HorizonController c;
  final HLayout layout;
  final double lensFrac;
  final bool rtl;
  final String fmt; // language + clock, so labels repaint when they change
  HorizonPainter(this.m, this.c, this.layout, {required this.lensFrac, required this.rtl, required this.fmt})
      : super(repaint: c);

  @override
  void paint(Canvas canvas, Size size) {
    final g = HGeom(size, size.width * lensFrac, c.scroll, c.pxPerHour, rtl, layout);
    final (lo, hi) = g.visible(m.n);
    final rect = Offset.zero & size;
    final dir = rtl ? TextDirection.rtl : TextDirection.ltr;

    // ---- Sky: horizontal gradient of top colours, blended into horizon colours.
    final stops = <double>[];
    final tops = <Color>[];
    final hors = <Color>[];
    final x0 = g.x(lo.toDouble()), x1 = g.x(hi.toDouble());
    final span = (x1 - x0).abs() < 1 ? 1.0 : (x1 - x0);
    for (int i = lo; i <= hi; i++) {
      final xi = g.x(i.toDouble());
      stops.add(((xi - x0) / span).clamp(0.0, 1.0));
      tops.add(m.skyTop[i]);
      hors.add(m.skyHorizon[i]);
    }
    if (tops.length == 1) {
      tops.add(tops.first);
      hors.add(hors.first);
      stops
        ..clear()
        ..addAll([0, 1]);
    }
    final from = Offset(x0, 0), to = Offset(x0 + span, 0);
    canvas.drawRect(rect, Paint()..shader = ui.Gradient.linear(from, to, tops, stops));
    canvas.saveLayer(rect, Paint());
    canvas.drawRect(rect, Paint()..shader = ui.Gradient.linear(from, to, hors, stops));
    canvas.drawRect(
        rect,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = ui.Gradient.linear(Offset(0, layout.skyTop), Offset(0, g.horizonY + 30),
              const [Color(0x00000000), Color(0xFF000000)]));
    canvas.restore();
    // Soft dark veil at the very top so the header text is always readable.
    canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width, layout.skyTop + 40),
        Paint()
          ..shader = ui.Gradient.linear(Offset.zero, Offset(0, layout.skyTop + 40),
              const [Color(0x66000000), Color(0x33000000), Color(0x00000000)], const [0, 0.6, 1]));

    // ---- Sun path (dotted arcs in data space)
    final arcPaint = Paint()..color = const Color(0x44FFFFFF);
    for (final (r, s) in m.sunArcs) {
      if (s < lo - 2 || r > hi + 2) continue;
      _dashedArc(canvas, g, r, s, g.sunPeakY, arcPaint);
    }

    // ---- Land coloured by temperature
    final ridge = _curve(g, m.temp, lo, hi);
    final ends = _ends(g, lo, hi);
    final fill = Path.from(ridge)
      ..lineTo(ends.$2, size.height)
      ..lineTo(ends.$1, size.height)
      ..close();
    final tcols = [for (int i = lo; i <= hi; i++) HorizonModel.tempColor(m.temp[i])];
    if (tcols.length == 1) tcols.add(tcols.first);
    canvas.drawPath(fill, Paint()..shader = ui.Gradient.linear(from, to, tcols, stops));
    canvas.drawPath(
        fill,
        Paint()
          ..shader = ui.Gradient.linear(Offset(0, g.ridgeTop), Offset(0, g.labelY - 6), [
            const Color(0x22000000),
            const Color(0xCC071030),
          ]));
    final nightShade = [for (int i = lo; i <= hi; i++) Color.fromRGBO(4, 8, 30, (1 - m.light[i]) * 0.4)];
    if (nightShade.length == 1) nightShade.add(nightShade.first);
    canvas.drawPath(fill, Paint()..shader = ui.Gradient.linear(from, to, nightShade, stops));
    canvas.drawPath(
        ridge,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..strokeJoin = StrokeJoin.round
          ..color = Colors.white);
    // Solid dark band under the labels: readable in sunlight.
    canvas.drawRect(Rect.fromLTRB(0, g.labelY - 8, size.width, size.height), Paint()..color = const Color(0xE6081236));

    final taken = <Rect>[];
    bool place(TextPainter tp, Offset o, {bool force = false}) {
      final r = (o & tp.size).inflate(3);
      if (!force && taken.any((t) => t.overlaps(r))) return false;
      taken.add(r);
      tp.paint(canvas, o);
      return true;
    }

    // ---- Lens: a beam of light with a bead on the land (reserved first so nothing covers it)
    final lx = g.lensScreenX;
    final lh = c.lensHour;
    final ly = g.yOfTemp(m.lerpAt(m.temp, lh), m.tMin, m.tMax);
    taken.add(Rect.fromCircle(center: Offset(lx, ly), radius: 14));

    // ---- Day separators at midnight
    final mid = Paint()
      ..color = const Color(0x77FFFFFF)
      ..strokeWidth = 1.2;
    for (final i in m.midnights) {
      if (i < lo || i > hi) continue;
      final x = g.x(i.toDouble());
      final y = g.yOfTemp(m.temp[i], m.tMin, m.tMax);
      canvas.drawLine(Offset(x, y + 4), Offset(x, size.height), mid);
    }

    // ---- "Now" marker
    final nx = g.x(m.nowOffset);
    if (nx > -20 && nx < size.width + 20 && (nx - lx).abs() > 24) {
      final ny = g.yOfTemp(m.lerpAt(m.temp, m.nowOffset), m.tMin, m.tMax);
      final p = Paint()
        ..color = const Color(0xCCFFFFFF)
        ..strokeWidth = 1.5;
      for (double y = ny + 6; y < g.labelY - 8; y += 6) {
        canvas.drawLine(Offset(nx, y), Offset(nx, y + 3), p);
      }
      canvas.drawCircle(Offset(nx, ny), 4, Paint()..color = Colors.white);
      final tp = _Labels.get(S.t('now'),
          const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w800, shadows: _shadow), dir);
      place(tp, Offset(nx - tp.width / 2, ny + 8));
    }

    // ---- Daily high & low flags
    const hiStyle = TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800, shadows: _shadow);
    const loStyle = TextStyle(color: Color(0xFFE4EEFF), fontSize: 14, fontWeight: FontWeight.w700, shadows: _shadow);
    for (final i in m.peaks) {
      if (i < lo || i > hi) continue;
      final p = Offset(g.x(i.toDouble()), g.yOfTemp(m.temp[i], m.tMin, m.tMax));
      final tp = _Labels.get(Units.tempRaw(m.temp[i]), hiStyle, TextDirection.ltr);
      if (place(tp, Offset(p.dx - tp.width / 2, p.dy - tp.height - 7))) canvas.drawCircle(p, 3.5, Paint()..color = Colors.white);
    }
    for (final i in m.valleys) {
      if (i < lo || i > hi) continue;
      final p = Offset(g.x(i.toDouble()), g.yOfTemp(m.temp[i], m.tMin, m.tMax));
      final tp = _Labels.get(Units.tempRaw(m.temp[i]), loStyle, TextDirection.ltr);
      if (place(tp, Offset(p.dx - tp.width / 2, p.dy + 7))) canvas.drawCircle(p, 3, Paint()..color = Colors.white70);
    }

    // ---- Hour labels: a tick every hour, a label every 2 hours (3 when tight)
    const hourStyle = TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w700);
    final tick = Paint()
      ..color = const Color(0x99FFFFFF)
      ..strokeWidth = 1.2;
    final step = c.pxPerHour >= 50 ? 2 : 3;
    final hourRects = <Rect>[];
    for (int i = lo; i <= hi; i++) {
      final t = m.at(i).time;
      final x = g.x(i.toDouble());
      if (x < -40 || x > size.width + 40) continue;
      canvas.drawLine(Offset(x, g.labelY - 8), Offset(x, g.labelY - 3), tick);
      if (t.hour % step != 0) continue;
      final tp = _Labels.get(Units.hour(t), hourStyle, dir);
      final r = Rect.fromLTWH(x - tp.width / 2, g.labelY, tp.width, tp.height).inflate(4);
      if (hourRects.any((o) => o.overlaps(r))) continue;
      hourRects.add(r);
      tp.paint(canvas, Offset(x - tp.width / 2, g.labelY));
    }

    // ---- Day names: one per visible day, centred in its visible part
    const dayStyle = TextStyle(color: Color(0xFF14206A), fontSize: 14, fontWeight: FontWeight.w800);
    final starts = [0, ...m.midnights, m.n];
    for (int k = 0; k + 1 < starts.length; k++) {
      final a = starts[k], b = starts[k + 1];
      if (b < lo || a > hi + 1) continue;
      final xa = g.x(a.toDouble()), xb = g.x(b.toDouble());
      final left = max(min(xa, xb), 0.0), right = min(max(xa, xb), size.width);
      final tp = _Labels.get(Insights.dayName(m.at(a).time, m.f), dayStyle, dir);
      final need = tp.width + 20;
      if (right - left < need) continue;
      final cx = (left + right) / 2;
      final r = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(cx, layout.dayY + tp.height / 2), width: need, height: tp.height + 6),
          const Radius.circular(12));
      canvas.drawRRect(r, Paint()..color = const Color(0xF2FFFFFF));
      tp.paint(canvas, Offset(cx - tp.width / 2, layout.dayY));
    }

    // ---- Lens beam & bead (on top)
    canvas.drawRect(
        Rect.fromLTWH(lx - 14, layout.skyTop, 28, g.labelY - 8 - layout.skyTop),
        Paint()
          ..shader = ui.Gradient.linear(Offset(lx - 14, 0), Offset(lx + 14, 0),
              const [Color(0x00FFFFFF), Color(0x1AFFFFFF), Color(0x00FFFFFF)], const [0, 0.5, 1]));
    canvas.drawLine(
        Offset(lx, layout.skyTop),
        Offset(lx, g.labelY - 8),
        Paint()
          ..shader = ui.Gradient.linear(Offset(0, layout.skyTop), Offset(0, g.labelY),
              const [Color(0x00FFFFFF), Color(0xCCFFFFFF), Color(0x55FFFFFF)], const [0, 0.55, 1])
          ..strokeWidth = 1.6);
    final tc = HorizonModel.tempColor(m.lerpAt(m.temp, lh));
    canvas.drawCircle(Offset(lx, ly), 12, Paint()..color = tc.withValues(alpha: 0.5));
    canvas.drawCircle(Offset(lx, ly), 7, Paint()..color = Colors.white);
    canvas.drawCircle(Offset(lx, ly), 4.5, Paint()..color = tc);
  }

  /// Screen x where the land starts/ends (extended flat to the screen edges).
  (double, double) _ends(HGeom g, int lo, int hi) {
    final a = lo == 0 ? (rtl ? g.w + 4 : -4.0) : g.x(lo.toDouble());
    final b = hi == m.n - 1 ? (rtl ? -4.0 : g.w + 4) : g.x(hi.toDouble());
    return (a, b);
  }

  Path _curve(HGeom g, List<double> series, int lo, int hi) {
    final pts = [
      for (int i = lo; i <= hi; i++) Offset(g.x(i.toDouble()), g.yOfTemp(series[i], m.tMin, m.tMax))
    ];
    final ends = _ends(g, lo, hi);
    if (pts.isNotEmpty && lo == 0) pts.insert(0, Offset(ends.$1, pts.first.dy));
    if (pts.isNotEmpty && hi == m.n - 1) pts.add(Offset(ends.$2, pts.last.dy));
    final path = Path();
    if (pts.isEmpty) return path;
    path.moveTo(pts.first.dx, pts.first.dy);
    if (pts.length == 1) {
      path.lineTo(pts.first.dx + 1, pts.first.dy);
      return path;
    }
    for (int i = 0; i < pts.length - 1; i++) {
      final p0 = i > 0 ? pts[i - 1] : pts[i];
      final p1 = pts[i];
      final p2 = pts[i + 1];
      final p3 = i + 2 < pts.length ? pts[i + 2] : p2;
      final c1 = p1 + (p2 - p0) / 6;
      final c2 = p2 - (p3 - p1) / 6;
      path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
    }
    return path;
  }

  void _dashedArc(Canvas canvas, HGeom g, double r, double s, double peakY, Paint p) {
    final steps = max(12, ((s - r) * g.pxPerHour / 10).round());
    for (int k = 0; k <= steps; k++) {
      final t = k / steps;
      final h = r + (s - r) * t;
      final pt = Offset(g.x(h), g.horizonY - (g.horizonY - peakY) * sin(pi * t));
      canvas.drawCircle(pt, 1.3, p);
    }
  }

  @override
  bool shouldRepaint(covariant HorizonPainter old) =>
      old.m != m || old.rtl != rtl || old.lensFrac != lensFrac || old.layout != layout || old.fmt != fmt || old.c != c;
}

/// Living layer: sun/moon, drifting clouds, rain, snow, lightning, fog, stars, wind in the grass.
class WeatherFxPainter extends CustomPainter {
  final HorizonModel m;
  final HorizonController c;
  final Animation<double> clock; // 0..1 over 20 s
  final HLayout layout;
  final double lensFrac;
  final bool rtl;
  WeatherFxPainter(this.m, this.c, this.clock, this.layout, {required this.lensFrac, required this.rtl})
      : super(repaint: Listenable.merge([c, clock]));

  static double _hash(int i, int k) {
    final v = sin(i * 12.9898 + k * 78.233) * 43758.5453;
    return v - v.floorToDouble();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final g = HGeom(size, size.width * lensFrac, c.scroll, c.pxPerHour, rtl, layout);
    final (lo, hi) = g.visible(m.n, margin: 1);
    final t = clock.value * 20; // seconds
    final px = c.pxPerHour;
    final stride = max(1, (36 / px).ceil()); // fewer items when zoomed out

    // ---- Stars over clear nights
    final star = Paint();
    for (int i = lo; i <= hi; i++) {
      if (m.light[i] > 0.12 || m.cloud[i] > 0.5) continue;
      if (px < 12 && i % 3 != 0) continue;
      final count = px >= 30 ? 3 : 1;
      for (int k = 0; k < count; k++) {
        final sx = g.x(i + _hash(i, k) - 0.5);
        final sy = layout.skyTop + (g.ridgeTop - layout.skyTop) * (0.05 + 0.8 * _hash(i, k + 7));
        final tw = 0.35 + 0.65 * (0.5 + 0.5 * sin(t * 1.7 + i * 3.1 + k));
        star.color = Colors.white.withValues(alpha: 0.75 * tw * (1 - m.cloud[i]));
        canvas.drawCircle(Offset(sx, sy), 0.9 + _hash(i, k + 3) * 0.9, star);
      }
    }

    // ---- Sun or moon riding its arc at the lens
    final lh = c.lensHour;
    var drawn = false;
    for (final (r, s) in m.sunArcs) {
      if (lh >= r && lh <= s) {
        final f = (lh - r) / (s - r);
        final p = Offset(g.lensScreenX, g.horizonY - (g.horizonY - g.sunPeakY) * sin(pi * f));
        final dim = 1 - m.lerpAt(m.cloud, lh) * 0.6;
        canvas.drawCircle(p, 30, Paint()..color = const Color(0xFFFFC85A).withValues(alpha: 0.16 * dim));
        canvas.drawCircle(p, 21, Paint()..color = const Color(0xFFFFD27A).withValues(alpha: 0.30 * dim));
        canvas.drawCircle(
            p,
            15,
            Paint()
              ..shader = ui.Gradient.radial(p, 15, [const Color(0xFFFFF3C4), const Color(0xFFFFB347)])
              ..color = Colors.white.withValues(alpha: dim));
        drawn = true;
        break;
      }
    }
    if (!drawn && m.sunArcs.isNotEmpty) {
      // between sunset and next sunrise
      double a = -6, b = 6;
      for (int k = 0; k < m.sunArcs.length; k++) {
        final (_, s) = m.sunArcs[k];
        final nextR = k + 1 < m.sunArcs.length ? m.sunArcs[k + 1].$1 : s + 11;
        if (lh > s && lh < nextR) {
          a = s;
          b = nextR;
          break;
        }
        if (k == 0 && lh < m.sunArcs[0].$1) {
          a = m.sunArcs[0].$1 - 11;
          b = m.sunArcs[0].$1;
        }
      }
      final f = ((lh - a) / (b - a)).clamp(0.0, 1.0);
      final p = Offset(g.lensScreenX, g.horizonY - (g.horizonY - (g.sunPeakY + 20)) * sin(pi * f));
      final dim = 1 - m.lerpAt(m.cloud, lh) * 0.7;
      canvas.drawCircle(p, 24, Paint()..color = const Color(0xFFDCE3FF).withValues(alpha: 0.10 * dim));
      canvas.drawCircle(p, 13, Paint()..color = const Color(0xFFF1EEFF).withValues(alpha: 0.95 * dim));
      canvas.drawCircle(p.translate(rtl ? -5 : 5, -3), 11.5, Paint()..color = m.colorAt(m.skyTop, lh));
    }

    // ---- Clouds (drift slowly with time)
    final cloudPaint = Paint();
    for (int i = lo - (lo % stride); i <= hi; i += stride) {
      if (i < 0) continue;
      final cv = m.cloud[i];
      if (cv < 0.22) continue;
      final dark = m.kind[i] == Precip.storm || m.kind[i] == Precip.rain;
      final base = dark ? const Color(0xFF9AA4B5) : Colors.white;
      final night = 1 - m.light[i];
      final col = Color.lerp(base, const Color(0xFF3A4260), night * 0.7)!;
      final drift = sin(t * 0.12 + i) * px * 0.25;
      final cx = g.x(i.toDouble()) + drift;
      final cy = g.cloudY + (_hash(i, 1) - 0.5) * (g.ridgeTop - layout.skyTop) * 0.25;
      final sc = (0.5 + cv * 0.6) * min(1.4, max(0.7, px * stride / 46));
      cloudPaint.color = col.withValues(alpha: 0.14 + 0.26 * cv);
      for (int k = 0; k < 4; k++) {
        final ox = (k - 1.5) * 16 * sc;
        final oy = (k.isEven ? 0 : -9) * sc - _hash(i, k + 11) * 6 * sc;
        canvas.drawCircle(Offset(cx + ox, cy + oy), (14 + 7 * _hash(i, k + 5)) * sc, cloudPaint);
      }
    }

    // ---- Precipitation
    final rainP = Paint()
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round;
    final snowP = Paint();
    var flash = 0.0;
    for (int i = lo; i <= hi; i++) {
      final kind = m.kind[i];
      final it = m.intensity[i];
      if (kind == Precip.fog) {
        final y = g.yOfTemp(m.temp[i], m.tMin, m.tMax);
        final x = g.x(i.toDouble());
        for (int k = 0; k < 2; k++) {
          final ox = sin(t * 0.3 + i + k) * 10;
          canvas.drawRRect(
              RRect.fromRectAndRadius(
                  Rect.fromCenter(center: Offset(x + ox, y - 18 - k * 16), width: px * 1.4 + 30, height: 10),
                  const Radius.circular(6)),
              Paint()..color = Colors.white.withValues(alpha: 0.13));
        }
        continue;
      }
      if (it <= 0 || kind == Precip.none) continue;
      final top = g.cloudY + 8;
      final bottom = g.yOfTemp(m.temp[i], m.tMin, m.tMax) - 2;
      final per = max(1, (it * px / 7).round());
      final lean = m.windLean[i] * 9 * (rtl ? -1 : 1);
      for (int k = 0; k < per; k++) {
        final sx = g.x(i + _hash(i, k) - 0.5);
        if (kind == Precip.snow) {
          final ph = (t * 0.09 + _hash(i, k + 20)) % 1.0;
          final y = top + (bottom - top) * ph;
          final x = sx + sin(t * 1.3 + k + i) * 5 + lean * ph;
          snowP.color = Colors.white.withValues(alpha: 0.85);
          canvas.drawCircle(Offset(x, y), 1.6 + _hash(i, k + 2) * 1.4, snowP);
        } else {
          final ph = (t * 0.7 + _hash(i, k + 20)) % 1.0;
          final y = top + (bottom - top) * ph;
          rainP.color = const Color(0xFFBFE3FF).withValues(alpha: 0.55);
          canvas.drawLine(Offset(sx + lean * ph, y), Offset(sx + lean * ph + lean * 0.3, y + 11), rainP);
        }
      }
      if (kind == Precip.storm) {
        final phase = (t * 0.45 + _hash(i, 99) * 7) % 1.0;
        if (phase < 0.035) {
          flash = max(flash, 1 - phase / 0.035);
          _bolt(canvas, Offset(g.x(i.toDouble()), top), bottom, i);
        }
      }
    }
    if (flash > 0) {
      canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: 0.16 * flash));
    }

    // ---- Wind in the grass along the ridge (hours view only)
    if (px >= 30) {
      final grass = Paint()
        ..color = Colors.white.withValues(alpha: 0.5)
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round;
      for (int i = lo; i <= hi; i++) {
        final lean = m.windLean[i] * (rtl ? -1 : 1);
        final sway = sin(t * (1.5 + lean.abs() * 3) + i) * (0.08 + lean.abs() * 0.25);
        for (int k = 0; k < 2; k++) {
          final hx = i + (k == 0 ? -0.25 : 0.25);
          final x = g.x(hx);
          final y = g.yOfTemp(m.lerpAt(m.temp, hx), m.tMin, m.tMax) + 1;
          final a = (lean * 0.9 + sway);
          final len = 7.0 + 4 * _hash(i, k);
          canvas.drawLine(Offset(x, y), Offset(x + sin(a) * len, y - cos(a) * len), grass);
        }
      }
    }
  }

  void _bolt(Canvas canvas, Offset start, double bottom, int seed) {
    final p = Path()..moveTo(start.dx, start.dy);
    var x = start.dx, y = start.dy;
    int k = 0;
    while (y < bottom) {
      y += 12 + _hash(seed, k) * 10;
      x += (_hash(seed, k + 40) - 0.5) * 18;
      p.lineTo(x, min(y, bottom));
      k++;
    }
    canvas.drawPath(
        p,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..color = const Color(0xFFFFF6B0));
  }

  @override
  bool shouldRepaint(covariant WeatherFxPainter old) =>
      old.m != m || old.rtl != rtl || old.lensFrac != lensFrac || old.layout != layout;
}
