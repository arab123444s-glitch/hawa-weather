import 'dart:async';
import 'package:flutter/material.dart';
import '../models/weather.dart';
import '../services/weather_api.dart';
import '../ui/style.dart';
import '../ui/wx_icon.dart';
import '../utils/af_geo.dart';
import '../utils/strings.dart';
import '../utils/units.dart';
import '../utils/wmo.dart';

/// Cities: search (Pashto, Dari, English…), "Use my location", saved city cards
/// with ★ home city (widgets + alerts), temperature, icon, local time and delete.
/// Pops with a [Place] to add/show, [gps] for "Use my location" or [map] for the map.
class CitiesScreen extends StatefulWidget {
  final WeatherApi api;
  final List<Place> saved;
  final Map<String, Forecast> forecasts;
  final Future<void> Function(Place) onRemove;
  final Future<void> Function(Place) onMakeHome;
  final void Function(Place) onLoad;
  const CitiesScreen({
    super.key,
    required this.api,
    required this.saved,
    required this.forecasts,
    required this.onRemove,
    required this.onMakeHome,
    required this.onLoad,
  });

  static const gps = 'gps';
  static const map = 'map';

  @override
  State<CitiesScreen> createState() => _CitiesScreenState();
}

class _CitiesScreenState extends State<CitiesScreen> {
  final _ctrl = TextEditingController();
  Timer? _debounce;
  List<Place> _results = [];
  bool _loading = false;
  bool _failed = false;
  late final List<Place> _saved = [...widget.saved];
  int _seq = 0;

  /// Afghan cities in the app language, then a few cities abroad.
  static List<Place> get presets => [
        for (final c in AfGeo.cities.take(6))
          Place(name: c.name(S.lang), country: S.t('mapTitle'), lat: c.lat, lon: c.lon),
        const Place(name: 'Peshawar', region: 'Khyber Pakhtunkhwa', country: 'Pakistan', lat: 34.0151, lon: 71.5249),
        const Place(name: 'Quetta', region: 'Balochistan', country: 'Pakistan', lat: 30.1798, lon: 66.9750),
        const Place(name: 'Dubai', region: 'Dubai', country: 'UAE', lat: 25.2048, lon: 55.2708),
        const Place(name: 'Istanbul', region: 'Istanbul', country: 'Türkiye', lat: 41.0082, lon: 28.9784),
      ];

  @override
  void initState() {
    super.initState();
    // Make sure every saved city has fresh numbers for its card.
    for (final p in _saved) {
      widget.onLoad(p);
    }
  }

