import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/weather.dart';
import '../services/weather_api.dart';
import '../utils/af_geo.dart';
import '../utils/strings.dart';
import '../utils/units.dart';
import '../utils/wmo.dart';

/// Temperature → colour (cold violet … mild green … hot red).
Color tempColor(double c) {
  const stops = <(double, Color)>[
    (-20, Color(0xFF9A86FF)),
    (-10, Color(0xFF7FA7FF)),
    (0, Color(0xFF8ED6FF)),
    (10, Color(0xFF6FDDBA)),
    (20, Color(0xFFC6E36A)),
    (28, Color(0xFFFFC857)),
    (35, Color(0xFFFF9148)),
    (42, Color(0xFFFF5A5F)),
  ];
  if (c <= stops.first.$1) return stops.first.$2;
  if (c >= stops.last.$1) return stops.last.$2;
  for (int i = 1; i < stops.length; i++) {
    if (c <= stops[i].$1) {
      final a = stops[i - 1], b = stops[i];
      return Color.lerp(a.$2, b.$2, (c - a.$1) / (b.$1 - a.$1))!;
    }
  }
  return stops.last.$2;
}

/// Afghanistan weather map: the country outline with live temperatures on the
/// major cities. Tap a city (on the map or in the list) to open its forecast.
class MapScreen extends StatefulWidget {
  final WeatherApi api;
  const MapScreen({super.key, required this.api});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  static List<MapPoint>? _cache;
  static DateTime _cacheAt = DateTime(2000);

  List<MapPoint>? _pts = _cache;
  bool _loading = false;
  bool _failed = false;
  int _mode = 0; // 0 = now, 1 = today, 2 = tomorrow

  @override
  void initState() {
    super.initState();
    if (_pts == null || DateTime.now().difference(_cacheAt) > const Duration(minutes: 20)) _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final p = await widget.api.fetchMap(AfGeo.cities);
      _cache = p;
      _cacheAt = DateTime.now();
      if (mounted) setState(() => _pts = p);
    } catch (_) {
      if (mounted) setState(() => _failed = _pts == null);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  double _value(MapPoint p) {
    if (_mode == 0) return p.temp;
    final i = _mode - 1;
    return i < p.max.length ? p.max[i] : p.temp;
  }

  int _code(MapPoint p) {
    if (_mode == 0) return p.code;
    final i = _mode - 1;
    return i < p.dayCode.length ? p.dayCode[i] : p.code;
  }

  void _open(AfCity c) {
    HapticFeedback.selectionClick();
    Navigator.pop(
      context,
      Place(name: c.name(S.lang), region: '', country: S.t('mapTitle'), lat: c.lat, lon: c.lon),
    );
  }

  @override
  Widget build(BuildContext context) {
    const bg = Color(0xFF0B1030);
    final pts = _pts;
    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        foregroundColor: Colors.white,
        title: Text(S.t('mapTitle'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 22)),
        actions: [
          IconButton(
            tooltip: S.t('retry'),
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded, size: 28),
          ),
        ],
        bottom: _loading
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2, color: Colors.white))
            : null,
      ),
      body: _failed
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.cloud_off_rounded, color: Colors.white, size: 56),
                  const SizedBox(height: 12),
                  Text(S.t('error'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 18)),
                  const SizedBox(height: 12),
                  FilledButton.icon(onPressed: _load, icon: const Icon(Icons.refresh_rounded), label: Text(S.t('retry'))),
                ]),
              ),
            )
          : ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 24), children: [
              _modes(),
              const SizedBox(height: 8),
              AspectRatio(
                aspectRatio: 1.25,
                child: LayoutBuilder(builder: (context, cons) {
                  final size = Size(cons.maxWidth, cons.maxHeight);
                  final proj = _Projection(size);
                  return GestureDetector(
                    onTapUp: pts == null
                        ? null
                        : (d) {
                            AfCity? best;
                            var bd = 44.0;
                            for (final p in pts) {
                              final o = proj.of(p.city.lat, p.city.lon);
                              final dist = (o - d.localPosition).distance;
                              if (dist < bd) {
                                bd = dist;
                                best = p.city;
                              }
                            }
                            if (best != null) _open(best);
                          },
                    child: CustomPaint(
                      size: size,
                      painter: _MapPainter(proj, pts ?? const [], _value, _code, S.lang),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 6),
              Text(S.t('mapHint'),
                  textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFD0D8EE), fontSize: 15)),
              const SizedBox(height: 12),
              if (pts != null) ..._list(pts),
              const SizedBox(height: 14),
              Text('${S.t('source')} · ${S.t('sourceMet')}',
                  textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF9AA6C8), fontSize: 12)),
            ]),
    );
  }

  Widget _modes() {
    final labels = [S.t('now'), S.t('today'), S.t('tomorrow')];
    return Row(children: [
      for (int i = 0; i < 3; i++) ...[
        if (i > 0) const SizedBox(width: 8),
        Expanded(
          child: Material(
            color: _mode == i ? Colors.white : Colors.white.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => setState(() => _mode = i),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(labels[i],
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: _mode == i ? const Color(0xFF0B1030) : Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w800)),
              ),
            ),
          ),
        ),
      ],
    ]);
  }

  List<Widget> _list(List<MapPoint> pts) {
    final sorted = [...pts]..sort((a, b) => _value(b).compareTo(_value(a)));
    return [
      for (final p in sorted)
        Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => _open(p.city),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
              child: Row(children: [
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(color: tempColor(_value(p)), shape: BoxShape.circle),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(p.city.name(S.lang),
                      style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
                ),
                Icon(Wmo.icon(_code(p), day: _mode != 0 || p.isDay),
                    color: Wmo.iconColor(_code(p), day: _mode != 0 || p.isDay), size: 28),
                const SizedBox(width: 12),
                SizedBox(
                  width: _mode == 0 ? 56 : 104,
                  child: Text(
                    _mode == 0
                        ? Units.temp(p.temp)
                        : '${Units.temp(_value(p))}  ${Units.temp(p.min.length > _mode - 1 ? p.min[_mode - 1] : p.temp)}',
                    textAlign: TextAlign.end,
                    style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800),
                  ),
                ),
              ]),
            ),
          ),
        ),
    ];
  }
}

