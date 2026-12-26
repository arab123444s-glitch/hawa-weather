import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:geolocator/geolocator.dart';
import 'package:startapp_sdk/startapp.dart' show StartAppBannerType;
import '../models/weather.dart';
import '../services/background.dart';
import '../services/storage.dart';
import '../services/weather_api.dart';
import '../ui/cards.dart';
import '../ui/sky_scene.dart';
import '../ui/style.dart';
import '../ui/wx_icon.dart';
import '../utils/insights.dart';
import '../utils/strings.dart';
import '../utils/units.dart';
import '../utils/wmo.dart';
import '../widgets/ad_banner.dart';
import 'cities_screen.dart';
import 'map_screen.dart';
import 'radar_screen.dart';
import 'settings_screen.dart';

/// What main() pre-loads so the first frame already shows weather.
class Boot {
  final List<Place> cities;
  final int selected;
  final Map<String, Forecast> cached;

  /// No saved cities yet: try GPS once on start.
  final bool firstRun;

  /// Kept for storage compatibility (old "drag the graph" hint).
  final bool hintSeen;
  Boot(this.cities, this.selected, this.cached, {this.firstRun = false, this.hintSeen = true});
}

const kabul = Place(name: 'Kabul', region: 'Kabul', country: 'Afghanistan', lat: 34.5553, lon: 69.2075);

class HomeScreen extends StatefulWidget {
  final Boot boot;
  final Settings settings;
  final ValueChanged<Settings> onSettings;
  const HomeScreen({super.key, required this.boot, required this.settings, required this.onSettings});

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
  final Map<String, double> _offsets = {};
  final _scrollY = ValueNotifier<double>(0);
  Timer? _ticker;
  Timer? _retry;
  StreamSubscription<List<ConnectivityResult>>? _net;

