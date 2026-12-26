import 'dart:async';
import 'dart:convert';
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

/// Rain radar: RainViewer (free public API) over OpenStreetMap, animated.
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
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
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

  // Dark, slightly blue base map so rain colours stand out (matches the app).
  static const _dark = ColorFilter.matrix(<double>[
    -0.28, -0.52, -0.08, 0, 210, //
    -0.28, -0.52, -0.08, 0, 218, //
    -0.24, -0.46, -0.06, 0, 238, //
    0, 0, 0, 1, 0,
  ]);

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
                ColorFiltered(
                  colorFilter: _dark,
                  child: TileLayer(
                    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.amrullaharab.hawa',
                    maxZoom: 19,
                  ),
                ),
                if (f != null && _prev != _i && _prev < _frames.length) _radarLayer(_frames[_prev], .5),
                if (f != null) _radarLayer(f, .8),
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
                            Text('RainViewer · © OpenStreetMap', style: Hw.t(11, c: Hw.faint)),
                          ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _legend() => Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Container(
          width: 96,
          height: 10,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(5),
            gradient: const LinearGradient(colors: [
              Color(0xFF88DDEE),
              Color(0xFF0099CC),
              Color(0xFF005588),
              Color(0xFFFFEE00),
              Color(0xFFFF4400),
              Color(0xFFC10000),
            ]),
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          width: 96,
          child: Row(children: [
            Text(S.t('radarLight'), style: Hw.t(11, c: Hw.soft)),
            const Spacer(),
            Text(S.t('radarHeavy'), style: Hw.t(11, c: Hw.soft)),
          ]),
        ),
      ]);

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
