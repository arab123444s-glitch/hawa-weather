import 'dart:math';
import 'package:flutter/material.dart';
import '../utils/wmo.dart';

/// Animated background: gradient by condition + rain, snow or stars.
class SkyBackground extends StatefulWidget {
  final int code;
  final bool isDay;
  final Widget child;
  const SkyBackground({super.key, required this.code, required this.isDay, required this.child});

  @override
  State<SkyBackground> createState() => _SkyBackgroundState();
}

class _SkyBackgroundState extends State<SkyBackground> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();
  final _rnd = Random(7);
  late final List<Offset> _seeds = List.generate(90, (_) => Offset(_rnd.nextDouble(), _rnd.nextDouble()));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Wmo.gradient(widget.code, widget.isDay);
    final sky = Wmo.sky(widget.code);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 800),
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: colors),
      ),
      child: Stack(children: [
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _c,
              builder: (_, __) => CustomPaint(
                painter: _ParticlePainter(sky, widget.isDay, _c.value, _seeds),
              ),
            ),
          ),
        ),
        widget.child,
      ]),
    );
  }
}

class _ParticlePainter extends CustomPainter {
  final Sky sky;
  final bool day;
  final double t;
  final List<Offset> seeds;
  _ParticlePainter(this.sky, this.day, this.t, this.seeds);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint();
    if (sky == Sky.rain || sky == Sky.drizzle || sky == Sky.storm) {
      p
        ..color = Colors.white.withValues(alpha: 0.25)
        ..strokeWidth = sky == Sky.drizzle ? 1 : 1.5;
      final len = sky == Sky.drizzle ? 8.0 : 16.0;
      for (final s in seeds) {
        final x = s.dx * size.width;
        final y = ((s.dy + t * 2) % 1) * size.height;
        canvas.drawLine(Offset(x, y), Offset(x - 3, y + len), p);
      }
    } else if (sky == Sky.snow) {
      p.color = Colors.white.withValues(alpha: 0.7);
      for (final s in seeds) {
        final y = ((s.dy + t * 0.5) % 1) * size.height;
        final x = s.dx * size.width + sin((t + s.dy) * 2 * pi) * 10;
        canvas.drawCircle(Offset(x, y), 1.5 + s.dx * 2, p);
      }
    } else if (!day && (sky == Sky.clear || sky == Sky.partly)) {
      for (final s in seeds) {
        final tw = 0.3 + 0.7 * (0.5 + 0.5 * sin((t + s.dx) * 2 * pi));
        p.color = Colors.white.withValues(alpha: 0.6 * tw);
        canvas.drawCircle(Offset(s.dx * size.width, s.dy * size.height * 0.6), 1.2, p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ParticlePainter old) => true;
}
