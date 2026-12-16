import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'screens/home_screen.dart';
import 'services/background.dart';
import 'services/storage.dart';
import 'utils/strings.dart';
import 'utils/units.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = await Storage().loadSettings();
  S.en = settings.english;
  Units.fahrenheit = settings.fahrenheit;
  Units.mph = settings.mph;
  runApp(HawaApp(settings: settings));
  // Notifications, hourly background alerts and widget refresh.
  Background.initNotifications(requestPermission: true).catchError((_) {});
  Background.schedule().catchError((_) {});
}

class HawaApp extends StatefulWidget {
  final Settings settings;
  const HawaApp({super.key, required this.settings});

  @override
  State<HawaApp> createState() => _HawaAppState();
}

class _HawaAppState extends State<HawaApp> {
  late Settings _s = widget.settings;

  void _update(Settings s) {
    setState(() {
      _s = s;
      S.en = s.english;
      Units.fahrenheit = s.fahrenheit;
      Units.mph = s.mph;
    });
    Storage().saveSettings(s);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Hawa - هوا',
      debugShowCheckedModeBanner: false,
      locale: _s.english ? const Locale('en') : const Locale('ps'),
      supportedLocales: const [Locale('ps'), Locale('en'), Locale('fa')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorSchemeSeed: const Color(0xFF2F80ED),
        fontFamily: 'sans-serif',
      ),
      home: HomeScreen(settings: _s, onSettings: _update),
    );
  }
}
