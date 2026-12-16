import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import '../horizon/almanac.dart';
import '../horizon/horizon_view.dart';
import '../models/weather.dart';
import '../services/background.dart';
import '../services/storage.dart';
import '../services/weather_api.dart';
import '../utils/strings.dart';
import '../utils/units.dart';
import '../widgets/ad_banner.dart';
import 'search_screen.dart';

/// What main() pre-loads so the first frame already shows weather.
class Boot {
  final List<Place> cities;
  final int selected;
  final Map<String, Forecast> cached;
  Boot(this.cities, this.selected, this.cached);
}

const kabul = Place(name: 'Kabul', region: 'Kabul', country: 'Afghanistan', lat: 34.5553, lon: 69.2075);

class HomeScreen extends StatefulWidget {
  final Boot boot;
  final Settings settings;
  final ValueChanged<Settings> onSettings;
  final ValueChanged<bool> onSkyDay;
  const HomeScreen(
      {super.key, required this.boot, required this.settings, required this.onSettings, required this.onSkyDay});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final _api = WeatherApi();
  final _store = Storage();
  late final List<Place> _cities = widget.boot.cities.isEmpty ? [kabul] : [...widget.boot.cities];
  late int _sel = widget.boot.selected.clamp(0, _cities.length - 1);
  late final Map<String, Forecast> _fc = {...widget.boot.cached};
  final Set<String> _loading = {};
  final Map<String, String> _error = {};
  final Set<String> _offline = {};
  late final PageController _pages = PageController(initialPage: _sel);
  Timer? _ticker;

