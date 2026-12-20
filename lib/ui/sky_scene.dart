import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:sensors_plus/sensors_plus.dart';
import '../models/weather.dart';
import '../utils/astro.dart';
import '../utils/wmo.dart';

/// What the animated sky shows.
@immutable
class SkyParams {
  final Sky sky;
  final bool day;
  final double cloud; // 0..1
  final double precip; // 0..1 intensity
  final double wind; // km/h
  final int windDir; // degrees, where the wind comes FROM
  final double moonAge; // 0..1 of the synodic month
  const SkyParams({
    this.sky = Sky.clear,
    this.day = false,
    this.cloud = 0.2,
    this.precip = 0,
    this.wind = 5,
    this.windDir = 270,
    this.moonAge = 0.5,
  });

  factory SkyParams.of(Forecast? f) {
    if (f == null) return const SkyParams();
    final c = f.current;
    final sky = Wmo.sky(c.code);
    var precip = Wmo.intensity(c.code);
    if (precip == 0 && c.precipitation > 0.05) precip = (c.precipitation / 3).clamp(0.25, 1.0);
    return SkyParams(
      sky: sky,
      day: c.isDay,
      cloud: (c.cloudCover / 100).clamp(0.0, 1.0),
      precip: precip,
      wind: c.windSpeed,
      windDir: c.windDir,
      moonAge: Astro.moonAge(DateTime.now().toUtc()) / 29.530588853,
    );
  }

  /// Gradient (top, middle, bottom) of the sky for this condition.
  List<Color> get colors => skyColors(sky, day);

  static List<Color> skyColors(Sky sky, bool day) {
    if (!day) {
      switch (sky) {
        case Sky.clear:
        case Sky.partly:
          return const [Color(0xFF070B1C), Color(0xFF101A3A), Color(0xFF1C2B55)];
        case Sky.storm:
          return const [Color(0xFF06070F), Color(0xFF141428), Color(0xFF24223F)];
        case Sky.snow:
          return const [Color(0xFF151C2E), Color(0xFF26324C), Color(0xFF3A4766)];
        case Sky.fog:
          return const [Color(0xFF161A24), Color(0xFF262C38), Color(0xFF3A414E)];
        default:
          return const [Color(0xFF0D1220), Color(0xFF1A2235), Color(0xFF2A3449)];
      }
    }
    switch (sky) {
      case Sky.clear:
        return const [Color(0xFF1B4FA8), Color(0xFF3577D0), Color(0xFF6FA8E6)];
      case Sky.partly:
        return const [Color(0xFF23498C), Color(0xFF4373B8), Color(0xFF7FA3D2)];
      case Sky.cloudy:
        return const [Color(0xFF34435C), Color(0xFF4F607A), Color(0xFF75859C)];
      case Sky.fog:
        return const [Color(0xFF4A525E), Color(0xFF68717C), Color(0xFF8E959D)];
      case Sky.drizzle:
      case Sky.rain:
        return const [Color(0xFF1E2A3D), Color(0xFF34445C), Color(0xFF55667E)];
      case Sky.snow:
        return const [Color(0xFF4C6181), Color(0xFF6E84A4), Color(0xFF9DB0C8)];
      case Sky.storm:
        return const [Color(0xFF101219), Color(0xFF242634), Color(0xFF3B3B52)];
    }
  }

  @override
  bool operator ==(Object other) =>
      other is SkyParams &&
      other.sky == sky &&
      other.day == day &&
      (other.cloud - cloud).abs() < .01 &&
      (other.precip - precip).abs() < .01 &&
      (other.wind - wind).abs() < .5 &&
      other.windDir == windDir;

  @override
  int get hashCode => Object.hash(sky, day, (cloud * 100).round(), (precip * 100).round());
}

/// Full-screen animated sky: sun glow, stars and moon, drifting bokeh clouds,
/// fog layers, rain/snow falling slanted by the wind, thunder flashes.
/// Cross-fades smoothly when the city or weather changes.
class SkyScene extends StatefulWidget {
  final SkyParams params;
  final bool motion; // phone-tilt parallax
  final ValueListenable<double>? scroll; // page scroll, for a gentle parallax
  const SkyScene({super.key, required this.params, this.motion = true, this.scroll});

