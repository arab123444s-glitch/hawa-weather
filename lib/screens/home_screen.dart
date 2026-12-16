import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../models/weather.dart';
import '../services/background.dart';
import '../services/storage.dart';
import '../services/weather_api.dart';
import '../utils/insights.dart';
import '../utils/strings.dart';
import '../utils/units.dart';
import '../widgets/ad_banner.dart';
import '../widgets/sections.dart';
import '../widgets/sky_background.dart';
import 'search_screen.dart';

class HomeScreen extends StatefulWidget {
  final Settings settings;
  final ValueChanged<Settings> onSettings;
  const HomeScreen({super.key, required this.settings, required this.onSettings});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _api = WeatherApi();
  final _store = Storage();
  static const _kabul = Place(name: 'Kabul', region: 'کابل', country: 'Afghanistan', lat: 34.5553, lon: 69.2075);

  List<Place> _cities = [];
  int _sel = 0;
  final Map<int, Forecast> _cache = {};
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    _cities = await _store.loadCities();
    if (_cities.isEmpty) _cities = [_kabul];
    _sel = (await _store.loadSelected()).clamp(0, _cities.length - 1);
    await _load();
  }

  Future<void> _load() async {
    final place = _cities[_sel];
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final f = await _api.fetch(place);
      if (!mounted) return;
      setState(() => _cache[place.hashCode] = f);
      Background.updateWidget(f);
    } catch (e) {
      if (mounted) setState(() => _error = S.t('error'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _select(int i) async {
    setState(() => _sel = i);
    _store.saveSelected(i);
    await _load();
  }

  Future<void> _addPlace(Place p) async {
    final idx = _cities.indexOf(p);
    if (idx >= 0) return _select(idx);
    setState(() => _cities.add(p));
    await _store.saveCities(_cities);
    await _select(_cities.length - 1);
  }

  Future<void> _removePlace(int i) async {
    if (_cities.length <= 1) return;
    setState(() {
      _cities.removeAt(i);
      if (_sel >= _cities.length) _sel = _cities.length - 1;
    });
    await _store.saveCities(_cities);
    await _select(_sel);
  }

  Future<void> _search() async {
    final p = await Navigator.push<Place>(
      context,
      MaterialPageRoute(builder: (_) => SearchScreen(api: _api)),
    );
    if (p != null) await _addPlace(p);
  }

  Future<void> _myLocation() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) throw 'off';
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) throw 'denied';
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.low),
      );
      await _addPlace(Place(name: S.t('myLocation'), lat: pos.latitude, lon: pos.longitude));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(S.t('locDenied'))));
      }
    }
  }

  void _openSettings() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF16233A),
      builder: (ctx) {
        var s = widget.settings;
        return StatefulBuilder(builder: (ctx, set) {
          void upd(Settings n) {
            set(() => s = n);
            widget.onSettings(n);
          }

          return SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(title: Text(S.t('settings'), style: const TextStyle(fontWeight: FontWeight.bold))),
              SwitchListTile(
                title: Text(S.t('fahrenheit')),
                value: s.fahrenheit,
                onChanged: (v) => upd(Settings(fahrenheit: v, mph: s.mph, english: s.english)),
              ),
              SwitchListTile(
                title: Text(S.t('mph')),
                value: s.mph,
                onChanged: (v) => upd(Settings(fahrenheit: s.fahrenheit, mph: v, english: s.english)),
              ),
              SwitchListTile(
                title: Text(S.t('english')),
                value: s.english,
                onChanged: (v) => upd(Settings(fahrenheit: s.fahrenheit, mph: s.mph, english: v)),
              ),
            ]),
          );
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final place = _cities.isEmpty ? _kabul : _cities[_sel];
    final f = _cache[place.hashCode];
    return Scaffold(
      bottomNavigationBar: const AdBanner(),
      body: SkyBackground(
        code: f?.current.code ?? 0,
        isDay: f?.current.isDay ?? true,
        child: SafeArea(
          child: RefreshIndicator(
            onRefresh: _load,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 900),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  children: [
                    _topBar(),
                    const SizedBox(height: 8),
                    _cityChips(),
                    if (f == null && _loading)
                      const Padding(
                        padding: EdgeInsets.only(top: 160),
                        child: Center(child: CircularProgressIndicator(color: Colors.white)),
                      ),
                    if (f == null && _error != null) _errorView(),
                    if (f != null) ..._content(f),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _topBar() => Row(children: [
        Text(S.t('app'), style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(S.t('tagline'),
              style: const TextStyle(color: Colors.white70, fontSize: 12), overflow: TextOverflow.ellipsis),
        ),
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(8),
            child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
          ),
        IconButton(onPressed: _myLocation, icon: const Icon(Icons.my_location, color: Colors.white), tooltip: S.t('myLocation')),
        IconButton(onPressed: _search, icon: const Icon(Icons.search, color: Colors.white), tooltip: S.t('search')),
        IconButton(onPressed: _openSettings, icon: const Icon(Icons.tune, color: Colors.white), tooltip: S.t('settings')),
      ]);

  Widget _cityChips() => SizedBox(
        height: 40,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: _cities.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, i) => GestureDetector(
            onLongPress: () => _removePlace(i),
            child: ChoiceChip(
              label: Text(_cities[i].name),
              selected: i == _sel,
              onSelected: (_) => _select(i),
              selectedColor: Colors.white,
              backgroundColor: Colors.white24,
              labelStyle: TextStyle(color: i == _sel ? Colors.black87 : Colors.white),
              showCheckmark: false,
              side: BorderSide.none,
            ),
          ),
        ),
      );

  Widget _errorView() => Padding(
        padding: const EdgeInsets.only(top: 140),
        child: Column(children: [
          const Icon(Icons.cloud_off, color: Colors.white, size: 56),
          const SizedBox(height: 12),
          Text(_error!, style: const TextStyle(color: Colors.white), textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton(onPressed: _load, child: Text(S.t('retry'))),
        ]),
      );

  List<Widget> _content(Forecast f) {
    const gap = SizedBox(height: 14);
    return [
      CurrentHero(f),
      AlertsBanner(Insights.alerts(f)),
      gap,
      SummaryCard(f),
      gap,
      NowcastCard(f),
      gap,
      HourlyCard(f),
      gap,
      DailyCard(f),
      gap,
      DetailsGrid(f),
      gap,
      ActivitiesCard(f),
      gap,
      Center(
        child: Text(
          '${S.t('updated')}: ${Units.hm(f.fetchedAt)}  ·  ${S.t('source')}',
          style: const TextStyle(color: Colors.white60, fontSize: 11),
          textAlign: TextAlign.center,
        ),
      ),
    ];
  }
}
