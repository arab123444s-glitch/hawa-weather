import 'dart:ui' show Locale, PlatformDispatcher;

import '../l10n/strings_ar.dart';
import '../l10n/strings_de.dart';
import '../l10n/strings_en.dart';
import '../l10n/strings_es.dart';
import '../l10n/strings_fa.dart';
import '../l10n/strings_fr.dart';
import '../l10n/strings_hi.dart';
import '../l10n/strings_ps.dart';
import '../l10n/strings_ru.dart';
import '../l10n/strings_tr.dart';
import '../l10n/strings_ur.dart';
import '../l10n/strings_zh.dart';

/// Map-based i18n for 12 languages. `S.lang` is the active language code.
class S {
  static String lang = 'en';

  static const supported = ['ps', 'fa', 'en', 'ar', 'ur', 'tr', 'ru', 'es', 'fr', 'de', 'zh', 'hi'];

  /// Native names for the language picker.
  static const names = {
    'ps': 'پښتو',
    'fa': 'دری',
    'en': 'English',
    'ar': 'العربية',
    'ur': 'اردو',
    'tr': 'Türkçe',
    'ru': 'Русский',
    'es': 'Español',
    'fr': 'Français',
    'de': 'Deutsch',
    'zh': '简体中文',
    'hi': 'हिन्दी',
  };

  static const Map<String, Map<String, String>> _all = {
    'ps': psStrings,
    'fa': faStrings,
    'en': enStrings,
    'ar': arStrings,
    'ur': urStrings,
    'tr': trStrings,
    'ru': ruStrings,
    'es': esStrings,
    'fr': frStrings,
    'de': deStrings,
    'zh': zhStrings,
    'hi': hiStrings,
  };

  static bool get rtl => isRtl(lang);
  static bool isRtl(String code) => code == 'ps' || code == 'fa' || code == 'ar' || code == 'ur';

  /// Back-compat: true when the UI is English.
  static bool get en => lang == 'en';

  static Locale get locale => localeFor(lang);
  static Locale localeFor(String code) {
    switch (code) {
      case 'fa':
        return const Locale('fa', 'AF');
      case 'zh':
        return const Locale('zh', 'CN');
      default:
        return Locale(code);
    }
  }

  static List<Locale> get locales => supported.map(localeFor).toList();

  /// Language to use: the saved choice, else the device language, else English.
  static String resolve(String? saved) {
    if (saved != null && supported.contains(saved)) return saved;
    try {
      for (final l in PlatformDispatcher.instance.locales) {
        final c = l.languageCode.toLowerCase();
        if (supported.contains(c)) return c;
        if (c == 'prs') return 'fa'; // Dari
        if (c == 'pus' || c == 'pbt') return 'ps';
      }
    } catch (_) {}
    return 'en';
  }

  static String t(String key) => _all[lang]?[key] ?? enStrings[key] ?? key;

  /// Template with {x} placeholders.
  static String f(String key, Map<String, Object> params) {
    var s = t(key);
    params.forEach((k, v) => s = s.replaceAll('{$k}', '$v'));
    return s;
  }

  static List<String> _list(String key) => t(key).split(',');

  static String weekday(DateTime d) => _list('weekdays')[d.weekday - 1];
  static String weekdayLong(DateTime d) => _list('weekdaysLong')[d.weekday - 1];
  static String direction(int i) => _list('dirs')[i % 8];
}
