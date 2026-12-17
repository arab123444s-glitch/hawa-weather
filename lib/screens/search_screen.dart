import 'dart:async';
import 'package:flutter/material.dart';
import '../models/weather.dart';
import '../services/weather_api.dart';
import '../utils/af_geo.dart';
import '../utils/strings.dart';

/// City search with debounced autocomplete + saved-city management. Returns the chosen Place.
class SearchScreen extends StatefulWidget {
  final WeatherApi api;
  final List<Place> saved;
  final Future<void> Function(Place) onRemove;
  final Future<void> Function(Place)? onMakeHome;
  const SearchScreen({super.key, required this.api, required this.saved, required this.onRemove, this.onMakeHome});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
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
    const ink = Color(0xFF0B1030);
    Widget tile(Place p, {Widget? trailing}) => ListTile(
          leading: Icon(p.gps ? Icons.near_me_rounded : Icons.place_outlined, color: const Color(0xFFE6EBF7)),
          title: Text(p.display, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
          subtitle: p.subtitle.isEmpty ? null : Text(p.subtitle, style: const TextStyle(color: Color(0xFFD0D8EE), fontSize: 15)),
          trailing: trailing,
          onTap: () => Navigator.pop(context, p),
        );
    Widget header(String t) => Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 20, 16, 6),
          child: Text(t.toUpperCase(),
              style: const TextStyle(color: Color(0xFFDCE3F5), fontSize: 15, fontWeight: FontWeight.w800)),
        );

    final List<Widget> body;
    if (searching) {
      if (_failed) {
        body = [
          Padding(
            padding: const EdgeInsets.all(32),
            child: Column(children: [
              const Icon(Icons.wifi_off_rounded, color: Color(0xFFD0D8EE), size: 40),
              const SizedBox(height: 10),
              Text(S.t('searchError'), style: const TextStyle(color: Color(0xFFE6EBF7)), textAlign: TextAlign.center),
              TextButton(onPressed: () => _onChanged(_ctrl.text), child: Text(S.t('retry'))),
            ]),
          )
        ];
      } else if (_results.isEmpty && !_loading) {
        body = [
          Padding(
            padding: const EdgeInsets.all(32),
            child: Center(child: Text(S.t('noResults'), style: const TextStyle(color: Color(0xFFD0D8EE)))),
          )
        ];
      } else {
        body = [
          ..._results.map((p) => tile(p)),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(S.t('osm'), textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF9AA6C8), fontSize: 12)),
          ),
        ];
      }
    } else {
      body = [
        header(S.t('cities')),
        ..._saved.map((p) => tile(p,
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              if (_saved.first == p)
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: Icon(Icons.star_rounded, color: Color(0xFFFFD54F), size: 28),
                )
              else if (widget.onMakeHome != null)
                IconButton(
                  tooltip: S.t('makeHome'),
                  icon: const Icon(Icons.star_border_rounded, color: Color(0xFFD0D8EE), size: 28),
                  onPressed: () async {
                    await widget.onMakeHome!(p);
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
                  icon: const Icon(Icons.remove_circle_outline_rounded, color: Color(0xFFD0D8EE)),
                  onPressed: () async {
                    await widget.onRemove(p);
                    if (mounted) setState(() => _saved.remove(p));
                  },
                ),
            ]))),
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 2, 16, 0),
          child: Text(S.t('nHomeCity'), style: const TextStyle(color: Color(0xFFB8C2DE), fontSize: 14)),
        ),
        header(S.t('addCity')),
        ...presets.where((p) => !_saved.contains(p)).map((p) => tile(p)),
      ];
    }

    return Scaffold(
      backgroundColor: ink,
      appBar: AppBar(
        backgroundColor: ink,
        foregroundColor: Colors.white,
        elevation: 0,
        title: TextField(
          controller: _ctrl,
          autofocus: true,
          onChanged: _onChanged,
          textInputAction: TextInputAction.search,
          style: const TextStyle(color: Colors.white, fontSize: 18),
          cursorColor: Colors.white,
          decoration: InputDecoration(
            hintText: S.t('search'),
            border: InputBorder.none,
            hintStyle: const TextStyle(color: Color(0xFFB8C2DE)),
          ),
        ),
        actions: [
          if (_ctrl.text.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.close_rounded),
              onPressed: () {
                _ctrl.clear();
                _onChanged('');
              },
            ),
        ],
        bottom: _loading
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2, color: Colors.white))
            : null,
      ),
      body: ListView(children: body),
    );
  }
}