/// Equirectangular projection of Afghanistan's bounding box onto the canvas.
class _Projection {
  final Size size;
  late final double _scale, _ox, _oy;
  static const _pad = 14.0;
  static final _k = cos(34 * pi / 180);
  _Projection(this.size) {
    final w = (AfGeo.east - AfGeo.west) * _k;
    const h = AfGeo.north - AfGeo.south;
    _scale = min((size.width - 2 * _pad) / w, (size.height - 2 * _pad) / h);
    _ox = (size.width - w * _scale) / 2;
    _oy = (size.height - h * _scale) / 2;
  }
  Offset of(double lat, double lon) =>
      Offset(_ox + (lon - AfGeo.west) * _k * _scale, _oy + (AfGeo.north - lat) * _scale);
}

class _MapPainter extends CustomPainter {
  final _Projection proj;
  final List<MapPoint> pts;
  final double Function(MapPoint) value;
  final int Function(MapPoint) code;
  final String lang;
  _MapPainter(this.proj, this.pts, this.value, this.code, this.lang);

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path();
    final o = AfGeo.outline;
    for (int i = 0; i < o.length; i++) {
      final p = proj.of(o[i][1], o[i][0]);
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    path.close();
    final bounds = path.getBounds();
    canvas.drawPath(
        path,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF2B3F8F), Color(0xFF1B2A66)],
          ).createShader(bounds));
    canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round
          ..color = const Color(0xFF8FB4FF));

    final r = (size.width / 30).clamp(11.0, 18.0);
    // Markers: the big cities last, so they sit on top.
    final order = [...pts]..sort((a, b) => _rank(b.city.key).compareTo(_rank(a.city.key)));
    final centers = {for (final p in pts) p.city.key: proj.of(p.city.lat, p.city.lon)};
    for (final p in order) {
      final c = centers[p.city.key]!;
      final v = value(p);
      canvas.drawCircle(c, r + 2, Paint()..color = const Color(0xCC0B1030));
      canvas.drawCircle(c, r, Paint()..color = tempColor(v));
      final t = TextPainter(
        text: TextSpan(
          text: Units.tempRaw(v),
          style: TextStyle(color: const Color(0xFF0B1030), fontSize: r * 0.8, fontWeight: FontWeight.w900),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      t.paint(canvas, c - Offset(t.width / 2, t.height / 2));
    }
    // Names: most important first; a name that would cover another marker or
    // name is moved around the marker, or left out (the list below has all).
    final taken = <Rect>[for (final c in centers.values) Rect.fromCircle(center: c, radius: r + 1)];
    final byRank = [...pts]..sort((a, b) => _rank(a.city.key).compareTo(_rank(b.city.key)));
    for (final p in byRank) {
      final c = centers[p.city.key]!;
      final own = Rect.fromCircle(center: c, radius: r + 1);
      final n = TextPainter(
        text: TextSpan(
          text: p.city.name(lang),
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            shadows: [Shadow(color: Colors.black, blurRadius: 3)],
          ),
        ),
        textDirection: S.rtl ? TextDirection.rtl : TextDirection.ltr,
        maxLines: 1,
      )..layout(maxWidth: 110);
      final w = n.width, h = n.height;
      final candidates = [
        Offset(c.dx - w / 2, c.dy + r + 1),
        Offset(c.dx - w / 2, c.dy - r - h - 1),
        Offset(c.dx + r + 3, c.dy - h / 2),
        Offset(c.dx - r - 3 - w, c.dy - h / 2),
      ];
      for (final o in candidates) {
        final rect = Rect.fromLTWH(o.dx, o.dy, w, h);
        if (rect.left < 0 || rect.right > size.width || rect.top < 0 || rect.bottom > size.height) continue;
        if (taken.any((t) => t != own && t.overlaps(rect))) continue;
        n.paint(canvas, o);
        taken.add(rect);
        break;
      }
    }
  }

  static const _priority = ['kabul', 'kandahar', 'herat', 'mazar', 'jalalabad', 'kunduz', 'ghazni', 'bamyan'];
  static int _rank(String key) {
    final i = _priority.indexOf(key);
    return i < 0 ? 99 : i;
  }

  @override
  bool shouldRepaint(covariant _MapPainter old) => true;
}