  Place get _place => _cities[_sel];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _load(_place);
      if (widget.boot.firstRun) _myLocation(auto: true);
      // Widgets always show the ★ city in the current language/units.
      final home = _fc[_cities.first.key];
      if (home != null) Background.updateWidget(home);
    });
    // Every minute: re-cut each saved forecast for the time now. Once the data is
    // older than 30 min, "current" (temperature, sky, rain animation, day/night)
    // comes from the saved hourly / 15-minute forecast, so a shower that ended
    // offline does not keep "raining" on screen.
    _ticker = Timer.periodic(const Duration(minutes: 1), (_) => _reslice());
    // Refresh as soon as the internet comes back.
    try {
      _net = Connectivity().onConnectivityChanged.listen((r) {
        if (r.any((x) => x != ConnectivityResult.none)) _onNetwork();
      });
    } catch (_) {}
  }

  void _reslice() {
    if (!mounted) return;
    final home = _fc[_cities.first.key];
    final wasDerived = home?.derived ?? false;
    setState(() => _fc.updateAll((_, f) => f.resliced()));
    final now = _fc[_cities.first.key];
    // Keep the home-screen widget in step with what the app shows.
    if (now != null && (now.derived || wasDerived) && DateTime.now().minute % 15 == 0) Background.updateWidget(now);
  }

  void _onNetwork() {
    final f = _fc[_place.key];
    if (_offline.isNotEmpty || f == null || f.age > const Duration(minutes: 10)) {
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) _load(_place, force: true);
      });
    }
  }

  /// While offline, try again every 3 minutes (cheap: one request).
  void _scheduleRetry() {
    _retry?.cancel();
    if (_offline.isEmpty && _error.isEmpty) return;
    _retry = Timer(const Duration(minutes: 3), () {
      if (mounted) _load(_place, force: true);
    });
  }

  @override
  void didUpdateWidget(HomeScreen old) {
    super.didUpdateWidget(old);
    final a = old.settings, b = widget.settings;
    if (a.language != b.language ||
        a.geoLanguage != b.geoLanguage ||
        a.fahrenheit != b.fahrenheit ||
        a.mph != b.mph ||
        a.h24 != b.h24) {
      final home = _fc[_cities.first.key];
      if (home != null) Background.updateWidget(home);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _retry?.cancel();
    _net?.cancel();
    _pages.dispose();
    _scrollY.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _reslice();
      final f = _fc[_place.key];
      if (f == null || f.age > const Duration(minutes: 10) || _offline.contains(_place.key)) {
        _load(_place, force: true);
      }
    }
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
      final wasOffline = _offline.contains(k) || (have != null && have.derived);
      setState(() {
        _fc[k] = f;
        _offline.remove(k);
        _error.remove(k);
      });
      _store.saveForecast(f);
      if (place == _cities.first) {
        Background.afterFetch(f, widget.settings);
      }
      if (wasOffline && _offline.isEmpty) {
        HapticFeedback.lightImpact();
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text('🌐 ${S.t('nOnline')}', style: Hw.t(16))));
        Background.notifyOnline(f);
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
      _scheduleRetry();
    }
  }

  void _onPage(int i) {
    if (i == _sel || i < 0 || i >= _cities.length) return;
    HapticFeedback.selectionClick();
    setState(() => _sel = i);
    _scrollY.value = _offsets[_cities[i].key] ?? 0;
    _store.saveSelected(i);
    _load(_cities[i]);
  }

  void _goTo(int i) {
    if (i < 0 || i >= _cities.length) return;
    if (_pages.hasClients) {
      _pages.animateToPage(i, duration: const Duration(milliseconds: 520), curve: Curves.easeOutCubic);
    }
    _onPage(i);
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
    WidgetsBinding.instance.addPostFrameCallback((_) => _goTo(_cities.length - 1));
  }

  Future<void> _removePlace(Place p) async {
    if (_cities.length <= 1) return;
    final i = _cities.indexOf(p);
    if (i < 0) return;
    final current = _place;
    final wasHome = i == 0;
    setState(() {
      _cities.removeAt(i);
      _fc.remove(p.key);
      final ni = _cities.indexOf(current);
      _sel = ni >= 0 ? ni : (_sel >= _cities.length ? _cities.length - 1 : _sel);
    });
    if (_pages.hasClients) _pages.jumpToPage(_sel);
    await _store.saveCities(_cities);
    await _store.saveSelected(_sel);
    _store.removeForecast(p);
    if (wasHome) {
      final home = _fc[_cities.first.key];
      if (home != null) Background.updateWidget(home);
    }
    _load(_place);
  }

  /// The home city (★, first in the list) is the one used by widgets and alerts.
  Future<void> _makeHome(Place p) async {
    final i = _cities.indexOf(p);
    if (i <= 0) return;
    final current = _place;
    setState(() {
      _cities.removeAt(i);
      _cities.insert(0, p);
      _sel = _cities.indexOf(current);
    });
    if (_pages.hasClients) _pages.jumpToPage(_sel);
    await _store.saveCities(_cities);
    await _store.saveSelected(_sel);
    final f = _fc[p.key];
    if (f != null) {
      Background.updateWidget(f);
    } else {
      _load(p, force: true);
    }
  }

  Future<void> _openCities() async {
    AdBreak.prepare();
    final r = await Navigator.push<Object>(
      context,
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 420),
        reverseTransitionDuration: const Duration(milliseconds: 300),
        pageBuilder: (_, __, ___) => CitiesScreen(
          api: _api,
          saved: _cities,
          forecasts: _fc,
          onRemove: _removePlace,
          onMakeHome: _makeHome,
          onLoad: (p) => _load(p),
        ),
        transitionsBuilder: (_, a, __, child) {
          final c = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
          return FadeTransition(
            opacity: c,
            child: SlideTransition(position: Tween(begin: const Offset(0, .05), end: Offset.zero).animate(c), child: child),
          );
        },
      ),
    );
    if (!mounted) return;
    if (r == null) AdBreak.maybeShow(); // closed the cities screen without a choice
    if (r is Place) {
      await _addPlace(r);
    } else if (r == CitiesScreen.gps) {
      _myLocation();
    } else if (r == CitiesScreen.map) {
      _openMap();
    }
  }

  Future<void> _openRadar() async {
    final f = _fc[_place.key];
    AdBreak.prepare();
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RadarScreen(place: _place, utcOffset: f?.utcOffset ?? DateTime.now().timeZoneOffset),
      ),
    );
    AdBreak.maybeShow(); // natural break: back from the radar
  }

  Future<void> _openMap() async {
    final p = await Navigator.push<Place>(context, MaterialPageRoute(builder: (_) => MapScreen(api: _api)));
    if (p != null) await _addPlace(p);
  }

  void _openSettings() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SettingsScreen(
          settings: widget.settings,
          onChanged: (s) {
            widget.onSettings(s);
            if (s.nMorning != widget.settings.nMorning || s.morningMin != widget.settings.morningMin) {
              Background.scheduleMorning(s);
            }
          },
        ),
      ),
    );
  }

  void _refreshTap(Place p) {
    final f = _fc[p.key];
    if (f != null && !_offline.contains(p.key) && DateTime.now().difference(f.fetchedAt) < const Duration(minutes: 10)) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(S.t('upToDate'), style: Hw.t(16))));
      return;
    }
    _load(p, force: true);
  }

  Future<void> _myLocation({bool auto = false}) async {
    final m = ScaffoldMessenger.of(context);
    void say(String t, {SnackBarAction? action}) {
      if (auto && action == null && t != S.t('locating')) return;
      m
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(t, style: Hw.t(16)), action: action));
    }

    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        if (auto) return;
        say(S.t('locOff'),
            action: kIsWeb
                ? null
                : SnackBarAction(label: S.t('openSettings'), onPressed: () => Geolocator.openLocationSettings()));
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.deniedForever) {
        if (auto) return;
        say(S.t('locDeniedForever'),
            action:
                kIsWeb ? null : SnackBarAction(label: S.t('openSettings'), onPressed: () => Geolocator.openAppSettings()));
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
      if (!mounted) return;
      if (pos == null) {
        m.hideCurrentSnackBar();
        say(S.t('error'));
        return;
      }
      final (name, country) = await _api.reverse(pos.latitude, pos.longitude);
      if (!mounted) return;
      _autoLanguage(country);
      final place = Place(name: name ?? '', lat: pos.latitude, lon: pos.longitude, gps: true);
      m.hideCurrentSnackBar();
      final old = _cities.indexWhere((c) => c.gps);
      if (auto && old < 0 && _cities.length == 1 && _cities.first == kabul) {
        setState(() {
          _cities[0] = place;
          _fc.remove(kabul.key);
        });
        await _store.saveCities(_cities);
        _load(place, force: true);
      } else if (old >= 0 && _cities[old] != place) {
        setState(() => _cities[old] = place);
        await _store.saveCities(_cities);
        _goTo(old);
        _load(place, force: true);
      } else {
        await _addPlace(place);
      }
    } catch (_) {
      if (!auto) say(S.t('locDenied'));
    }
  }

  /// "Automatic (by location)": follow the country we are in, unless the user picked a language.
  void _autoLanguage(String? country) {
    if (country == null || widget.settings.language != null) return;
    final code = S.forCountry(country);
    if (code != widget.settings.geoLanguage || S.lang != code) {
      widget.onSettings(widget.settings.copyWith(geoLanguage: code));
    }
  }

  String _status(Place p) {
    final f = _fc[p.key];
    if (f == null) return '';
    if (f.derived) return S.f('agoForecast', {'t': Units.ago(f.age)});
    if (_offline.contains(p.key)) return S.t('offline');
    final mins = f.age.inMinutes;
    return mins < 1 ? S.t('justNow') : S.f('updatedAgo', {'m': Units.num0(mins)});
  }

  static const _barH = 64.0;
  static const _sh = [Shadow(color: Color(0x66000000), blurRadius: 12)];

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final f = _fc[_place.key];
    return Scaffold(
      backgroundColor: Hw.bg,
      bottomNavigationBar: const AdBanner(),
      body: Stack(children: [
        Positioned.fill(
          child: SkyScene(params: SkyParams.of(f), motion: widget.settings.motion, scroll: _scrollY),
        ),
        Positioned.fill(
          child: PageView.builder(
            controller: _pages,
            itemCount: _cities.length,
            onPageChanged: _onPage,
            itemBuilder: (_, i) => _cityPage(i, top),
          ),
        ),
        Positioned(top: 0, left: 0, right: 0, child: _topBar(top, f)),
      ]),
    );
  }

  /// Gear (settings) · page dots / collapsed "7° City" · + (cities).
  Widget _topBar(double top, Forecast? f) {
    return ValueListenableBuilder<double>(
      valueListenable: _scrollY,
      builder: (_, y, __) {
        final k = ((y - 330) / 80).clamp(0.0, 1.0); // collapsed "7° City" title
        final bg = ((y - 60) / 160).clamp(0.0, 1.0); // bar turns solid as cards slide under it
        return Container(
          height: top + _barH,
          padding: EdgeInsets.only(top: top),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [const Color(0xFF0A1022).withValues(alpha: .97 * bg), const Color(0xFF0E1530).withValues(alpha: .93 * bg)],
            ),
          ),
          child: Directionality(
            textDirection: TextDirection.ltr, // gear left, + right in every language (as in the design)
            child: Row(children: [
              IconButton(
                tooltip: S.t('settings'),
                iconSize: 30,
                onPressed: _openSettings,
                icon: const Icon(Icons.settings_rounded, color: Colors.white, shadows: _sh),
              ),
              Expanded(
                child: Directionality(
                  textDirection: S.rtl ? TextDirection.rtl : TextDirection.ltr,
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    if (f != null)
                      Opacity(
                        opacity: k,
                        child: Text(
                          '${Units.temp(f.current.temp)}  ${_place.display}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Hw.t(18, w: FontWeight.w700).copyWith(shadows: _sh),
                        ),
                      ),
                    if (_cities.length > 1) ...[
                      const SizedBox(height: 4),
                      _dots(),
                    ],
                  ]),
                ),
              ),
              IconButton(
                tooltip: S.t('cities'),
                iconSize: 32,
                onPressed: _openCities,
                icon: const Icon(Icons.add_rounded, color: Colors.white, shadows: _sh),
              ),
            ]),
          ),
        );
      },
    );
  }

  Widget _dots() => Row(mainAxisSize: MainAxisSize.min, children: [
        for (int i = 0; i < _cities.length; i++)
          GestureDetector(
            onTap: () => _goTo(i),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              margin: const EdgeInsets.symmetric(horizontal: 3),
              width: i == _sel ? 9 : 6,
              height: i == _sel ? 9 : 6,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: i == _sel ? 1 : .45),
              ),
            ),
          ),
      ]);

  Widget _cityPage(int i, double top) {
    final p = _cities[i];
    final f = _fc[p.key];
    if (f == null) return _emptyPage(p);
    final wide = MediaQuery.sizeOf(context).width >= 700;
    final alerts = Insights.alerts(f);
    final tiles = <Widget>[
      PressureTile(f: f),
      WindTile(f: f),
      HumidityTile(f: f),
      FeelsTile(f: f),
      CloudsTile(f: f),
      UvTile(f: f),
      if (f.air != null) AirTile(air: f.air!),
    ];
    final cards = <Widget>[
      if (alerts.isNotEmpty) AlertsCard(alerts: alerts),
      HourlyCard(f: f),
      DaysCard(f: f),
      if (isMobile) const AdBanner(type: StartAppBannerType.MREC),
      PrecipCard(f: f),
      RadarCard(onTap: _openRadar, wet: f.nowcast.any((v) => v >= 0.1) || f.hours.take(3).any((h) => h.rainChance >= 50)),
      SunMoonCard(f: f),
      for (int k = 0; k < tiles.length; k += 2) TileRow(tiles[k], k + 1 < tiles.length ? tiles[k + 1] : null),
      ActivitiesCard(f: f),
      MapCard(onTap: _openMap),
      _footer(f),
    ];
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.depth == 0 && n.metrics.axis == Axis.vertical) {
          _offsets[p.key] = n.metrics.pixels;
          if (i == _sel) _scrollY.value = n.metrics.pixels;
        }
        return false;
      },
      child: RefreshIndicator(
        edgeOffset: top + _barH,
        onRefresh: () {
          HapticFeedback.mediumImpact();
          return _load(p, force: true);
        },
        child: CustomScrollView(
          key: PageStorageKey('city-${p.key}'),
          physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
          slivers: [
            SliverToBoxAdapter(child: SizedBox(height: top + _barH - 6)),
            SliverToBoxAdapter(child: _hero(p, f, i)),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(14, 22, 14, 28),
              sliver: SliverList.list(children: [
                for (final c in cards)
                  Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: wide ? 640 : double.infinity),
                      child: Padding(padding: const EdgeInsets.only(bottom: 14), child: c),
                    ),
                  ),
              ]),
            ),
          ],
        ),
      ),
    );
  }

  Widget _hero(Place p, Forecast f, int i) {
    final c = f.current;
    final d = f.days.first;
    final now = f.localNow;
    final busy = _loading.contains(p.key);
    final tc = Hw.tempColor(c.temp);
    final sky = Wmo.sky(c.code);
    // Condition style: clear nights thin, storms heavy.
    final weight = switch (sky) {
      Sky.storm => FontWeight.w600,
      Sky.rain || Sky.snow => FontWeight.w300,
      Sky.clear when !c.isDay => FontWeight.w200,
      _ => FontWeight.w200,
    };
    return Column(children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (p.gps) const Padding(padding: EdgeInsetsDirectional.only(end: 6), child: Icon(Icons.near_me_rounded, color: Colors.white, size: 20)),
          Flexible(
            child: Text(p.display,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Hw.t(30, w: FontWeight.w700).copyWith(shadows: _sh)),
          ),
          if (i == 0)
            const Padding(
              padding: EdgeInsetsDirectional.only(start: 6),
              child: Icon(Icons.star_rounded, color: Color(0xFFFFD54F), size: 20),
            ),
        ]),
      ),
      const SizedBox(height: 2),
      Text('${S.weekdayLong(now)} · ${Units.hm(now)}', style: Hw.t(15.5, c: Hw.soft).copyWith(shadows: _sh)),
      ShaderMask(
        shaderCallback: (r) => LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white, Color.lerp(Colors.white, tc, .55)!],
        ).createShader(r),
        child: Text(
          Units.tempRaw(c.temp),
          textDirection: TextDirection.ltr,
          style: Hw.num(124, w: weight, h: 1.08, ls: -2).copyWith(shadows: const [Shadow(color: Color(0x33000000), blurRadius: 24)]),
        ),
      ),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        WxIcon(c.code, day: c.isDay, size: 34),
        const SizedBox(width: 8),
        Flexible(child: Text(Wmo.text(c.code), style: Hw.t(21, w: FontWeight.w600).copyWith(shadows: _sh))),
      ]),
      const SizedBox(height: 6),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Text(
          '${S.t('feels')} ${Units.temp(c.feelsLike)}  ·  ${S.t('low')} ${Units.temp(d.min)}  ·  ${S.t('high')} ${Units.temp(d.max)}',
          textAlign: TextAlign.center,
          style: Hw.t(15.5, c: Hw.soft).copyWith(shadows: _sh),
        ),
      ),
      const SizedBox(height: 16),
      // "Today in one line" — plain words, at the top.
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 350),
            child: Container(
              key: ValueKey(Insights.dayLine(f)),
              padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: AlignmentDirectional.topStart,
                  end: AlignmentDirectional.bottomEnd,
                  colors: [Colors.white.withValues(alpha: .20), Colors.white.withValues(alpha: .08)],
                ),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: Colors.white.withValues(alpha: .22)),
                boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 18, offset: Offset(0, 6))],
              ),
              child: Row(children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: Colors.black.withValues(alpha: .18), shape: BoxShape.circle),
                  child: Center(child: WxIcon(Insights.dayLineCode(f), day: c.isDay, size: 28)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(S.t('todaySum'), style: Hw.t(12.5, w: FontWeight.w700, c: Hw.faint)),
                    const SizedBox(height: 2),
                    Text(Insights.dayLine(f), style: Hw.t(17, w: FontWeight.w700, h: 1.35)),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
      const SizedBox(height: 12),
      Semantics(
        button: true,
        label: _status(p),
        child: GestureDetector(
          onTap: () => _refreshTap(p),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: f.derived ? const Color(0x55FFB020) : Colors.black.withValues(alpha: .18),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: f.derived ? const Color(0x99FFC94D) : Colors.transparent),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (busy)
                const SizedBox(width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              else
                Icon(
                    f.derived
                        ? Icons.history_rounded
                        : _offline.contains(p.key)
                            ? Icons.cloud_off_rounded
                            : Icons.refresh_rounded,
                    size: 16,
                    color: f.derived ? const Color(0xFFFFE08A) : Hw.soft),
              const SizedBox(width: 6),
              Flexible(
                child: Text(_status(p),
                    style: Hw.t(13.5, w: f.derived ? FontWeight.w700 : FontWeight.w500, c: f.derived ? Colors.white : Hw.soft)),
              ),
            ]),
          ),
        ),
      ),
    ]);
  }

  Widget _footer(Forecast f) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          '${S.t('updated')}: ${Units.hm(f.fetchedAt)}\n'
          '${f.models.length >= 2 ? '${S.f('modelsUsed', {'n': Units.num0(f.models.length)})}\n' : ''}'
          '${f.source == 'met' ? 'Weather data: MET Norway (CC BY 4.0)' : 'Weather data: Open-Meteo (CC BY 4.0) · MET Norway (CC BY 4.0)'}\n'
          '${S.t('osm')}',
          textAlign: TextAlign.center,
          style: Hw.t(12.5, c: Hw.faint, h: 1.6),
        ),
      );

  Widget _emptyPage(Place p) {
    final err = _error[p.key];
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          child: err == null
              ? Column(key: const ValueKey('load'), mainAxisSize: MainAxisSize.min, children: [
                  Text(p.display, style: Hw.t(30, w: FontWeight.w700)),
                  const SizedBox(height: 26),
                  const _Pulse(child: Icon(Icons.cloud_rounded, color: Colors.white, size: 64)),
                  const SizedBox(height: 18),
                  Text(S.t('loading'), style: Hw.t(17, c: Hw.soft)),
                ])
              : Container(
                  key: const ValueKey('err'),
                  padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: .08),
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(color: Hw.border),
                  ),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                      width: 84,
                      height: 84,
                      decoration: BoxDecoration(color: Colors.white.withValues(alpha: .12), shape: BoxShape.circle),
                      child: const Icon(Icons.wifi_off_rounded, color: Colors.white, size: 44),
                    ),
                    const SizedBox(height: 16),
                    Text(p.display, style: Hw.t(22, w: FontWeight.w700)),
                    const SizedBox(height: 8),
                    Text(S.t('noDataYet'), style: Hw.t(16.5, c: Hw.soft, h: 1.4), textAlign: TextAlign.center),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: Hw.bg,
                        minimumSize: const Size(180, 56),
                        shape: const StadiumBorder(),
                        textStyle: Hw.t(17, w: FontWeight.w700),
                      ),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        _load(p, force: true);
                      },
                      icon: const Icon(Icons.refresh_rounded),
                      label: Text(S.t('retry')),
                    ),
                  ]),
                ),
        ),
      ),
    );
  }
}

/// Gentle breathing animation for the loading icon.
class _Pulse extends StatefulWidget {
  final Widget child;
  const _Pulse({required this.child});
  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat(reverse: true);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: Tween(begin: .45, end: 1.0).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut)),
        child: ScaleTransition(
          scale: Tween(begin: .92, end: 1.04).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut)),
          child: widget.child,
        ),
      );
}