  Place get _place => _cities[_sel];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _notifySky();
    // Show cached weather instantly, then refresh in the background.
    WidgetsBinding.instance.addPostFrameCallback((_) => _load(_place));
    _ticker = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {}); // keeps "updated x min ago" honest
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _pages.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final f = _fc[_place.key];
      if (f == null || DateTime.now().difference(f.fetchedAt) > const Duration(minutes: 30)) _load(_place);
    }
  }

  void _notifySky() {
    final f = _fc[_place.key];
    widget.onSkyDay(f?.current.isDay ?? true);
  }

  Future<void> _load(Place place, {bool force = false}) async {
    final k = place.key;
    if (_loading.contains(k)) return;
    final have = _fc[k];
    if (!force && have != null && DateTime.now().difference(have.fetchedAt) < const Duration(minutes: 10)) return;
    setState(() {
      _loading.add(k);
      _error.remove(k);
    });
    try {
      final f = await _api.fetch(place);
      if (!mounted) return;
      setState(() {
        _fc[k] = f;
        _offline.remove(k);
      });
      _store.saveForecast(f);
      if (place == _place) {
        Background.updateWidget(f);
        _notifySky();
      }
    } catch (e) {
      debugPrint('load failed: $e');
      if (!mounted) return;
      setState(() {
        if (_fc[k] != null) {
          _offline.add(k);
        } else {
          _error[k] = S.t('error');
        }
      });
    } finally {
      if (mounted) setState(() => _loading.remove(k));
    }
  }

  void _onPage(int i) {
    HapticFeedback.selectionClick();
    setState(() => _sel = i);
    _store.saveSelected(i);
    _notifySky();
    _load(_cities[i]);
  }

  void _goTo(int i) {
    if (i == _sel) return;
    _pages.animateToPage(i, duration: const Duration(milliseconds: 550), curve: Curves.easeInOutCubic);
  }

  Future<void> _addPlace(Place p) async {
    final idx = _cities.indexOf(p);
    if (idx >= 0) {
      _goTo(idx);
      return;
    }
    setState(() => _cities.add(p));
    await _store.saveCities(_cities);
    final cached = await _store.loadForecast(p);
    if (cached != null && mounted) setState(() => _fc[p.key] = cached);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_pages.hasClients) _pages.jumpToPage(_cities.length - 1);
    });
  }

  Future<void> _removePlace(Place p) async {
    if (_cities.length <= 1) return;
    final i = _cities.indexOf(p);
    if (i < 0) return;
    final current = _place;
    setState(() {
      _cities.removeAt(i);
      _fc.remove(p.key);
      final ni = _cities.indexOf(current);
      _sel = ni >= 0 ? ni : (_sel >= _cities.length ? _cities.length - 1 : _sel);
    });
    await _store.saveCities(_cities);
    await _store.saveSelected(_sel);
    _store.removeForecast(p);
    if (_pages.hasClients) _pages.jumpToPage(_sel);
    _load(_place);
  }

  Future<void> _search() async {
    final p = await Navigator.push<Place>(
      context,
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 420),
        reverseTransitionDuration: const Duration(milliseconds: 300),
        pageBuilder: (_, __, ___) => SearchScreen(api: _api, saved: _cities, onRemove: _removePlace),
        transitionsBuilder: (_, a, __, child) {
          final c = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
          return FadeTransition(
            opacity: c,
            child: SlideTransition(
                position: Tween(begin: const Offset(0, 0.06), end: Offset.zero).animate(c), child: child),
          );
        },
      ),
    );
    if (p != null) await _addPlace(p);
  }

  Future<void> _myLocation() async {
    final m = ScaffoldMessenger.of(context);
    void say(String t, {SnackBarAction? action}) {
      m
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(t), action: action));
    }

    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        say(S.t('locOff'),
            action: kIsWeb
                ? null
                : SnackBarAction(label: S.t('openSettings'), onPressed: () => Geolocator.openLocationSettings()));
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.deniedForever) {
        say(S.t('locDeniedForever'),
            action: kIsWeb
                ? null
                : SnackBarAction(label: S.t('openSettings'), onPressed: () => Geolocator.openAppSettings()));
        return;
      }
      if (perm == LocationPermission.denied) {
        say(S.t('locDenied'));
        return;
      }
      say(S.t('locating'));
      Position? pos;
      try {
        pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(accuracy: LocationAccuracy.low, timeLimit: Duration(seconds: 15)),
        );
      } catch (_) {
        if (!kIsWeb) pos = await Geolocator.getLastKnownPosition();
      }
      if (pos == null) {
        say(S.t('error'));
        return;
      }
      final name = await _api.reverseName(pos.latitude, pos.longitude) ?? '';
      final place = Place(name: name, lat: pos.latitude, lon: pos.longitude, gps: true);
      m.hideCurrentSnackBar();
      // Replace an older GPS entry instead of piling them up.
      final old = _cities.indexWhere((c) => c.gps);
      if (old >= 0 && _cities[old] != place) {
        setState(() => _cities[old] = place);
        await _store.saveCities(_cities);
        _goTo(old);
        if (old == _sel) _load(place, force: true);
      } else {
        await _addPlace(place);
      }
    } catch (_) {
      say(S.t('locDenied'));
    }
  }

  void _openAlmanac() {
    final f = _fc[_place.key];
    if (f == null) return;
    HapticFeedback.lightImpact();
    final pal = AlmanacPalette.of(f.current.isDay);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black38,
      builder: (_) => DraggableScrollableSheet(
        initialChildSize: 0.82,
        minChildSize: 0.4,
        maxChildSize: 0.96,
        expand: false,
        builder: (_, sc) => ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          child: Almanac(f: f, pal: pal, controller: sc),
        ),
      ),
    );
  }

  void _openSettings() {
    final f = _fc[_place.key];
    final pal = AlmanacPalette.of(f?.current.isDay ?? true);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: pal.bg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) {
        var s = widget.settings;
        return StatefulBuilder(builder: (ctx, set) {
          void upd(Settings n) {
            set(() => s = n);
            widget.onSettings(n);
          }

          final ts = TextStyle(color: pal.ink, fontSize: 15);
          Widget langTile(String? code, String label) {
            final on = s.language == code;
            return ListTile(
              dense: true,
              title: Text(label, style: ts.copyWith(fontWeight: on ? FontWeight.w800 : FontWeight.w500)),
              trailing: on ? Icon(Icons.check_rounded, color: pal.accent) : null,
              onTap: () => upd(code == null ? s.copyWith(systemLanguage: true) : s.copyWith(language: code)),
            );
          }

          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.7,
            maxChildSize: 0.95,
            builder: (_, sc) => ListView(controller: sc, padding: const EdgeInsets.fromLTRB(8, 12, 8, 24), children: [
              Center(
                child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(color: pal.rule, borderRadius: BorderRadius.circular(2))),
              ),
              ListTile(
                title: Text(S.t('settings'),
                    style: TextStyle(color: pal.ink, fontSize: 26, fontWeight: FontWeight.w800)),
              ),
              _sectionTitle(S.t('units'), pal),
              SwitchListTile(
                title: Text(S.t('fahrenheit'), style: ts),
                value: s.fahrenheit,
                onChanged: (v) => upd(s.copyWith(fahrenheit: v)),
              ),
              SwitchListTile(
                title: Text(S.t('mph'), style: ts),
                value: s.mph,
                onChanged: (v) => upd(s.copyWith(mph: v)),
              ),
              _sectionTitle(S.t('language'), pal),
              langTile(null, S.t('systemLang')),
              for (final code in S.supported) langTile(code, S.names[code]!),
              const SizedBox(height: 12),
              Center(child: Text(S.t('source'), style: TextStyle(color: pal.soft, fontSize: 11))),
            ]),
          );
        });
      },
    );
  }

  Widget _sectionTitle(String t, AlmanacPalette pal) => Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 18, 16, 4),
        child: Text(t.toUpperCase(),
            style: TextStyle(color: pal.soft, fontSize: 12, letterSpacing: 1.4, fontWeight: FontWeight.w700)),
      );

  String _status(Place p) {
    final f = _fc[p.key];
    if (f == null) return '';
    if (_offline.contains(p.key)) return S.t('offline');
    final mins = DateTime.now().difference(f.fetchedAt).inMinutes;
    return mins < 1 ? S.t('justNow') : S.f('updatedAgo', {'m': Units.num0(mins)});
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final top = MediaQuery.paddingOf(context).top;
    final f = _fc[_place.key];

    final pager = Stack(children: [
      ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(dragDevices: {
          PointerDeviceKind.touch,
          PointerDeviceKind.mouse,
          PointerDeviceKind.trackpad,
          PointerDeviceKind.stylus,
        }),
        child: PageView.builder(
          controller: _pages,
          scrollDirection: Axis.vertical,
          itemCount: _cities.length,
          onPageChanged: _onPage,
          itemBuilder: (_, i) => _cityPage(i, top, wide),
        ),
      ),
      Positioned(top: 0, left: 0, right: 0, child: _topBar(top)),
      if (_cities.length > 1)
        PositionedDirectional(
          end: 6,
          top: 0,
          bottom: 0,
          child: Center(child: _rail()),
        ),
    ]);

    return Scaffold(
      backgroundColor: const Color(0xFF14206A),
      bottomNavigationBar: const AdBanner(),
      body: wide && f != null
          ? Row(children: [
              Expanded(child: pager),
              SizedBox(
                width: 400,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 400),
                  child: Almanac(
                    key: ValueKey(f),
                    f: f,
                    pal: AlmanacPalette.of(f.current.isDay),
                    showHandle: false,
                  ),
                ),
              ),
            ])
          : pager,
    );
  }

  Widget _cityPage(int i, double top, bool wide) {
    final p = _cities[i];
    final f = _fc[p.key];
    if (f != null) {
      return HorizonView(
        key: ValueKey('h${p.key}'),
        f: f,
        active: i == _sel,
        padding: EdgeInsets.only(top: top + 78),
        onOpenAlmanac: wide ? null : _openAlmanac,
        showInsight: !wide,
      );
    }
    final err = _error[p.key];
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF14206A), Color(0xFF2A5FEA), Color(0xFF13C6D8)],
        ),
      ),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: err == null
              ? Column(mainAxisSize: MainAxisSize.min, children: [
                  const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)),
                  const SizedBox(height: 16),
                  Text(S.t('loading'), style: const TextStyle(color: Colors.white70)),
                ])
              : Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.cloud_off_rounded, color: Colors.white, size: 56),
                  const SizedBox(height: 12),
                  Text(err, style: const TextStyle(color: Colors.white, fontSize: 16), textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: const Color(0xFF14206A)),
                    onPressed: () => _load(p, force: true),
                    icon: const Icon(Icons.refresh_rounded),
                    label: Text(S.t('retry')),
                  ),
                ]),
        ),
      ),
    );
  }

  static const _tsh = [Shadow(color: Color(0x88000000), blurRadius: 10)];

  Widget _topBar(double top) {
    final p = _place;
    final busy = _loading.contains(p.key);
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(20, top + 10, 8, 0),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 350),
            transitionBuilder: (c, a) => FadeTransition(
              opacity: a,
              child: SlideTransition(position: Tween(begin: const Offset(0, 0.3), end: Offset.zero).animate(a), child: c),
            ),
            child: Column(
              key: ValueKey(p.key),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Image.asset('assets/brand/logo.png', width: 18, height: 18),
                  const SizedBox(width: 6),
                  Text(S.t('app').toUpperCase(),
                      style: const TextStyle(
                          color: Colors.white70, fontSize: 11, letterSpacing: 2.2, fontWeight: FontWeight.w800, shadows: _tsh)),
                ]),
                const SizedBox(height: 2),
                Text(p.display,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800, height: 1.1, shadows: _tsh)),
                GestureDetector(
                  onTap: () => _load(p, force: true),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (busy)
                      const Padding(
                        padding: EdgeInsetsDirectional.only(end: 6),
                        child: SizedBox(width: 10, height: 10, child: CircularProgressIndicator(strokeWidth: 1.6, color: Colors.white)),
                      )
                    else if (_offline.contains(p.key))
                      const Padding(
                        padding: EdgeInsetsDirectional.only(end: 4),
                        child: Icon(Icons.cloud_off_rounded, size: 13, color: Colors.white70),
                      ),
                    Flexible(
                      child: Text(_status(p),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white70, fontSize: 12, shadows: _tsh)),
                    ),
                  ]),
                ),
              ],
            ),
          ),
        ),
        _iconBtn(Icons.near_me_rounded, S.t('myLocation'), _myLocation),
        _iconBtn(Icons.add_location_alt_rounded, S.t('addCity'), _search),
        _iconBtn(Icons.tune_rounded, S.t('settings'), _openSettings),
      ]),
    );
  }

  Widget _iconBtn(IconData i, String tip, VoidCallback onTap) => IconButton(
        onPressed: onTap,
        tooltip: tip,
        icon: Icon(i, color: Colors.white, shadows: _tsh),
      );

  Widget _rail() => Column(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(_cities.length, (i) {
          final on = i == _sel;
          return GestureDetector(
            onTap: () => _goTo(i),
            child: Tooltip(
              message: _cities[i].display,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                margin: const EdgeInsets.symmetric(vertical: 4),
                width: 6,
                height: on ? 26 : 6,
                decoration: BoxDecoration(
                  color: on ? Colors.white : Colors.white54,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
          );
        }),
      );
}
