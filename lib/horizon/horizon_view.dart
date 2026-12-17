import 'dart:math';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import '../models/weather.dart';
import '../utils/insights.dart';
import '../utils/strings.dart';
import '../utils/units.dart';
import '../utils/wmo.dart';
import 'horizon_model.dart';
import 'horizon_painter.dart';

/// One city's landscape: the land is the hourly temperature, the sky is the
/// forecast. Drag sideways to move the lens to another hour.
class HorizonView extends StatefulWidget {
  final Forecast f;
  final bool active;

  /// Where the readout starts (space above is used by the city name).
  final double top;
  final bool showDragHint;
  final VoidCallback? onHintDone;
  const HorizonView({
    super.key,
    required this.f,
    this.active = true,
    this.top = 0,
    this.showDragHint = false,
    this.onHintDone,
  });

  @override
  State<HorizonView> createState() => HorizonViewState();
}

class HorizonViewState extends State<HorizonView> with TickerProviderStateMixin {
  final _ctl = HorizonController();
  late final AnimationController _clock =
      AnimationController(vsync: this, duration: const Duration(seconds: 20))..repeat();
  late final AnimationController _fling = AnimationController.unbounded(vsync: this);
  late final AnimationController _hand =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat(reverse: true);
  double _width = 400;
  int _lastTick = -999;
  double _lastFling = 0;
  late bool _hint = widget.showDragHint;

  HorizonModel get m => HorizonModel.of(widget.f);
  static const _lensFrac = 0.22;
  double get _hoursPx => _width < 600 ? 54 : 66;

  @override
  void initState() {
    super.initState();
    _ctl.maxHour = (m.n - 1).toDouble();
    _ctl.setZoom(_hoursPx);
    _ctl.setLensHour(m.nowOffset);
    _ctl.addListener(_onMove);
    _fling.addListener(() {
      final v = _fling.value;
      _ctl.dragBy(v - _lastFling);
      _lastFling = v;
    });
    if (!widget.active) _clock.stop();
  }

  @override
  void didUpdateWidget(covariant HorizonView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget;
    if (old.f != widget.f) {
      final h = _ctl.lensHour;
      final wasNow = (h - HorizonModel.of(old.f).nowOffset).abs() < 0.5;
      _ctl.maxHour = (m.n - 1).toDouble();
      _ctl.setLensHour(wasNow ? m.nowOffset : h);
    }
    if (old.active != widget.active) {
      widget.active ? _clock.repeat() : _clock.stop();
    }
    if (!widget.showDragHint && _hint) _hint = false;
  }

  @override
  void dispose() {
    _ctl.dispose();
    _clock.dispose();
    _fling.dispose();
    _hand.dispose();
    super.dispose();
  }

  void _onMove() {
    final h = _ctl.lensHour;
    final idx = (h + 0.5).floor();
    if (idx != _lastTick) {
      if (_lastTick != -999) {
        final i = h.round().clamp(0, m.n - 1);
        m.midnights.contains(i) ? HapticFeedback.mediumImpact() : HapticFeedback.selectionClick();
      }
      _lastTick = idx;
    }
  }

  void _hideHint() {
    if (!_hint) return;
    setState(() => _hint = false);
    widget.onHintDone?.call();
  }

  double _sign(BuildContext context) => Directionality.of(context) == TextDirection.rtl ? 1 : -1;

  void _dragStart(DragStartDetails _) {
    _fling.stop();
    _hideHint();
  }

  void _dragUpdate(DragUpdateDetails d, BuildContext context) => _ctl.dragBy(d.delta.dx * _sign(context));

  void _dragEnd(DragEndDetails d, BuildContext context) {
    final v = d.velocity.pixelsPerSecond.dx * _sign(context);
    if (v.abs() < 50) return;
    _lastFling = 0;
    _fling.value = 0;
    _fling.animateWith(FrictionSimulation(0.12, 0, v));
  }

  /// Glide the lens to an hour index (fractional allowed).
  void showHour(double to) {
    _fling.stop();
    final from = _ctl.lensHour;
    final a = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
    a.addListener(() => _ctl.setLensHour(from + (to - from) * Curves.easeOutCubic.transform(a.value)));
    a.forward().whenComplete(a.dispose);
  }

  void backToNow() => showHour(m.nowOffset);

  /// Glide to 13:00 (or the closest hour) on the given calendar day.
  void showDay(DateTime day) {
    final target = DateTime(day.year, day.month, day.day, 13);
    final h = m.hourOf(target).clamp(m.nowOffset, (m.n - 1).toDouble());
    showHour(h);
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final fmt = '${S.lang}${Units.h24}${Units.fahrenheit}';
    return LayoutBuilder(builder: (context, cons) {
      if ((cons.maxWidth - _width).abs() > 1) {
        _width = cons.maxWidth;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _ctl.setZoom(_hoursPx);
        });
      }
      final size = Size(cons.maxWidth, cons.maxHeight);
      final layout = HLayout.of(size, widget.top);
      final lensX = size.width * _lensFrac;
      return Listener(
        onPointerSignal: (e) {
          if (e is PointerScrollEvent && e.scrollDelta.dx.abs() > e.scrollDelta.dy.abs()) {
            _ctl.dragBy(e.scrollDelta.dx);
          }
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: _dragStart,
          onHorizontalDragUpdate: (d) => _dragUpdate(d, context),
          onHorizontalDragEnd: (d) => _dragEnd(d, context),
          child: Stack(fit: StackFit.expand, children: [
            RepaintBoundary(
              child: CustomPaint(
                painter: HorizonPainter(m, _ctl, layout, lensFrac: _lensFrac, rtl: rtl, fmt: fmt),
              ),
            ),
            RepaintBoundary(
              child: CustomPaint(
                painter: WeatherFxPainter(m, _ctl, _clock, layout, lensFrac: _lensFrac, rtl: rtl),
              ),
            ),
            PositionedDirectional(
              start: lensX + 30,
              end: 14,
              top: layout.skyTop,
              height: max(60, layout.readoutBottom - layout.skyTop),
              child: _Readout(m: m, ctl: _ctl),
            ),
            // "Back to now" sits on the ground, above the hour labels.
            Positioned(
              left: 0,
              right: 0,
              top: layout.ridgeBottom - 18,
              child: Center(
                child: AnimatedBuilder(
                  animation: _ctl,
                  builder: (_, __) {
                    final away = (_ctl.lensHour - m.nowOffset).abs() > 1.5;
                    return AnimatedOpacity(
                      opacity: away ? 1 : 0,
                      duration: const Duration(milliseconds: 250),
                      child: IgnorePointer(
                        ignoring: !away,
                        child: _Pill(icon: Icons.my_location_rounded, text: S.t('backToNow'), onTap: backToNow),
                      ),
                    );
                  },
                ),
              ),
            ),
            if (_hint)
              Positioned(
                left: 16,
                right: 16,
                top: layout.ridgeTop - 10,
                child: Center(child: _DragHint(hand: _hand, onDone: _hideHint)),
              ),
          ]),
        ),
      );
    });
  }
}

