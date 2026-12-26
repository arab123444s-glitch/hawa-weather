import 'dart:ui' show Color;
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
import 'alert_engine.dart';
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
const _morningTask = 'hawa_morning';
const iosAppGroup = 'group.com.amrullaharab.hawa';

/// Notifications, background refresh (alerts + morning summary) and home-screen widgets.
/// Everything is for the home city (★ = first city in the list).
class Background {
  static final _notif = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static Future<void> initNotifications({bool requestPermission = false}) async {
    if (!_notifSupported) return;
    if (!_ready) {
      const settings = InitializationSettings(
        android: AndroidInitializationSettings('@drawable/ic_stat_weather'),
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
    if (requestPermission) await askPermission();
  }

  static Future<bool> askPermission() async {
    if (!_notifSupported) return false;
    final a = await _notif
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
    final i = await _notif
        .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
        ?.requestPermissions(alert: true, badge: true, sound: true);
    return a ?? i ?? true;
  }

  /// False when the user blocked Hawa's notifications (Android).
  static Future<bool> notificationsAllowed() async {
    if (!_notifSupported) return true;
    try {
      await initNotifications();
      return await _notif
              .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
              ?.areNotificationsEnabled() ??
          true;
    } catch (_) {
      return true;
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
          channelDescription: urgent ? S.t('chAlertsSub') : S.t('chDailySub'),
          icon: 'ic_stat_weather',
          color: const Color(0xFF245CFF),
          category: urgent ? AndroidNotificationCategory.event : AndroidNotificationCategory.status,
          importance: urgent ? Importance.high : Importance.defaultImportance,
          priority: urgent ? Priority.high : Priority.defaultPriority,
          styleInformation: BigTextStyleInformation(body),
        ),
        iOS: const DarwinNotificationDetails(),
        macOS: const DarwinNotificationDetails(),
      ),
    );
  }

  static String emoji(int code, bool day) {
    switch (Wmo.sky(code)) {
      case Sky.clear:
        return day ? '☀️' : '🌙';
      case Sky.partly:
        return day ? '⛅' : '☁️';
      case Sky.cloudy:
        return '☁️';
      case Sky.fog:
        return '🌫️';
      case Sky.drizzle:
      case Sky.rain:
        return '🌧️';
      case Sky.snow:
        return '❄️';
      case Sky.storm:
        return '⛈️';
    }
  }

  static const _hourlyId = 1100;
  static const _onlineId = 1200;

  /// Local quiet hours for the hourly note: 22:00–06:00 on the phone's clock.
  static bool quietNow([DateTime? t]) {
    final h = (t ?? DateTime.now()).hour;
    return h >= 22 || h < 6;
  }

  /// One quiet, silent "weather now" note that replaces itself every hour.
  static Future<void> showHourly(Forecast f, Settings s) async {
    if (!_notifSupported || !s.nHourly) return;
    if (quietNow()) return;
    try {
      await initNotifications();
      final c = f.current, d = f.days.first;
      final title = '${emoji(c.code, c.isDay)} ${f.place.display} · ${Units.temp(c.temp)} · ${Wmo.text(c.code)}';
      final line = Insights.dayLine(f);
      final hilo = '${S.t('high')} ${Units.temp(d.max)} · ${S.t('low')} ${Units.temp(d.min)}';
      final body = line.isEmpty ? hilo : '$line\n$hilo';
      await _notif.show(
        _hourlyId,
        title,
        line.isEmpty ? hilo : line,
        NotificationDetails(
          android: AndroidNotificationDetails(
            'hawa_hourly',
            S.t('chHourly'),
            channelDescription: S.t('chHourlySub'),
            icon: 'ic_stat_weather',
            color: const Color(0xFF245CFF),
            importance: Importance.low,
            priority: Priority.low,
            playSound: false,
            enableVibration: false,
            onlyAlertOnce: true,
            silent: true,
            showWhen: true,
            category: AndroidNotificationCategory.status,
            styleInformation: BigTextStyleInformation(body),
          ),
          iOS: const DarwinNotificationDetails(presentSound: false, presentBadge: false),
          macOS: const DarwinNotificationDetails(presentSound: false),
        ),
      );
    } catch (_) {}
  }

