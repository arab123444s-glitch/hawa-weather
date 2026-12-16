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

/// One city's landscape: drag through time under the lens, zoom 48 h ⇄ 10 days.
class HorizonView extends StatefulWidget {
  final Forecast f;
  final bool active;
  final EdgeInsets padding; // space taken by overlays (top bar / bottom panel)
  final ValueChanged<HourPoint>? onLensHour;
  final VoidCallback? onOpenAlmanac;
  final bool showInsight;
  const HorizonView({
    super.key,
    required this.f,
    this.active = true,
    this.padding = EdgeInsets.zero,
    this.onLensHour,
    this.onOpenAlmanac,
    this.showInsight = true,
  });

  @override
  State<HorizonView> createState() => _HorizonViewState();
}

class _HorizonViewState extends State<HorizonView> with TickerProviderStateMixin {
  final _ctl = HorizonController();
  late final AnimationController _clock =
      AnimationController(vsync: this, duration: const Duration(seconds: 20))..repeat();
  late final AnimationController _fling = AnimationController.unbounded(vsync: this);
  late final AnimationController _zoom = AnimationController(vsync: this, duration: const Duration(milliseconds: 650));
  bool _days = false;
  double _width = 400;
  double _zoomFrom = 56, _zoomTo = 56;
  int _lastTick = -999;
  double _lastFling = 0;

  HorizonModel get m => HorizonModel.of(widget.f);
  static const _lensFrac = 0.30;
  double get _hoursPx => _width < 600 ? 52 : 64;
  double get _daysPx => max(0.8, (_width * (1 - _lensFrac) - 28) / max(1, m.n - 1 - m.nowOffset));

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
    _zoom.addListener(() {
      final t = Curves.easeInOutCubic.transform(_zoom.value);
      _ctl.setZoom(_zoomFrom + (_zoomTo - _zoomFrom) * t);
    });
    _clock.addStatusListener((_) {});
  }

  @override
  void didUpdateWidget(covariant HorizonView old) {
    super.didUpdateWidget(old);
    if (old.f != widget.f) {
      final h = _ctl.lensHour;
      final wasNow = (h - HorizonModel.of(old.f).nowOffset).abs() < 0.5;
      _ctl.maxHour = (m.n - 1).toDouble();
      if (_days) _ctl.setZoom(_daysPx);
      _ctl.setLensHour(wasNow ? m.nowOffset : h);
    }
    if (old.active != widget.active) {
      widget.active ? _clock.repeat() : _clock.stop();
    }
  }

  @override
  void dispose() {
    _ctl.dispose();
    _clock.dispose();
    _fling.dispose();
    _zoom.dispose();
    super.dispose();
  }

  void _onMove() {
    final h = _ctl.lensHour;
    final unit = _days ? 24 : 1;
    final idx = ((h + (_days ? 0 : 0.5)) / unit).floor();
    if (idx != _lastTick) {
      if (_lastTick != -999) {
        final i = h.round().clamp(0, m.n - 1);
        final midnight = m.midnights.contains(i);
        midnight || _days ? HapticFeedback.mediumImpact() : HapticFeedback.selectionClick();
      }
      _lastTick = idx;
      widget.onLensHour?.call(m.at(h.round()));
    }
  }

  double _sign(BuildContext context) => Directionality.of(context) == TextDirection.rtl ? 1 : -1;

  void _dragStart(DragStartDetails _) {
    _fling.stop();
  }

  void _dragUpdate(DragUpdateDetails d, BuildContext context) {
    _ctl.dragBy(d.delta.dx * _sign(context));
  }

  void _dragEnd(DragEndDetails d, BuildContext context) {
    final v = d.velocity.pixelsPerSecond.dx * _sign(context);
    if (v.abs() < 50) return;
    _lastFling = 0;
    _fling.value = 0;
    _fling.animateWith(FrictionSimulation(0.12, 0, v));
  }

  void toggleZoom() {
    _days = !_days;
    _zoomFrom = _ctl.pxPerHour;
    _zoomTo = _days ? _daysPx : _hoursPx;
    if (_days) {
      // keep the lens near "now" so the whole range is visible
      _ctl.setLensHour(min(_ctl.lensHour, m.nowOffset + 0.0));
    }
    HapticFeedback.lightImpact();
    _zoom.forward(from: 0);
    setState(() {});
  }

  void backToNow() {
    _fling.stop();
    final from = _ctl.lensHour;
    final to = m.nowOffset;
    final a = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
    a.addListener(() => _ctl.setLensHour(from + (to - from) * Curves.easeOutCubic.transform(a.value)));
    a.forward().whenComplete(a.dispose);
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return LayoutBuilder(builder: (context, cons) {
      if ((cons.maxWidth - _width).abs() > 1) {
        _width = cons.maxWidth;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _ctl.setZoom(_days ? _daysPx : _hoursPx);
        });
      }
      return Listener(
        onPointerSignal: (e) {
          if (e is PointerScrollEvent) {
            final d = e.scrollDelta.dx.abs() > e.scrollDelta.dy.abs() ? e.scrollDelta.dx : e.scrollDelta.dy;
            _ctl.dragBy(d);
          }
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: _dragStart,
          onHorizontalDragUpdate: (d) => _dragUpdate(d, context),
          onHorizontalDragEnd: (d) => _dragEnd(d, context),
          onDoubleTap: toggleZoom,
          child: Stack(fit: StackFit.expand, children: [
            RepaintBoundary(
              child: CustomPaint(
                painter: HorizonPainter(m, _ctl, lensFrac: _lensFrac, rtl: rtl, daysMode: _days),
              ),
            ),
            RepaintBoundary(
              child: CustomPaint(
                painter: WeatherFxPainter(m, _ctl, _clock, lensFrac: _lensFrac, rtl: rtl),
              ),
            ),
            Positioned.fill(
              child: Padding(
                padding: widget.padding,
                child: _Readout(m: m, ctl: _ctl, lensFrac: _lensFrac, days: _days),
              ),
            ),
            PositionedDirectional(
              start: 16,
              end: 16,
              bottom: widget.padding.bottom + 12,
              child: _BottomPanel(
                m: m,
                ctl: _ctl,
                days: _days,
                onZoom: toggleZoom,
                onNow: backToNow,
                onAlmanac: widget.onOpenAlmanac,
                showInsight: widget.showInsight,
              ),
            ),
          ]),
        ),
      );
    });
  }
}