  @override
  State<SkyScene> createState() => _SkySceneState();
}

class _SkySceneState extends State<SkyScene> with TickerProviderStateMixin {
  late final Ticker _ticker;
  final _time = ValueNotifier<double>(0);
  late SkyParams _from = widget.params;
  late SkyParams _to = widget.params;
  late final AnimationController _fade =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1100), value: 1);
  final _tilt = ValueNotifier<Offset>(Offset.zero);
  StreamSubscription? _accel;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((d) => _time.value = d.inMicroseconds / 1e6)..start();
    _listenTilt();
  }

  void _listenTilt() {
    _accel?.cancel();
    _accel = null;
    _tilt.value = Offset.zero;
    final mobile = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);
    if (!widget.motion || !mobile) return;
    try {
      _accel = accelerometerEventStream(samplingPeriod: SensorInterval.uiInterval).listen((e) {
        // Low-pass filter so the sky glides rather than jitters.
        final target = Offset((-e.x).clamp(-6.0, 6.0) * 2.2, (e.y - 6).clamp(-6.0, 6.0) * 1.6);
        _tilt.value = Offset.lerp(_tilt.value, target, 0.08)!;
      }, onError: (_) {}, cancelOnError: true);
    } catch (_) {}
  }

  @override
  void didUpdateWidget(SkyScene old) {
    super.didUpdateWidget(old);
    if (old.motion != widget.motion) _listenTilt();
    if (widget.params != _to) {
      // Start from what is on screen now.
      _from = _fade.value >= 1 ? _to : _to;
      _to = widget.params;
      _fade.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _fade.dispose();
    _accel?.cancel();
    _time.dispose();
    _tilt.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        painter: _SkyPainter(
          time: _time,
          fade: _fade,
          tilt: _tilt,
          scroll: widget.scroll,
          from: () => _from,
          to: () => _to,
        ),
        size: Size.infinite,
      ),
    );
  }
}

class _SkyPainter extends CustomPainter {
  final ValueListenable<double> time;
  final Animation<double> fade;
  final ValueListenable<Offset> tilt;
  final ValueListenable<double>? scroll;
  final SkyParams Function() from;
  final SkyParams Function() to;
  _SkyPainter({
    required this.time,
    required this.fade,
    required this.tilt,
    required this.scroll,
    required this.from,
    required this.to,
  }) : super(repaint: Listenable.merge([time, fade, tilt, if (scroll != null) scroll]));

  static final _rnd = Random(7);
  static final List<List<double>> _seeds = List.generate(260, (_) => List.generate(5, (_) => _rnd.nextDouble()));

