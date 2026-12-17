import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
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
  bool _day = true;

  void _update(Settings s) {
    setState(() {
      _s = s;
      _apply(s);
    });
    Storage().saveSettings(s);
  }

  ThemeData _theme(Brightness b) => ThemeData(
        useMaterial3: true,
        brightness: b,
        colorSchemeSeed: const Color(0xFF245CFF),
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
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        CupertinoFallbackDelegate(),
      ],
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      themeMode: _day ? ThemeMode.light : ThemeMode.dark,
      home: IntroReveal(
        child: HomeScreen(
          boot: widget.boot,
          settings: _s,
          onSettings: _update,
          onSkyDay: (d) {
            if (d != _day && mounted) setState(() => _day = d);
          },
        ),
      ),
    );
  }
}
