import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:home_widget/home_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';
import '../models/weather.dart';
import '../utils/insights.dart';
import '../utils/strings.dart';
import '../utils/units.dart';
import '../utils/wmo.dart';
import 'storage.dart';
import 'weather_api.dart';

bool get isMobile =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

bool get _notifSupported =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.linux);

const _taskName = 'hawa_refresh';
const iosAppGroup = 'group.com.amrullaharab.hawa';

/// Notifications, background refresh (alerts + morning summary) and home-screen widget.
class Background {
  static final _notif = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static Future<void> initNotifications({bool requestPermission = false}) async {
    if (!_notifSupported) return;
    if (!_ready) {
      const settings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
        macOS: DarwinInitializationSettings(),
        linux: LinuxInitializationSettings(defaultActionName: 'Open'),
      );
      await _notif.initialize(settings);
      _ready = true;
    }
    if (requestPermission) {
      await _notif
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      await _notif
          .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(alert: true, badge: true, sound: true);
    }
  }

  static Future<void> show(int id, String title, String body, {bool urgent = false}) async {
    if (!_notifSupported) return;
    await initNotifications();
    await _notif.show(
      id,
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          urgent ? 'hawa_alerts' : 'hawa_daily',
          urgent ? S.t('chAlerts') : S.t('chDaily'),
          importance: urgent ? Importance.max : Importance.defaultImportance,
          priority: urgent ? Priority.high : Priority.defaultPriority,
          styleInformation: BigTextStyleInformation(body),
        ),
        iOS: const DarwinNotificationDetails(),
        macOS: const DarwinNotificationDetails(),
      ),
    );
  }

  /// Start periodic background checks (Android & iOS).
  static Future<void> schedule() async {
    if (!isMobile) return;
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      await HomeWidget.setAppGroupId(iosAppGroup);
    }
    await Workmanager().initialize(callbackDispatcher);
    await Workmanager().registerPeriodicTask(
      _taskName,
      _taskName,
      frequency: const Duration(hours: 1),
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    );
  }

  /// Push the latest forecast to the home-screen widget.
  static Future<void> updateWidget(Forecast f) async {
    if (!isMobile) return;
    try {
      final d = f.days.first;
      final nextRain = f.hours.take(12).map((h) => h.rainChance).fold<int>(0, (a, b) => a > b ? a : b);
      await Future.wait([
        HomeWidget.saveWidgetData<String>('city', f.place.display),
        HomeWidget.saveWidgetData<String>('temp', Units.temp(f.current.temp)),
        HomeWidget.saveWidgetData<String>('cond', Wmo.text(f.current.code)),
        HomeWidget.saveWidgetData<String>('hilo', '${S.t('high')} ${Units.temp(d.max)}  ${S.t('low')} ${Units.temp(d.min)}'),
        HomeWidget.saveWidgetData<String>('rain', S.f('widgetRain', {'p': Units.pct(nextRain)})),
        HomeWidget.saveWidgetData<String>('updated', Units.hm(f.fetchedAt)),
      ]);
      await HomeWidget.updateWidget(androidName: 'HawaWidgetProvider', iOSName: 'HawaWidget');
    } catch (_) {}
  }

  /// One refresh: fetch, update widget, send new alerts and the morning summary.
  static Future<void> runOnce() async {
    final store = Storage();
    final settings = await store.loadSettings();
    S.lang = S.resolve(settings.language, settings.geoLanguage);
    Units.h24 = settings.h24;
    Units.fahrenheit = settings.fahrenheit;
    Units.mph = settings.mph;
    final cities = await store.loadCities();
    final place = cities.isEmpty
        ? const Place(name: 'Kabul', lat: 34.5553, lon: 69.2075)
        : cities[(await store.loadSelected()).clamp(0, cities.length - 1)];
    final f = await WeatherApi().fetch(place);
    await store.saveForecast(f);
    await updateWidget(f);
    await notifyFor(f);
  }

  static Future<void> notifyFor(Forecast f) async {
    final prefs = await SharedPreferences.getInstance();
    final today = DateTime.now().toIso8601String().substring(0, 10);

    // Severe weather alerts, each sent once per day.
    final sent = prefs.getStringList('sentAlerts') ?? [];
    final fresh = sent.where((s) => s.startsWith(today)).toList();
    for (final a in Insights.alerts(f)) {
      final key = '$today|${a.text}';
      if (fresh.contains(key)) continue;
      await show(key.hashCode & 0x7fffffff, '⚠️ ${S.t('alerts')} · ${f.place.display}', a.text, urgent: true);
      fresh.add(key);
    }
    await prefs.setStringList('sentAlerts', fresh);

    // Rain starting soon (nowcast).
    final n = f.nowcast;
    if (n.isNotEmpty && n.first < 0.1 && n.any((v) => v >= 0.3)) {
      final hourKey = '${today}T${DateTime.now().hour}';
      if (prefs.getString('rainSoon') != hourKey) {
        await show(1001, '☔ ${f.place.display}', Insights.nowcastText(f));
        await prefs.setString('rainSoon', hourKey);
      }
    }

    // Morning summary between 6 and 9.
    final h = DateTime.now().hour;
    if (h >= 6 && h <= 9 && prefs.getString('morning') != today) {
      await show(1000, '${Wmo.text(f.current.code)} · ${Units.temp(f.current.temp)} · ${f.place.display}', Insights.summary(f));
      await prefs.setString('morning', today);
    }
  }
}

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, input) async {
    try {
      await Background.runOnce();
      return true;
    } catch (_) {
      return false;
    }
  });
}