  @override
  void paint(Canvas canvas, Size size) {
    final k = Curves.easeInOut.transform(fade.value);
    final a = from(), b = to();
    final ca = a.colors, cb = b.colors;
    final cols = List.generate(3, (i) => Color.lerp(ca[i], cb[i], k)!);
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: cols,
          stops: const [0, .55, 1],
        ).createShader(rect),
    );
    final t = time.value;
    final sc = (scroll?.value ?? 0).clamp(0.0, 2000.0);
    if (k < 1) _layer(canvas, size, a, t, 1 - k, sc);
    _layer(canvas, size, b, t, k, sc);
  }

  void _layer(Canvas c, Size s, SkyParams p, double t, double alpha, double sc) {
    if (alpha <= 0.01) return;
    final w = s.width, h = s.height;
    final tl = tilt.value;
    final par = Offset(0, -sc * 0.15); // the sky moves slower than the page

    // --- sun glow / moon & stars (the sun and moon fade away as the cards scroll up) ---
    final bodies = (1 - sc / 420).clamp(0.0, 1.0);
    final clearish = p.sky == Sky.clear || p.sky == Sky.partly;
    if (p.day && (clearish || p.sky == Sky.cloudy)) {
      final o = Offset(w * .82, h * .10) + tl * 1.4 + par;
      final strength = (clearish ? 1.0 : .35) * (.35 + .65 * bodies);
      final pulse = 1 + .04 * sin(t * .6);
      final r = w * .75 * pulse;
      c.drawCircle(
        o,
        r,
        Paint()
          ..shader = RadialGradient(colors: [
            const Color(0xFFFFE7A8).withValues(alpha: .55 * strength * alpha),
            const Color(0xFFFFC46B).withValues(alpha: .18 * strength * alpha),
            const Color(0x00FFC46B),
          ], stops: const [0, .35, 1])
              .createShader(Rect.fromCircle(center: o, radius: r)),
      );
      if (clearish && bodies > 0) c.drawCircle(o, w * .07, Paint()..color = const Color(0xFFFFF4D6).withValues(alpha: .9 * alpha * bodies));
    }
    if (!p.day) {
      final starAlpha = (1 - p.cloud * .85).clamp(0.0, 1.0) * (p.precip > 0 ? .3 : 1);
      if (starAlpha > .05) {
        final sp = Paint();
        for (int i = 0; i < 90; i++) {
          final sd = _seeds[i];
          final x = sd[0] * w + tl.dx * .5;
          final y = sd[1] * h * .62 + tl.dy * .5 + par.dy * .5;
          final tw = .45 + .55 * (.5 + .5 * sin(t * (0.6 + sd[2] * 1.8) + sd[3] * 6.28));
          sp.color = Colors.white.withValues(alpha: tw * starAlpha * alpha * (.35 + sd[4] * .65));
          c.drawCircle(Offset(x, y), .6 + sd[4] * 1.3, sp);
        }
      }
      if (p.sky != Sky.storm && p.precip < .6 && bodies > 0) {
        _moon(c, Offset(w * .12, h * .165) + tl * 1.2 + par, w * .045, p.moonAge,
            alpha * (1 - p.cloud * .5).clamp(.35, 1.0) * bodies);
      }
    }

    // --- bokeh clouds ---
    final n = (4 + p.cloud * 12 + (p.precip > 0 ? 4 : 0)).round();
    final windDirSign = (p.windDir % 360) < 180 ? -1.0 : 1.0; // wind from the east blows to the west
    final drift = (6 + p.wind * .9) * windDirSign;
    final base = p.day ? Colors.white : const Color(0xFFC9D4F0);
    final cloudAlpha = (p.day ? .10 : .07) + p.cloud * (p.day ? .12 : .08);
    for (int i = 0; i < n; i++) {
      final sd = _seeds[100 + i];
      final r = w * (.16 + sd[2] * .26);
      final span = w + r * 2;
      var x = (sd[0] * span + t * drift * (.4 + sd[3] * .8)) % span;
      if (x < 0) x += span;
      x -= r;
      final y = h * (.02 + sd[1] * .55) + sin(t * .15 + sd[4] * 6) * 8 + tl.dy * 1.8 + par.dy * 1.4;
      final o = Offset(x + tl.dx * 2.2, y);
      final ga = cloudAlpha * (.6 + sd[4] * .6) * alpha;
      c.drawCircle(
        o,
        r,
        Paint()
          ..shader = RadialGradient(colors: [
            base.withValues(alpha: ga * .75),
            base.withValues(alpha: ga),
            base.withValues(alpha: 0),
          ], stops: const [0, .78, 1])
              .createShader(Rect.fromCircle(center: o, radius: r)),
      );
    }

    // --- fog layers ---
    if (p.sky == Sky.fog) {
      for (int i = 0; i < 5; i++) {
        final sd = _seeds[140 + i];
        final y = h * (.25 + i * .16) + par.dy * .6;
        final x = ((t * (8 + sd[0] * 10) + sd[1] * w) % (w * 2)) - w * .5;
        final rr = Rect.fromCenter(center: Offset(x, y), width: w * 1.8, height: h * .16);
        c.drawOval(
          rr,
          Paint()
            ..shader = RadialGradient(colors: [
              Colors.white.withValues(alpha: .16 * alpha),
              Colors.white.withValues(alpha: 0),
            ]).createShader(rr),
        );
      }
    }

    // --- rain / snow ---
    final slant = (p.wind / 50).clamp(0.0, .7) * windDirSign;
    if (p.precip > 0 && (p.sky == Sky.rain || p.sky == Sky.drizzle || p.sky == Sky.storm)) {
      final count = (50 + p.precip * 130).round();
      final paint = Paint()
        ..strokeWidth = p.sky == Sky.drizzle ? 1.0 : 1.4
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFBFD8FF).withValues(alpha: .38 * alpha);
      for (int i = 0; i < count; i++) {
        final sd = _seeds[i % 260];
        final speed = h * (.75 + sd[2] * .5);
        final len = (p.sky == Sky.drizzle ? 8 : 16) + sd[3] * 10;
        final y = (sd[1] * (h + 60) + t * speed + i * 13) % (h + 60) - 30;
        final x = (sd[0] * (w + 80) - 40 + y * slant) % (w + 80) - 40 + tl.dx * 3;
        c.drawLine(Offset(x, y), Offset(x + len * slant, y + len), paint);
      }
    }
    if (p.sky == Sky.snow) {
      final count = (40 + max(p.precip, .3) * 110).round();
      final paint = Paint()..color = Colors.white.withValues(alpha: .8 * alpha);
      for (int i = 0; i < count; i++) {
        final sd = _seeds[i % 260];
        final speed = 26 + sd[2] * 44;
        final y = (sd[1] * (h + 20) + t * speed) % (h + 20) - 10;
        final sway = sin(t * (.6 + sd[3]) + sd[4] * 6) * 14;
        final x = (sd[0] * w + y * slant * .6 + sway + tl.dx * 3) % w;
        c.drawCircle(Offset(x, y), 1.4 + sd[4] * 2.2, paint);
      }
    }

    // --- thunder flashes ---
    if (p.sky == Sky.storm) {
      final ph = t % 7.3;
      double flash = 0;
      if (ph < .09) flash = 1;
      if (ph > .22 && ph < .30) flash = .6;
      if (flash > 0) {
        c.drawRect(Offset.zero & s, Paint()..color = Colors.white.withValues(alpha: .22 * flash * alpha));
        final cycle = (t / 7.3).floor();
        final bx = w * (.2 + ((cycle * 37) % 60) / 100);
        final bolt = Path()..moveTo(bx, 0);
        var y = 0.0, x = bx;
        final r = Random(cycle);
        while (y < h * .45) {
          y += h * (.04 + r.nextDouble() * .05);
          x += (r.nextDouble() - .5) * w * .08;
          bolt.lineTo(x, y);
        }
        c.drawPath(
            bolt,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.2
              ..color = const Color(0xFFF7F3FF).withValues(alpha: .85 * flash * alpha));
      }
    }
  }

  /// Moon disc with its real phase (lit part on the right while waxing).
  void _moon(Canvas c, Offset o, double r, double age, double alpha) {
    c.drawCircle(
      o,
      r * 3.2,
      Paint()
        ..shader = RadialGradient(colors: [
          const Color(0xFFEDE7C8).withValues(alpha: .22 * alpha),
          const Color(0x00EDE7C8),
        ]).createShader(Rect.fromCircle(center: o, radius: r * 3.2)),
    );
    c.drawCircle(o, r, Paint()..color = const Color(0xFF3A3F55).withValues(alpha: .65 * alpha));
    final lit = Path();
    final rect = Rect.fromCircle(center: o, radius: r);
    final phase = age; // 0 new, .5 full
    final waxing = phase < .5;
    final kx = cos(phase * 2 * pi); // 1 new → -1 full
    lit.moveTo(o.dx, o.dy - r);
    // outer limb
    lit.arcTo(rect, -pi / 2, waxing ? pi : -pi, false);
    // terminator (ellipse)
    final tr = Rect.fromCenter(center: o, width: (2 * r * kx).abs(), height: 2 * r);
    final sweepBack = waxing ? (kx > 0 ? -pi : pi) : (kx > 0 ? pi : -pi);
    lit.arcTo(tr, pi / 2, sweepBack, false);
    lit.close();
    c.drawPath(lit, Paint()..color = const Color(0xFFF6F1DA).withValues(alpha: alpha));
  }

  @override
  bool shouldRepaint(_SkyPainter old) => true;
}
