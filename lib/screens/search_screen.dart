import 'dart:async';
import 'package:flutter/material.dart';
import '../models/weather.dart';
import '../services/weather_api.dart';
import '../utils/strings.dart';

/// City search with debounced autocomplete. Returns the chosen Place.
class SearchScreen extends StatefulWidget {
  final WeatherApi api;
  const SearchScreen({super.key, required this.api});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _ctrl = TextEditingController();
  Timer? _debounce;
  List<Place> _results = [];
  bool _loading = false;

  static const presets = [
    Place(name: 'Kabul', region: 'کابل', country: 'Afghanistan', lat: 34.5553, lon: 69.2075),
    Place(name: 'Kandahar', region: 'کندهار', country: 'Afghanistan', lat: 31.6133, lon: 65.7101),
    Place(name: 'Herat', region: 'هرات', country: 'Afghanistan', lat: 34.3482, lon: 62.1997),
    Place(name: 'Mazar-i-Sharif', region: 'مزار شریف', country: 'Afghanistan', lat: 36.7090, lon: 67.1109),
    Place(name: 'Jalalabad', region: 'جلال اباد', country: 'Afghanistan', lat: 34.4265, lon: 70.4515),
    Place(name: 'Peshawar', region: 'پېښور', country: 'Pakistan', lat: 34.0151, lon: 71.5249),
    Place(name: 'Quetta', region: 'کوټه', country: 'Pakistan', lat: 30.1798, lon: 66.9750),
  ];

  void _onChanged(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      if (q.trim().length < 2) {
        setState(() => _results = []);
        return;
      }
      setState(() => _loading = true);
      try {
        final r = await widget.api.searchCities(q);
        if (mounted) setState(() => _results = r);
      } catch (_) {
        if (mounted) setState(() => _results = []);
      } finally {
        if (mounted) setState(() => _loading = false);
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
    final showPresets = _ctrl.text.trim().length < 2;
    final list = showPresets ? presets : _results;
    return Scaffold(
      backgroundColor: const Color(0xFF0F1A2B),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: TextField(
          controller: _ctrl,
          autofocus: true,
          onChanged: _onChanged,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            hintText: S.t('search'),
            border: InputBorder.none,
            hintStyle: const TextStyle(color: Colors.white54),
          ),
        ),
        bottom: _loading
            ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2))
            : null,
      ),
      body: list.isEmpty && !_loading
          ? Center(child: Text(S.t('noResults'), style: const TextStyle(color: Colors.white54)))
          : ListView.builder(
              itemCount: list.length,
              itemBuilder: (_, i) {
                final p = list[i];
                return ListTile(
                  leading: const Icon(Icons.location_city, color: Colors.white70),
                  title: Text(p.name, style: const TextStyle(color: Colors.white)),
                  subtitle: Text(p.subtitle, style: const TextStyle(color: Colors.white54)),
                  onTap: () => Navigator.pop(context, p),
                );
              },
            ),
    );
  }
}