const _sh = [Shadow(color: Color(0xAA000000), blurRadius: 10, offset: Offset(0, 1)), Shadow(color: Color(0x66000000), blurRadius: 3)];

/// Time, temperature, condition and a few plain chips for the hour under the lens.
class _Readout extends StatelessWidget {
  final HorizonModel m;
  final HorizonController ctl;
  const _Readout({required this.m, required this.ctl});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, cons) {
      final w = cons.maxWidth;
      return AnimatedBuilder(
        animation: ctl,
        builder: (context, _) {
          final h = ctl.lensHour;
          final i = h.round().clamp(0, m.n - 1);
          final hp = m.at(i);
          final atNow = (h - m.nowOffset).abs() < 0.5;
          final f = m.f;
          final fresh = !f.stale;
          final tempNow = atNow && fresh ? f.current.temp : m.lerpAt(m.temp, h);
          final feels = atNow && fresh ? f.current.feelsLike : m.lerpAt(m.feels, h);
          final code = atNow && fresh ? f.current.code : hp.code;
          final isDay = atNow && fresh ? f.current.isDay : hp.isDay;
          final day = f.dayFor(hp.time);
          final when = atNow ? S.t('now') : '${Insights.dayName(hp.time, f)}  ${Units.hour(hp.time)}';
          final chips = <Widget>[
            _chip(Icons.water_drop_rounded, '${f.estimated ? '≈' : ''}${Units.pct(hp.rainChance)}', const Color(0xFF9FD8FF)),
            _chip(Icons.air_rounded, Units.wind(atNow && fresh ? f.current.windSpeed : hp.wind), Colors.white),
            _chip(Icons.thermostat_rounded, '${S.t('feels')} ${Units.temp(feels)}', const Color(0xFFFFD58A)),
            if (day != null)
              _chip(Icons.swap_vert_rounded, '${Units.temp(day.max)} / ${Units.temp(day.min)}', Colors.white),
          ];
          return FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.topStart,
            child: SizedBox(
              width: w,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.32),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(when,
                        style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800)),
                  ),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      Units.tempRaw(tempNow),
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: (w * 0.36).clamp(64.0, 120.0),
                        height: 1.05,
                        fontWeight: FontWeight.w300,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        shadows: _sh,
                      ),
                    ),
                  ),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Wmo.icon(code, day: isDay), color: Wmo.iconColor(code, day: isDay), size: 28, shadows: _sh),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(Wmo.text(code),
                          maxLines: 2,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 21, fontWeight: FontWeight.w700, shadows: _sh)),
                    ),
                  ]),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, runSpacing: 8, children: chips),
                ],
              ),
            ),
          );
        },
      );
    });
  }

  Widget _chip(IconData icon, String text, Color iconColor) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.40),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 18, color: iconColor),
          const SizedBox(width: 6),
          Text(text, style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700)),
        ]),
      );
}

/// First-run coach mark: a hand sliding sideways and one plain sentence.
class _DragHint extends StatelessWidget {
  final Animation<double> hand;
  final VoidCallback onDone;
  const _DragHint({required this.hand, required this.onDone});

  @override
  Widget build(BuildContext context) => Material(
        color: const Color(0xEE0B1440),
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onDone,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              AnimatedBuilder(
                animation: hand,
                builder: (_, __) => Transform.translate(
                  offset: Offset((Curves.easeInOut.transform(hand.value) - 0.5) * 22, 0),
                  child: const Icon(Icons.swipe_rounded, color: Colors.white, size: 32),
                ),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: Text(S.t('dragHint'),
                    style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700, height: 1.3)),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: onDone,
                style: TextButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFF14206A),
                  textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800, fontSize: 15),
                ),
                child: Text(S.t('gotIt')),
              ),
            ]),
          ),
        ),
      );
}

class _Pill extends StatelessWidget {
  final IconData icon;
  final String text;
  final VoidCallback onTap;
  const _Pill({required this.icon, required this.text, required this.onTap});
  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        shape: const StadiumBorder(),
        elevation: 3,
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 18, color: const Color(0xFF14206A)),
              const SizedBox(width: 6),
              Text(text, style: const TextStyle(color: Color(0xFF14206A), fontWeight: FontWeight.w800, fontSize: 15)),
            ]),
          ),
        ),
      );
}
