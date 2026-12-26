import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import '../models/weather.dart';
import '../ui/style.dart';
import '../utils/strings.dart';
import '../utils/units.dart';

/// One radar picture from RainViewer.
class RadarFrame {
  final DateTime time; // UTC
  final String path;
  final bool future;
  const RadarFrame(this.time, this.path, {this.future = false});
}

/// Rain radar: RainViewer (free public API) over a dark Esri basemap with
/// English/Latin labels (OSM-based data), animated.
/// The free API gives the past ~2 hours (10-minute steps) and, when offered,
/// a short nowcast. Radar tiles exist up to zoom 7; the map zooms further.
class RadarScreen extends StatefulWidget {
  final Place place;
  final Duration utcOffset;
  const RadarScreen({super.key, required this.place, required this.utcOffset});

  @override
  State<RadarScreen> createState() => _RadarScreenState();
}

class _RadarScreenState extends State<RadarScreen> {
  final _map = MapController();
  String _host = '';
  List<RadarFrame> _frames = [];
  int _i = 0;
  int _prev = 0;
  bool _playing = false;
  bool _failed = false;
  bool _noCoverage = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _checkCoverage();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final r = await http
          .get(Uri.parse('https://api.rainviewer.com/public/weather-maps.json'))
          .timeout(const Duration(seconds: 12));
      if (r.statusCode != 200) throw Exception('rainviewer ${r.statusCode}');
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      final radar = (j['radar'] as Map?) ?? const {};
      List<RadarFrame> read(String k, {bool future = false}) => ((radar[k] as List?) ?? const [])
          .whereType<Map>()
          .where((e) => e['time'] is num && e['path'] is String)
          .map((e) => RadarFrame(
              DateTime.fromMillisecondsSinceEpoch((e['time'] as num).toInt() * 1000, isUtc: true), e['path'] as String,
              future: future))
          .toList();
      final frames = [...read('past'), ...read('nowcast', future: true)];
      if (frames.isEmpty) throw Exception('no frames');
      if (!mounted) return;
      final now = frames.lastIndexWhere((f) => !f.future);
      setState(() {
        _host = '${j['host'] ?? 'https://tilecache.rainviewer.com'}';
        _frames = frames;
        _i = now < 0 ? frames.length - 1 : now;
        _prev = _i;
      });
    } catch (e) {
      debugPrint('radar: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  /// RainViewer's coverage mask: opaque pixels = no radar there. One small tile
  /// at the city; any error leaves the message off (low risk).
  Future<void> _checkCoverage() async {
    try {
      const z = 6;
      final n = 1 << z;
      final lat = widget.place.lat.clamp(-85.0, 85.0) * math.pi / 180;
      final x = (widget.place.lon + 180) / 360 * n;
      final y = (1 - math.log(math.tan(lat) + 1 / math.cos(lat)) / math.pi) / 2 * n;
      final tx = x.floor().clamp(0, n - 1), ty = y.floor().clamp(0, n - 1);
      final r = await http
          .get(Uri.parse('https://tilecache.rainviewer.com/v2/coverage/0/256/$z/$tx/$ty/0/0_0.png'))
          .timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) return;
      final codec = await ui.instantiateImageCodec(r.bodyBytes);
      final img = (await codec.getNextFrame()).image;
      final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      final w = img.width, h = img.height;
      img.dispose();
      if (data == null) return;
      final px = ((x - tx) * w).floor().clamp(0, w - 1), py = ((y - ty) * h).floor().clamp(0, h - 1);
      final alpha = data.getUint8((py * w + px) * 4 + 3);
      if (mounted && alpha > 128) setState(() => _noCoverage = true);
    } catch (e) {
      debugPrint('radar coverage: $e');
    }
  }

  void _toggle() {
    HapticFeedback.selectionClick();
    if (_playing) {
      _timer?.cancel();
      setState(() => _playing = false);
      return;
    }
    setState(() => _playing = true);
    _timer = Timer.periodic(const Duration(milliseconds: 700), (_) {
      if (!mounted || _frames.isEmpty) return;
      setState(() {
        _prev = _i;
        _i = (_i + 1) % _frames.length;
      });
    });
  }

  void _seek(int i) {
    _timer?.cancel();
    setState(() {
      _playing = false;
      _prev = _i;
      _i = i;
    });
  }

  String _url(RadarFrame f) => '$_host${f.path}/256/{z}/{x}/{y}/2/1_1.png';

  Widget _radarLayer(RadarFrame f, double opacity) => Opacity(
        key: ValueKey(f.path),
        opacity: opacity,
        child: TileLayer(
          urlTemplate: _url(f),
          maxNativeZoom: 7,
          userAgentPackageName: 'com.amrullaharab.hawa',
          tileDisplay: const TileDisplay.instantaneous(),
        ),
      );

  // Esri Dark Gray Canvas: dark like the app, labels in English/Latin script
  // (OSM's own tiles use local scripts and must not carry app traffic).
  static const _esri = 'https://services.arcgisonline.com/ArcGIS/rest/services/Canvas';

  @override
  Widget build(BuildContext context) {
    final center = LatLng(widget.place.lat, widget.place.lon);
    final f = _frames.isEmpty ? null : _frames[_i];
    final pad = MediaQuery.paddingOf(context);
    return Directionality(
      textDirection: S.rtl ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: Hw.bg,
        body: Stack(children: [
          Positioned.fill(
            child: FlutterMap(
              mapController: _map,
              options: MapOptions(
                initialCenter: center,
                initialZoom: 6,
                minZoom: 3,
                maxZoom: 10,
                backgroundColor: const Color(0xFF101A33),
                interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
              ),
              children: [
                TileLayer(
                  urlTemplate: '$_esri/World_Dark_Gray_Base/MapServer/tile/{z}/{y}/{x}',
                  userAgentPackageName: 'com.amrullaharab.hawa',
                  maxNativeZoom: 16,
                ),
                if (f != null && _prev != _i && _prev < _frames.length) _radarLayer(_frames[_prev], .5),
                if (f != null) _radarLayer(f, .8),
                // Place names above the rain so they stay readable.
                TileLayer(
                  urlTemplate: '$_esri/World_Dark_Gray_Reference/MapServer/tile/{z}/{y}/{x}',
                  userAgentPackageName: 'com.amrullaharab.hawa',
                  maxNativeZoom: 16,
                ),
                MarkerLayer(markers: [
                  Marker(
                    point: center,
                    width: 26,
                    height: 26,
                    child: Container(
                      decoration: BoxDecoration(
                        color: Hw.accent,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 3),
                        boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 8)],
                      ),
                    ),
                  ),
                ]),
              ],
            ),
          ),
          // Top bar
          Positioned(
            top: pad.top + 6,
            left: 10,
            right: 10,
            child: _glass(
              Row(children: [
                IconButton(
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                  onPressed: () => Navigator.pop(context),
                ),
                const Icon(Icons.radar_rounded, color: Hw.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(S.t('radar'), style: Hw.t(18, w: FontWeight.w800)),
                    Text(widget.place.display, maxLines: 1, overflow: TextOverflow.ellipsis, style: Hw.t(13, c: Hw.soft)),
                  ]),
                ),
                IconButton(
                  tooltip: S.t('myLocation'),
                  icon: const Icon(Icons.my_location_rounded, color: Colors.white),
                  onPressed: () => _map.move(center, 6),
                ),
              ]),
            ),
          ),
          if (_noCoverage)
            Positioned(
              top: pad.top + 84,
              left: 10,
              right: 10,
              child: _glass(
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(children: [
                    const Icon(Icons.info_outline_rounded, color: Colors.white),
                    const SizedBox(width: 10),
                    Expanded(child: Text(S.t('radarNone'), style: Hw.t(15, w: FontWeight.w700))),
                  ]),
                ),
              ),
            ),
          // Bottom controls
          Positioned(
            left: 10,
            right: 10,
            bottom: pad.bottom + 10,
            child: _glass(
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 14, 10),
                child: _failed
                    ? Row(children: [
                        const Padding(
                          padding: EdgeInsets.all(8),
                          child: Icon(Icons.cloud_off_rounded, color: Colors.white),
                        ),
                        Expanded(child: Text(S.t('radarErr'), style: Hw.t(15, w: FontWeight.w600))),
                        TextButton(onPressed: _load, child: Text(S.t('retry'), style: Hw.t(15, w: FontWeight.w800, c: Hw.accent))),
                      ])
                    : f == null
                        ? const Padding(
                            padding: EdgeInsets.all(14),
                            child: Center(
                                child: SizedBox(
                                    width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 3, color: Colors.white))),
                          )
                        : Column(mainAxisSize: MainAxisSize.min, children: [
                            Row(children: [
                              IconButton.filled(
                                style: IconButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Hw.bg),
                                iconSize: 30,
                                tooltip: _playing ? '❚❚' : '▶',
                                onPressed: _toggle,
                                icon: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(Units.hm(f.time.add(widget.utcOffset)),
                                      style: Hw.t(22, w: FontWeight.w800)),
                                  Text(f.future ? S.t('nowcast') : S.t('radarPast'), style: Hw.t(13, c: Hw.soft)),
                                ]),
                              ),
                              _legend(),
                            ]),
                            SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 4,
                                activeTrackColor: Hw.accent,
                                inactiveTrackColor: Colors.white24,
                                thumbColor: Colors.white,
                              ),
                              child: Directionality(
                                textDirection: TextDirection.ltr, // time runs left → right
                                child: Slider(
                                  value: _i.toDouble(),
                                  min: 0,
                                  max: (_frames.length - 1).toDouble().clamp(1, 999),
                                  divisions: _frames.length > 1 ? _frames.length - 1 : null,
                                  onChanged: (v) => _seek(v.round()),
                                ),
                              ),
                            ),
                            Text('RainViewer · Esri, HERE, Garmin, © OpenStreetMap', style: Hw.t(11, c: Hw.faint)),
                          ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  /// RainViewer "Universal Blue" (colour scheme 2, requested in [_url]) from its
  /// colour table: 10 dBZ beige drizzle → 15 light blue → 30 dark blue → 35 yellow → 45 orange-red
  /// → 50 red → 60 pink. Always drawn left → right with "light" under the blue end,
  /// also in RTL languages, so colours and words never swap.
  static const _scale = [
    Color(0xFFCEC087), // 10 dBZ drizzle (beige, see-through on the map)
    Color(0xFF88DDEE), // 15 light rain
    Color(0xFF00A3E0), // 20
    Color(0xFF005588), // 30
    Color(0xFFFFEE00), // 35
    Color(0xFFFFAA00), // 40
    Color(0xFFFF4400), // 45
    Color(0xFFC10000), // 50
    Color(0xFFFF77FF), // 60 very heavy / hail
  ];

  Widget _legend() => Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 104,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              height: 10,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(5),
                gradient: const LinearGradient(colors: _scale),
              ),
            ),
            const SizedBox(height: 4),
            Row(children: [
              Text(S.t('radarLight'),
                  textDirection: S.rtl ? TextDirection.rtl : TextDirection.ltr, style: Hw.t(11, c: Hw.soft)),
              const Spacer(),
              Text(S.t('radarHeavy'),
                  textDirection: S.rtl ? TextDirection.rtl : TextDirection.ltr, style: Hw.t(11, c: Hw.soft)),
            ]),
          ]),
        ),
      );

  Widget _glass(Widget child) => Container(
        decoration: BoxDecoration(
          color: const Color(0xE6101830),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Hw.border),
          boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 18, offset: Offset(0, 6))],
        ),
        child: child,
      );
}