  void _onChanged(String q) {
    _debounce?.cancel();
    setState(() {});
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      if (q.trim().length < 2) {
        setState(() {
          _results = [];
          _failed = false;
        });
        return;
      }
      final my = ++_seq;
      setState(() {
        _loading = true;
        _failed = false;
      });
      try {
        final r = await widget.api.searchCities(q);
        if (mounted && my == _seq) setState(() => _results = r);
      } catch (_) {
        if (mounted && my == _seq) {
          setState(() {
            _results = [];
            _failed = true;
          });
        }
      } finally {
        if (mounted && my == _seq) setState(() => _loading = false);
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final searching = _ctrl.text.trim().length >= 2;
    return Scaffold(
      backgroundColor: Hw.bg,
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF0A1024), Color(0xFF141E3C)],
          ),
        ),
        child: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 16, 4),
              child: Row(children: [
                IconButton(
                  iconSize: 28,
                  icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                  onPressed: () => Navigator.pop(context),
                ),
                const SizedBox(width: 4),
                Expanded(child: Text(S.t('cities'), style: Hw.t(26, w: FontWeight.w800))),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
              child: TextField(
                controller: _ctrl,
                onChanged: _onChanged,
                textInputAction: TextInputAction.search,
                style: Hw.t(18),
                cursorColor: Colors.white,
                decoration: InputDecoration(
                  hintText: S.t('searchCities'),
                  hintStyle: Hw.t(16, c: Hw.faint),
                  prefixIcon: const Icon(Icons.search_rounded, color: Hw.soft, size: 26),
                  suffixIcon: _ctrl.text.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close_rounded, color: Hw.soft),
                          onPressed: () {
                            _ctrl.clear();
                            _onChanged('');
                          },
                        ),
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: .08),
                  contentPadding: const EdgeInsets.symmetric(vertical: 16),
                  enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(18), borderSide: BorderSide(color: Colors.white.withValues(alpha: .18))),
                  focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(18), borderSide: const BorderSide(color: Hw.accent, width: 1.5)),
                ),
              ),
            ),
            if (_loading) const LinearProgressIndicator(minHeight: 2, color: Hw.accent, backgroundColor: Colors.transparent),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: searching ? _searchBody() : _savedBody(),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  List<Widget> _searchBody() {
    if (_failed) {
      return [
        const SizedBox(height: 30),
        const Icon(Icons.wifi_off_rounded, color: Hw.soft, size: 44),
        const SizedBox(height: 10),
        Text(S.t('searchError'), style: Hw.t(16, c: Hw.soft), textAlign: TextAlign.center),
        TextButton(onPressed: () => _onChanged(_ctrl.text), child: Text(S.t('retry'), style: Hw.t(16, c: Hw.accent))),
      ];
    }
    if (_results.isEmpty && !_loading) {
      return [
        const SizedBox(height: 30),
        Center(child: Text(S.t('noResults'), style: Hw.t(16, c: Hw.soft))),
      ];
    }
    return [
      for (final p in _results) _resultTile(p),
      Padding(
        padding: const EdgeInsets.all(16),
        child: Text(S.t('osm'), textAlign: TextAlign.center, style: Hw.t(12, c: Hw.faint)),
      ),
    ];
  }

  Widget _resultTile(Place p) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: GlassCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          onTap: () => Navigator.pop(context, p),
          child: Row(children: [
            const Icon(Icons.place_rounded, color: Hw.soft, size: 26),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.display, style: Hw.t(18, w: FontWeight.w700)),
                // Country first and bold, so "Uk, Russia" is never mistaken for the UK.
                if (p.subtitle.isNotEmpty)
                  Text.rich(
                    TextSpan(children: [
                      if (p.country.isNotEmpty)
                        TextSpan(text: p.country, style: Hw.t(14, w: FontWeight.w800, c: Colors.white)),
                      if (p.country.isNotEmpty && p.region.isNotEmpty) TextSpan(text: S.t('listSep')),
                      if (p.region.isNotEmpty) TextSpan(text: p.region),
                    ]),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Hw.t(14, c: Hw.soft),
                  ),
              ]),
            ),
            const Icon(Icons.add_circle_outline_rounded, color: Hw.soft, size: 26),
          ]),
        ),
      );

  List<Widget> _savedBody() => [
        GlassCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          onTap: () => Navigator.pop(context, CitiesScreen.gps),
          child: Row(children: [
            const Icon(Icons.my_location_rounded, color: Colors.white, size: 26),
            const SizedBox(width: 12),
            Expanded(child: Text(S.t('useMyLocation'), style: Hw.t(17, w: FontWeight.w700))),
          ]),
        ),
        const SizedBox(height: 12),
        for (int i = 0; i < _saved.length; i++) _cityCard(_saved[i], i),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 4, 6, 14),
          child: Text(S.t('nHomeCity'), style: Hw.t(13.5, c: Hw.faint)),
        ),
        GlassCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          onTap: () => Navigator.pop(context, CitiesScreen.map),
          child: Row(children: [
            const Icon(Icons.map_rounded, color: Colors.white, size: 26),
            const SizedBox(width: 12),
            Expanded(child: Text(S.t('mapBtn'), style: Hw.t(17, w: FontWeight.w700))),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 20, 6, 8),
          child: Text(S.t('addCity'), style: Hw.t(15, w: FontWeight.w700, c: Hw.soft)),
        ),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final p in presets.where((p) => !_saved.contains(p)))
            ActionChip(
              backgroundColor: Colors.white.withValues(alpha: .08),
              side: BorderSide(color: Colors.white.withValues(alpha: .18)),
              shape: const StadiumBorder(),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              avatar: const Icon(Icons.add_rounded, color: Colors.white, size: 18),
              label: Text(p.display, style: Hw.t(15, w: FontWeight.w600)),
              onPressed: () => Navigator.pop(context, p),
            ),
        ]),
      ];

  Widget _cityCard(Place p, int i) {
    final f = widget.forecasts[p.key];
    final home = i == 0;
    final sky = f == null ? null : Wmo.sky(f.current.code);
    final colors = f == null
        ? const [Color(0xFF1B2747), Color(0xFF243256)]
        : _cardColors(sky!, f.current.isDay);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: () => Navigator.pop(context, p),
          child: Ink(
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: colors, begin: AlignmentDirectional.centerStart, end: AlignmentDirectional.centerEnd),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Colors.white.withValues(alpha: home ? .35 : .12)),
            ),
            padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 6, 14),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    if (p.gps)
                      const Padding(
                          padding: EdgeInsetsDirectional.only(end: 5),
                          child: Icon(Icons.near_me_rounded, color: Colors.white, size: 18)),
                    Flexible(
                      child: Text(p.display,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: Hw.t(21, w: FontWeight.w800)),
                    ),
                  ]),
                  if (f != null) ...[
                    Text(Wmo.text(f.current.code), maxLines: 1, overflow: TextOverflow.ellipsis, style: Hw.t(14.5, c: Hw.soft)),
                    Text(Units.hm(f.localNow), style: Hw.t(13.5, c: Hw.faint)),
                  ] else if (p.subtitle.isNotEmpty)
                    Text(p.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: Hw.t(14, c: Hw.soft)),
                ]),
              ),
              if (f != null) ...[
                WxIcon(f.current.code, day: f.current.isDay, size: 34),
                const SizedBox(width: 6),
                Text(Units.tempRaw(f.current.temp), textDirection: TextDirection.ltr, style: Hw.num(34, w: FontWeight.w400)),
              ],
              IconButton(
                tooltip: S.t('makeHome'),
                iconSize: 28,
                icon: Icon(home ? Icons.star_rounded : Icons.star_border_rounded,
                    color: home ? const Color(0xFFFFD54F) : Hw.soft),
                onPressed: home
                    ? null
                    : () async {
                        await widget.onMakeHome(p);
                        if (mounted) {
                          setState(() {
                            _saved.remove(p);
                            _saved.insert(0, p);
                          });
                        }
                      },
              ),
              if (_saved.length > 1)
                IconButton(
                  tooltip: S.t('remove'),
                  iconSize: 26,
                  icon: const Icon(Icons.delete_outline_rounded, color: Hw.soft),
                  onPressed: () async {
                    await widget.onRemove(p);
                    if (mounted) setState(() => _saved.remove(p));
                  },
                ),
            ]),
          ),
        ),
      ),
    );
  }

  static List<Color> _cardColors(Sky sky, bool day) {
    final c = [
      ...(day
          ? const {
              Sky.clear: [Color(0xFF2F64B8), Color(0xFF4D86D2)],
              Sky.partly: [Color(0xFF34588F), Color(0xFF5679AE)],
            }[sky] ??
              const [Color(0xFF2E3A52), Color(0xFF46546E)]
          : const [Color(0xFF111A36), Color(0xFF1F2B4E)])
    ];
    if (sky == Sky.rain || sky == Sky.drizzle || sky == Sky.storm) {
      return const [Color(0xFF1C2638), Color(0xFF2D3B54)];
    }
    return c;
  }
}
