import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'screens/home_screen.dart';
import 'services/background.dart';
import 'services/storage.dart';
import 'utils/cupertino_fallback.dart';
import 'utils/strings.dart';
import 'utils/units.dart';
import 'widgets/intro.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = Storage();
  final settings = await store.loadSettings();
  _apply(settings);
  try {
    await initializeDateFormatting();
  } catch (_) {}

  // Pre-load saved cities and their last forecasts so the first frame shows weather.
  var cities = await store.loadCities();
  final firstRun = cities.isEmpty;
  if (cities.isEmpty) cities = [kabul];
  final sel = (await store.loadSelected()).clamp(0, cities.length - 1);
  final cached = <String, dynamic>{};
  await Future.wait(cities.map((c) async {
    final f = await store.loadForecast(c);
    if (f != null) cached[c.key] = f;
  }));

  final hintSeen = await store.hintSeen();
  runApp(HawaApp(settings: settings, boot: Boot(cities, sel, cached.cast(), firstRun: firstRun, hintSeen: hintSeen)));

  // Notifications, hourly background alerts and widget refresh.
  Background.initNotifications(requestPermission: true).catchError((_) {});
  Background.schedule(settings).catchError((_) {});
}

void _apply(Settings s) {
  S.lang = S.resolve(s.language, s.geoLanguage);
  Units.h24 = s.h24;
  Units.fahrenheit = s.fahrenheit;
  Units.mph = s.mph;
}

class HawaApp extends StatefulWidget {
  final Settings settings;
  final Boot boot;
  const HawaApp({super.key, required this.settings, required this.boot});

  @override
  State<HawaApp> createState() => _HawaAppState();
}

class _HawaAppState extends State<HawaApp> {
  late Settings _s = widget.settings;

  void _update(Settings s) {
    setState(() {
      _s = s;
      _apply(s);
    });
    Storage().saveSettings(s);
  }

  ThemeData _theme() => ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorSchemeSeed: const Color(0xFF245CFF),
        // Vazirmatn for Pashto/Dari/Arabic/Urdu (all Pashto letters); system fonts elsewhere
        // (CJK, Bengali, Devanagari fall back to the platform's fonts).
        fontFamily: S.rtl ? 'Vazirmatn' : null,
        snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
        pageTransitionsTheme: const PageTransitionsTheme(builders: {
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        }),
      );

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Hawa Weather',
      debugShowCheckedModeBanner: false,
      locale: S.locale,
      supportedLocales: S.locales,
      localizationsDelegates: const [
        MaterialFallbackDelegate(),
        WidgetsFallbackDelegate(),
        CupertinoFallbackDelegate(),
      ],
      theme: _theme(),
      // Respect the phone's text size, within limits the layouts are built for.
      builder: (context, child) =>
          MediaQuery.withClampedTextScaling(minScaleFactor: 0.9, maxScaleFactor: 1.35, child: child!),
      home: IntroReveal(
        child: HomeScreen(
          boot: widget.boot,
          settings: _s,
          onSettings: _update,
        ),
      ),
    );
  }
}