const _sh = [Shadow(color: Color(0x80000000), blurRadius: 12, offset: Offset(0, 2))];

/// Typographic readout that floats beside the lens.
class _Readout extends StatelessWidget {
  final HorizonModel m;
  final HorizonController ctl;
  final double lensFrac;
  final bool days;
  const _Readout({required this.m, required this.ctl, required this.lensFrac, required this.days});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, cons) {
      final w = cons.maxWidth;
      final big = (w * 0.23).clamp(64.0, 150.0);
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
          final day = f.dayFor(hp.time);
          final when = atNow ? S.t('now') : '${Insights.dayName(hp.time, f)}  ${Units.hour(hp.time)}';
          final chips = <Widget>[
            _chip(Icons.water_drop_rounded, Units.pct(hp.rainChance)),
            _chip(Icons.air_rounded, Units.wind(atNow && fresh ? f.current.windSpeed : hp.wind)),
            _chip(Icons.thermostat_rounded, '${S.t('feels')} ${Units.temp(feels)}'),
            if (days && day != null)
              _chip(Icons.unfold_more_rounded, '${Units.temp(day.max)} / ${Units.temp(day.min)}'),
          ];
          return Padding(
            padding: EdgeInsetsDirectional.only(start: w * lensFrac + 18, end: 44, top: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(when,
                    style: const TextStyle(
                        color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: 0.4, shadows: _sh)),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart.resolve(Directionality.of(context)),
                    child: Text(
                      Units.tempRaw(tempNow),
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: big,
                        height: 1.0,
                        fontWeight: FontWeight.w200,
                        letterSpacing: -big * 0.04,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        shadows: _sh,
                      ),
                    ),
                  ),
                ),
                Text(Wmo.text(code),
                    style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w600, shadows: _sh)),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 6, children: chips),
              ],
            ),
          );
        },
      );
    });
  }

  Widget _chip(IconData icon, String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 14, color: Colors.white),
          const SizedBox(width: 5),
          Text(text, style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600)),
        ]),
      );
}

class _BottomPanel extends StatelessWidget {
  final HorizonModel m;
  final HorizonController ctl;
  final bool days;
  final VoidCallback onZoom;
  final VoidCallback onNow;
  final VoidCallback? onAlmanac;
  final bool showInsight;
  const _BottomPanel({
    required this.m,
    required this.ctl,
    required this.days,
    required this.onZoom,
    required this.onNow,
    required this.onAlmanac,
    required this.showInsight,
  });

  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        _Segmented(days: days, onTap: onZoom),
        const Spacer(),
        AnimatedBuilder(
          animation: ctl,
          builder: (_, __) {
            final away = (ctl.lensHour - m.nowOffset).abs() > 1.5;
            return AnimatedOpacity(
              opacity: away ? 1 : 0,
              duration: const Duration(milliseconds: 250),
              child: IgnorePointer(
                ignoring: !away,
                child: _Pill(icon: Icons.my_location_rounded, text: S.t('backToNow'), onTap: onNow),
              ),
            );
          },
        ),
      ]),
      if (showInsight) ...[
        const SizedBox(height: 10),
        GestureDetector(
          onTap: onAlmanac,
          onVerticalDragEnd: (d) {
            if ((d.primaryVelocity ?? 0) < -150) onAlmanac?.call();
          },
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.26),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
            ),
            child: Row(children: [
              const Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Text(Insights.headline(m.f),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.35, fontWeight: FontWeight.w500)),
              ),
              const SizedBox(width: 6),
              Semantics(
                button: true,
                label: S.t('almanac'),
                child: const Icon(Icons.keyboard_arrow_up_rounded, color: Colors.white),
              ),
            ]),
          ),
        ),
      ],
    ]);
  }
}

class _Segmented extends StatelessWidget {
  final bool days;
  final VoidCallback onTap;
  const _Segmented({required this.days, required this.onTap});
  @override
  Widget build(BuildContext context) {
    Widget seg(String t, bool on) => AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: on ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Text(t,
              style: TextStyle(
                  color: on ? const Color(0xFF14206A) : Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
        );
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.22),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [seg(S.t('zoomHours'), !days), seg(S.t('zoomDays'), days)]),
      ),
    );
  }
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
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 16, color: const Color(0xFF14206A)),
              const SizedBox(width: 6),
              Text(text, style: const TextStyle(color: Color(0xFF14206A), fontWeight: FontWeight.w700, fontSize: 13)),
            ]),
          ),
        ),
      );
}