  /// "Internet is back — weather updated", at most once every 30 minutes.
  static Future<void> notifyOnline(Forecast f) async {
    if (!_notifSupported) return;
    try {
      if (!await notificationsAllowed()) return;
      final p = await SharedPreferences.getInstance();
      await p.reload();
      final last = p.getInt('onlineNoteAt') ?? 0;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (now - last < const Duration(minutes: 30).inMilliseconds) return;
      await p.setInt('onlineNoteAt', now);
      final c = f.current;
      await show(
        _onlineId,
        '🌐 ${S.t('nOnline')}',
        '${emoji(c.code, c.isDay)} ${f.place.display} · ${Units.temp(c.temp)} · ${Insights.dayLine(f)}',
      );
    } catch (_) {}
  }

  /// Everything a fresh forecast for the home city triggers (app or worker):
  /// widgets, the hourly note, new event alerts and the morning summary.
  static Future<void> afterFetch(Forecast f, Settings s, {bool morning = false}) async {
    await updateWidget(f);
    await showHourly(f, s);
    await notifyFor(f, s, morning: morning);
  }

  /// Start periodic background checks (Android & iOS) and the morning summary.
  static Future<void> schedule([Settings? s]) async {
    if (!isMobile) return;
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      await HomeWidget.setAppGroupId(iosAppGroup);
    }
    await Workmanager().initialize(callbackDispatcher);
    await Workmanager().registerPeriodicTask(
      _taskName,
      _taskName,
      frequency: const Duration(hours: 1),
      // No network needed: offline, the worker still re-cuts the saved forecast
      // for the time now (widget + hourly note stay honest). `update` moves old
      // installs (registered with "connected") to the new constraints.
      constraints: Constraints(networkType: NetworkType.notRequired),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
      backoffPolicy: BackoffPolicy.exponential,
      backoffPolicyDelay: const Duration(minutes: 15),
    );
    await scheduleMorning(s ?? await Storage().loadSettings());
  }

  /// One-off job at the chosen morning time; it re-schedules itself every day.
  static Future<void> scheduleMorning(Settings s) async {
    if (!isMobile || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      if (!s.nMorning) {
        await Workmanager().cancelByUniqueName(_morningTask);
        return;
      }
      final now = DateTime.now();
      var at = DateTime(now.year, now.month, now.day, s.morningMin ~/ 60, s.morningMin % 60);
      if (!at.isAfter(now.add(const Duration(minutes: 1)))) at = at.add(const Duration(days: 1));
      await Workmanager().registerOneOffTask(
        _morningTask,
        _morningTask,
        initialDelay: at.difference(now),
        existingWorkPolicy: ExistingWorkPolicy.replace,
        constraints: Constraints(networkType: NetworkType.notRequired),
      );
    } catch (_) {}
  }

  static String _bg(int code, bool day) {
    switch (Wmo.sky(code)) {
      case Sky.clear:
      case Sky.partly:
        return day ? 'clear_day' : 'clear_night';
      case Sky.cloudy:
        return day ? 'cloudy_day' : 'cloudy_night';
      case Sky.fog:
        return 'fog';
      case Sky.drizzle:
      case Sky.rain:
        return 'rain';
      case Sky.snow:
        return 'snow';
      case Sky.storm:
        return 'storm';
    }
  }

  static String _icon(int code, bool day) {
    switch (Wmo.sky(code)) {
      case Sky.clear:
        return day ? 'sun' : 'moon';
      case Sky.partly:
        return day ? 'partly_day' : 'partly_night';
      case Sky.cloudy:
        return 'cloud';
      case Sky.fog:
        return 'fog';
      case Sky.drizzle:
      case Sky.rain:
        return 'rain';
      case Sky.snow:
        return 'snow';
      case Sky.storm:
        return 'storm';
    }
  }

  /// One short plain line for the widgets: thunder soon, rain/snow around a time, or dry.
  static String hint(Forecast f) {
    final hs = f.hours.take(12).toList();
    if (hs.take(6).any((h) => Wmo.isThunder(h.code))) return S.t('wStorm');
    final wet = hs.indexWhere((h) => h.rainChance >= 50 || h.rain >= 0.3);
    if (wet < 0) return S.t('wDry');
    final h = hs[wet];
    final snow = Wmo.sky(h.code) == Sky.snow;
    if (wet == 0) {
      final n = Insights.nowcastText(f);
      if (n.isNotEmpty) return n;
      return Wmo.text(h.code);
    }
    return S.f(snow ? 'wSnowAt' : 'wRainAt', {'h': Units.hour(h.time)});
  }

  /// Push the latest forecast to both home-screen widgets (small 2×2, medium 4×2).
  static Future<void> updateWidget(Forecast f) async {
    if (!isMobile) return;
    try {
      final d = f.days.first;
      final c = f.current;
      final nextRain = f.hours.take(12).map((h) => h.rainChance).fold<int>(0, (a, b) => a > b ? a : b);
      final data = <String, String>{
        'city': '${f.place.display} ★',
        'temp': Units.tempRaw(c.temp),
        'cond': Wmo.text(c.code),
        'hilo': '${S.t('high')} ${Units.temp(d.max)} · ${S.t('low')} ${Units.temp(d.min)}',
        'hint': Insights.dayLine(f).isNotEmpty ? Insights.dayLine(f) : hint(f),
        'rain': '💧 ${S.f('widgetRain', {'p': Units.pct(nextRain)})}',
        'feels': '${S.t('feels')} ${Units.temp(c.feelsLike)}',
        'updated': f.derived ? '≈ ${Units.hm(f.localNow)}' : Units.hm(f.fetchedAt),
        'bg': _bg(c.code, c.isDay),
        'icon': _icon(c.code, c.isDay),
        'rtl': S.rtl ? '1' : '0',
      };
      // Next hours for the medium widget: every 2nd hour, 5 slots.
      for (int i = 0; i < 5; i++) {
        final k = 1 + i * 2;
        if (k >= f.hours.length) break;
        final h = f.hours[k];
        data['h${i}_time'] = Units.hour(h.time);
        data['h${i}_temp'] = Units.tempRaw(h.temp);
        data['h${i}_icon'] = _icon(h.code, h.isDay);
      }
      await Future.wait(data.entries.map((e) => HomeWidget.saveWidgetData<String>(e.key, e.value)));
      await HomeWidget.updateWidget(androidName: 'HawaWidgetProvider', iOSName: 'HawaWidget');
      await HomeWidget.updateWidget(androidName: 'HawaWidgetMediumProvider');
    } catch (_) {}
  }

  /// One refresh of the home city: fetch, update widgets, send new alerts and the morning summary.
  static Future<void> runOnce({bool morning = false}) async {
    final store = Storage();
    final settings = await store.loadSettings();
    S.lang = S.resolve(settings.language, settings.geoLanguage);
    Units.h24 = settings.h24;
    Units.fahrenheit = settings.fahrenheit;
    Units.mph = settings.mph;
    final cities = await store.loadCities();
    final place = cities.isEmpty ? const Place(name: 'Kabul', lat: 34.5553, lon: 69.2075) : cities.first;
    final prefs = await SharedPreferences.getInstance();
    Forecast f;
    var online = false;
    try {
      f = await WeatherApi().fetch(place);
      await store.saveForecast(f);
      online = true;
    } catch (e) {
      final cached = await store.loadForecast(place); // re-cut for now (derived current)
      if (cached == null) rethrow;
      f = cached;
    }
    final wasOffline = prefs.getBool('netOk') == false;
    await prefs.setBool('netOk', online);
    await afterFetch(f, settings, morning: morning);
    if (online && wasOffline) await notifyOnline(f);
  }

  static String _today() => DateTime.now().toIso8601String().substring(0, 10);

  static Future<void> notifyFor(Forecast f, Settings s, {bool morning = false}) async {
    if (!await notificationsAllowed()) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();

    // Weather alerts: each event once (see AlertEngine).
    final alerts = await AlertEngine.fresh(AlertEngine.find(f, s));
    for (final a in alerts) {
      await show(200 + a.type.index, '${a.emoji} ${a.title}', a.body, urgent: true);
    }

    // Morning summary: from the morning job, or (backup) the first hourly run
    // within 3 hours after the chosen time.
    if (!s.nMorning) return;
    final now = DateTime.now();
    final mins = now.hour * 60 + now.minute;
    final inWindow = mins >= s.morningMin - 5 && mins <= s.morningMin + 180;
    if ((morning || inWindow) && prefs.getString('morningSent') != _today()) {
      final d = f.days.first;
      final c = f.current;
      await show(
        1000,
        '${emoji(c.code, c.isDay)} ${f.place.display} · ${Units.temp(c.temp)} · ${Wmo.text(c.code)}',
        '${Insights.dayLine(f)}\n${S.t('high')} ${Units.temp(d.max)} · ${S.t('low')} ${Units.temp(d.min)}',
      );
      await prefs.setString('morningSent', _today());
    }
  }
}

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, input) async {
    try {
      final morning = task == _morningTask;
      await Background.runOnce(morning: morning);
      if (morning) await Background.scheduleMorning(await Storage().loadSettings());
      return true;
    } catch (_) {
      if (task == _morningTask) {
        try {
          await Background.scheduleMorning(await Storage().loadSettings());
        } catch (_) {}
      }
      return false;
    }
  });
}
