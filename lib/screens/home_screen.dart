import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import '../horizon/almanac.dart';
import '../horizon/day_list.dart';
import '../horizon/horizon_view.dart';
import '../utils/insights.dart';
import '../models/weather.dart';
import '../services/background.dart';
import '../services/storage.dart';
import '../services/weather_api.dart';
import '../utils/strings.dart';
import '../utils/units.dart';
import '../widgets/ad_banner.dart';
import 'map_screen.dart';
import 'search_screen.dart';

/// What main() pre-loads so the first frame already shows weather.
class Boot {
  final List<Place> cities;
  final int selected;
  final Map<String, Forecast> cached;

  /// No saved cities yet: try GPS once on start.
  final bool firstRun;

  /// The "drag the graph" hint was already shown.
  final bool hintSeen;
  Boot(this.cities, this.selected, this.cached, {this.firstRun = false, this.hintSeen = true});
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
  final Map<String, GlobalKey<HorizonViewState>> _hKeys = {};
  final _scroll = ScrollController();
  bool _scrolled = false;
  late bool _hintSeen = widget.boot.hintSeen;
  Timer? _ticker;

  Place get _place => _cities[_sel];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _notifySky();
    // Show cached weather instantly, then refresh in the background.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _load(_place);
      if (widget.boot.firstRun) _myLocation(auto: true);
    });
    _scroll.addListener(() {
      final s = _scroll.hasClients && _scroll.offset > 24;
      if (s != _scrolled) setState(() => _scrolled = s);
    });
    _ticker = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {}); // keeps "updated x min ago" honest
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _scroll.dispose();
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
      if (place == _cities.first) Background.updateWidget(f);
      if (place == _place) _notifySky();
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

  void _goTo(int i) {
    if (i == _sel || i < 0 || i >= _cities.length) return;
    HapticFeedback.selectionClick();
    setState(() => _sel = i);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _store.saveSelected(i);
    _notifySky();
    _load(_cities[i]);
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
    _goTo(_cities.length - 1);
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
    _load(_place);
  }

  Future<void> _search() async {
    final p = await Navigator.push<Place>(
      context,
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 420),
        reverseTransitionDuration: const Duration(milliseconds: 300),
        pageBuilder: (_, __, ___) =>
            SearchScreen(api: _api, saved: _cities, onRemove: _removePlace, onMakeHome: _makeHome),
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

  Future<void> _openMap() async {
    final p = await Navigator.push<Place>(
      context,
      MaterialPageRoute(builder: (_) => MapScreen(api: _api)),
    );
    if (p != null) await _addPlace(p);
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
    await _store.saveCities(_cities);
    await _store.saveSelected(_sel);
    final f = _fc[p.key];
    if (f != null) Background.updateWidget(f);
  }

  void _refreshTap(Place p) {
    final f = _fc[p.key];
    if (f != null && !_offline.contains(p.key) && DateTime.now().difference(f.fetchedAt) < const Duration(minutes: 10)) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(S.t('upToDate'), style: const TextStyle(fontSize: 16))));
      return;
    }
    _load(p, force: true);
  }

  Future<void> _myLocation({bool auto = false}) async {
    final m = ScaffoldMessenger.of(context);
    void say(String t, {SnackBarAction? action}) {
      if (auto && action == null && t != S.t('locating')) return; // stay quiet on the automatic first try
      m
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(t, style: const TextStyle(fontSize: 16)), action: action));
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
        // First start: the user's own place replaces the default city.
        setState(() {
          _cities[0] = place;
          _fc.remove(kabul.key);
        });
        await _store.saveCities(_cities);
        _load(place, force: true);
        _notifySky();
      } else if (old >= 0 && _cities[old] != place) {
        // Replace an older GPS entry instead of piling them up.
        setState(() => _cities[old] = place);
        await _store.saveCities(_cities);
        _goTo(old);
        if (old == _sel) _load(place, force: true);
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

  void _openAlmanac() {
    final f = _fc[_place.key];
    if (f == null) return;
    HapticFeedback.lightImpact();
    final pal = AlmanacPalette.of(f.current.isDay);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black45,
      builder: (_) => DraggableScrollableSheet(
        initialChildSize: 0.86,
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

          final ts = TextStyle(color: pal.ink, fontSize: 17, fontWeight: FontWeight.w600);
          Widget langTile(String? code, String label, {String? sub}) {
            final on = s.language == code;
            return ListTile(
              title: Text(label, style: ts.copyWith(fontWeight: on ? FontWeight.w800 : FontWeight.w500)),
              subtitle: sub == null ? null : Text(sub, style: TextStyle(color: pal.soft, fontSize: 14)),
              trailing: on ? Icon(Icons.check_circle_rounded, color: pal.accent, size: 26) : null,
              onTap: () => upd(code == null ? s.copyWith(systemLanguage: true) : s.copyWith(language: code)),
            );
          }

          Widget clockChoice(bool twentyFour) {
            final on = s.h24 == twentyFour;
            return Expanded(
              child: Material(
                color: on ? pal.accent : pal.rule,
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => upd(s.copyWith(h24: twentyFour)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                    child: Column(children: [
                      Text(Units.example(twentyFour),
                          style: TextStyle(
                              color: on ? Colors.white : pal.ink, fontSize: 22, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text(S.t(twentyFour ? 'h24' : 'h12'),
                          style: TextStyle(color: on ? Colors.white : pal.ink, fontSize: 15, fontWeight: FontWeight.w600)),
                    ]),
                  ),
                ),
              ),
            );
          }

          final autoName = S.names[S.resolve(null, s.geoLanguage)] ?? '';
          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.75,
            maxChildSize: 0.95,
            builder: (_, sc) => ListView(controller: sc, padding: const EdgeInsets.fromLTRB(8, 12, 8, 24), children: [
              Center(
                child: Container(
                    width: 44,
                    height: 5,
                    decoration: BoxDecoration(color: pal.soft, borderRadius: BorderRadius.circular(3))),
              ),
              ListTile(
                leading: Icon(Icons.tune_rounded, color: pal.ink, size: 28),
                title: Text(S.t('settings'), style: TextStyle(color: pal.ink, fontSize: 26, fontWeight: FontWeight.w800)),
              ),
              _sectionTitle(S.t('timeFormat'), pal, Icons.schedule_rounded),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Row(children: [clockChoice(false), const SizedBox(width: 10), clockChoice(true)]),
              ),
              _sectionTitle(S.t('units'), pal, Icons.straighten_rounded),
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
              _sectionTitle(S.t('notifications'), pal, Icons.notifications_active_rounded),
              if (!kIsWeb)
                FutureBuilder<bool>(
                  future: Background.notificationsAllowed(),
                  builder: (_, snap) => snap.data == false
                      ? ListTile(
                          leading: const Icon(Icons.notifications_off_rounded, color: Color(0xFFD32F2F), size: 28),
                          title: Text(S.t('nBlocked'),
                              style: ts.copyWith(color: const Color(0xFFD32F2F), fontWeight: FontWeight.w800)),
                          onTap: () async {
                            final ok = await Background.askPermission();
                            if (!ok) await Geolocator.openAppSettings();
                            set(() {});
                          },
                        )
                      : const SizedBox.shrink(),
                ),
              SwitchListTile(
                title: Text(S.t('nMorning'), style: ts),
                subtitle: Text(S.t('chDailySub'), style: TextStyle(color: pal.soft, fontSize: 14)),
                value: s.nMorning,
                onChanged: (v) {
                  upd(s.copyWith(nMorning: v));
                  Background.scheduleMorning(s);
                },
              ),
              if (s.nMorning)
                ListTile(
                  leading: Icon(Icons.alarm_rounded, color: pal.ink, size: 26),
                  title: Text(S.t('nMorningTime'), style: ts),
                  trailing: Text(Units.hm(DateTime(2026, 1, 1, s.morningMin ~/ 60, s.morningMin % 60)),
                      style: ts.copyWith(fontSize: 19, fontWeight: FontWeight.w800, color: pal.accent)),
                  onTap: () async {
                    final t = await showTimePicker(
                      context: ctx,
                      initialTime: TimeOfDay(hour: s.morningMin ~/ 60, minute: s.morningMin % 60),
                      builder: (c, child) => MediaQuery(
                        data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: s.h24),
                        child: child!,
                      ),
                    );
                    if (t == null) return;
                    upd(s.copyWith(morningMin: t.hour * 60 + t.minute));
                    Background.scheduleMorning(s);
                  },
                ),
              SwitchListTile(
                title: Text(S.t('nRain'), style: ts),
                subtitle: Text(S.t('nRainSub'), style: TextStyle(color: pal.soft, fontSize: 14)),
                value: s.nRain,
                onChanged: (v) => upd(s.copyWith(nRain: v)),
              ),
              SwitchListTile(
                title: Text(S.t('nStorm'), style: ts),
                subtitle: Text(S.t('nStormSub'), style: TextStyle(color: pal.soft, fontSize: 14)),
                value: s.nStorm,
                onChanged: (v) => upd(s.copyWith(nStorm: v)),
              ),
              SwitchListTile(
                title: Text(S.t('nExtreme'), style: ts),
                subtitle: Text(S.t('nExtremeSub'), style: TextStyle(color: pal.soft, fontSize: 14)),
                value: s.nExtreme,
                onChanged: (v) => upd(s.copyWith(nExtreme: v)),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Text(S.t('nHomeCity'), style: TextStyle(color: pal.soft, fontSize: 14)),
              ),
              _sectionTitle(S.t('language'), pal, Icons.translate_rounded),
              langTile(null, S.t('autoLang'), sub: autoName),
              for (final code in S.supported) langTile(code, S.names[code]!),
              const SizedBox(height: 12),
              Center(
                child: Text('${S.t('source')}\n${S.t('sourceMet')}\n${S.t('osm')}',
                    textAlign: TextAlign.center, style: TextStyle(color: pal.soft, fontSize: 13, height: 1.5)),
              ),
            ]),
          );
        });
      },
    );
  }

  Widget _sectionTitle(String t, AlmanacPalette pal, IconData icon) => Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 20, 16, 6),
        child: Row(children: [
          Icon(icon, color: pal.soft, size: 20),
          const SizedBox(width: 8),
          Text(t, style: TextStyle(color: pal.soft, fontSize: 15, fontWeight: FontWeight.w800)),
        ]),
      );

  String _status(Place p) {
    final f = _fc[p.key];
    if (f == null) return '';
    if (_offline.contains(p.key)) return S.t('offline');
    final mins = DateTime.now().difference(f.fetchedAt).inMinutes;
    return mins < 1 ? S.t('justNow') : S.f('updatedAgo', {'m': Units.num0(mins)});
  }

  static const _headerH = 72.0;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final top = MediaQuery.paddingOf(context).top;
    final f = _fc[_place.key];

    final pane = Stack(children: [
      // One city at a time (one scroll controller); switch with the city chips.
      Positioned.fill(child: KeyedSubtree(key: ValueKey(_place.key), child: _cityPage(_sel, top, wide))),
      Positioned(top: 0, left: 0, right: 0, child: _header(top)),
    ]);

    return Scaffold(
      backgroundColor: const Color(0xFF14206A),
      bottomNavigationBar: const AdBanner(),
      body: wide && f != null
          ? Row(children: [
              Expanded(child: pane),
              SizedBox(
                width: 400,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 400),
                  child: Almanac(key: ValueKey(f), f: f, pal: AlmanacPalette.of(f.current.isDay), showHandle: false),
                ),
              ),
            ])
          : pane,
    );
  }

  Widget _cityPage(int i, double top, bool wide) {
    final p = _cities[i];
    final f = _fc[p.key];
    if (f != null) {
      final hKey = _hKeys.putIfAbsent(p.key, () => GlobalKey<HorizonViewState>());
      return LayoutBuilder(builder: (context, cons) {
        final nameH = 84.0 + (_cities.length > 1 ? 50 : 0);
        final skyTop = top + _headerH + nameH;
        final heroH = max(skyTop + 480, cons.maxHeight - 96);
        return CustomScrollView(
          controller: _scroll,
          slivers: [
            SliverToBoxAdapter(
              child: SizedBox(
                height: heroH,
                child: Stack(children: [
                  Positioned.fill(
                    child: HorizonView(
                      key: hKey,
                      f: f,
                      top: skyTop,
                      showDragHint: !_hintSeen,
                      onHintDone: () {
                        setState(() => _hintSeen = true);
                        _store.setHintSeen();
                      },
                    ),
                  ),
                  PositionedDirectional(start: 0, end: 0, top: top + _headerH, height: nameH, child: _nameBlock(p)),
                ]),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 28),
              sliver: SliverList.list(children: [
                _insightCard(f, wide),
                const SizedBox(height: 14),
                DayList(
                  f: f,
                  onTap: (d) {
                    _scroll.animateTo(0, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
                    hKey.currentState?.showDay(d.date);
                  },
                ),
                if (!wide) ...[
                  const SizedBox(height: 14),
                  _bigButton(Icons.menu_book_rounded, S.t('moreDetails'), _openAlmanac),
                ],
                const SizedBox(height: 12),
                _bigButton(Icons.map_rounded, S.t('mapBtn'), _openMap),
              ]),
            ),
          ],
        );
      });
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
                  const SizedBox(width: 34, height: 34, child: CircularProgressIndicator(strokeWidth: 3, color: Colors.white)),
                  const SizedBox(height: 16),
                  Text(S.t('loading'), style: const TextStyle(color: Colors.white, fontSize: 17)),
                ])
              : Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.cloud_off_rounded, color: Colors.white, size: 64),
                  const SizedBox(height: 12),
                  Text(err, style: const TextStyle(color: Colors.white, fontSize: 18), textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFF14206A),
                        textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(fontSize: 17, fontWeight: FontWeight.w800)),
                    onPressed: () => _load(p, force: true),
                    icon: const Icon(Icons.refresh_rounded),
                    label: Text(S.t('retry')),
                  ),
                ]),
        ),
      ),
    );
  }

  static const _tsh = [Shadow(color: Color(0xAA000000), blurRadius: 10), Shadow(color: Color(0x66000000), blurRadius: 3)];

  /// Logo + three labelled buttons. Turns solid once the page scrolls under it.
  Widget _header(double top) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      color: _scrolled ? const Color(0xFF101A55) : Colors.transparent,
      padding: EdgeInsetsDirectional.fromSTEB(14, top + 8, 8, 6),
      height: top + _headerH,
      child: Row(children: [
        Image.asset('assets/brand/logo.png', width: 26, height: 26),
        const SizedBox(width: 6),
        Text(S.t('app'),
            style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800, shadows: _tsh)),
        const Spacer(),
        _labeledBtn(Icons.my_location_rounded, S.t('locShort'), () => _myLocation()),
        _labeledBtn(Icons.add_location_alt_rounded, S.t('addShort'), _search),
        _labeledBtn(Icons.settings_rounded, S.t('setShort'), _openSettings),
      ]),
    );
  }

  Widget _labeledBtn(IconData i, String label, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: Material(
          color: Colors.black.withValues(alpha: 0.28),
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: SizedBox(
              width: 70,
              height: 56,
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(i, color: Colors.white, size: 26),
                const SizedBox(height: 2),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(label,
                        maxLines: 1,
                        style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700)),
                  ),
                ),
              ]),
            ),
          ),
        ),
      );

  /// City name, "updated" line and (with several cities) one tappable chip per city.
  Widget _nameBlock(Place p) {
    final busy = _loading.contains(p.key);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(18, 2, 18, 0),
        child: Text(p.display,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w800, height: 1.15, shadows: _tsh)),
      ),
      Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(14, 4, 18, 0),
        child: GestureDetector(
          onTap: () => _refreshTap(p),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(12)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (busy)
                const Padding(
                  padding: EdgeInsetsDirectional.only(end: 6),
                  child: SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
                )
              else
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 5),
                  child: Icon(_offline.contains(p.key) ? Icons.cloud_off_rounded : Icons.refresh_rounded,
                      size: 16, color: Colors.white),
                ),
              Flexible(
                child: Text(_status(p),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600)),
              ),
            ]),
          ),
        ),
      ),
      if (_cities.length > 1)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              itemCount: _cities.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final on = i == _sel;
                final c = _cities[i];
                return Material(
                  color: on ? Colors.white : Colors.black.withValues(alpha: 0.35),
                  shape: StadiumBorder(side: BorderSide(color: Colors.white.withValues(alpha: on ? 1 : 0.4))),
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: () => _goTo(i),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (c.gps) ...[
                          Icon(Icons.my_location_rounded, size: 16, color: on ? const Color(0xFF14206A) : Colors.white),
                          const SizedBox(width: 5),
                        ],
                        Text(c.display,
                            style: TextStyle(
                                color: on ? const Color(0xFF14206A) : Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w800)),
                      ]),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
    ]);
  }

  Widget _insightCard(Forecast f, bool wide) => Material(
        color: const Color(0xFF0B1440),
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: wide ? null : _openAlmanac,
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
            ),
            child: Row(children: [
              const Icon(Icons.lightbulb_rounded, color: Color(0xFFFFD54F), size: 28),
              const SizedBox(width: 12),
              Expanded(
                child: Text(Insights.headline(f),
                    style: const TextStyle(color: Colors.white, fontSize: 17, height: 1.4, fontWeight: FontWeight.w600)),
              ),
            ]),
          ),
        ),
      );

  Widget _bigButton(IconData icon, String text, VoidCallback onTap) => SizedBox(
        height: 58,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: Colors.white,
            foregroundColor: const Color(0xFF14206A),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          onPressed: onTap,
          icon: Icon(icon, size: 26),
          label: Text(text),
        ),
      );
}
