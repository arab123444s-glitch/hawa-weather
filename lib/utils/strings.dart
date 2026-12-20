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
import '../l10n/strings_uz.dart';
import '../l10n/strings_tk.dart';
import '../l10n/strings_pt.dart';
import '../l10n/strings_it.dart';
import '../l10n/strings_id.dart';
import '../l10n/strings_ja.dart';
import '../l10n/strings_ko.dart';
import '../l10n/strings_bn.dart';

/// Map-based i18n for 12 languages. `S.lang` is the active language code.
class S {
  static String lang = 'en';

  static const supported = ['ps', 'fa', 'en', 'ar', 'ur', 'tr', 'ru', 'es', 'fr', 'de', 'zh', 'hi',
    'uz', 'tk', 'pt', 'it', 'id', 'ja', 'ko', 'bn'];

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
    'uz': 'Oʻzbekcha',
    'tk': 'Türkmençe',
    'pt': 'Português',
    'it': 'Italiano',
    'id': 'Bahasa Indonesia',
    'ja': '日本語',
    'ko': '한국어',
    'bn': 'বাংলা',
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
    'uz': uzStrings,
    'tk': tkStrings,
    'pt': ptStrings,
    'it': itStrings,
    'id': idStrings,
    'ja': jaStrings,
    'ko': koStrings,
    'bn': bnStrings,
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

  /// Language to use: the manual choice, else the language of the country the
  /// GPS put us in, else the device language, else English.
  static String resolve(String? saved, [String? geo]) {
    if (saved != null && supported.contains(saved)) return saved;
    if (geo != null && supported.contains(geo)) return geo;
    try {
      for (final l in PlatformDispatcher.instance.locales) {
        final c = l.languageCode.toLowerCase();
        if (supported.contains(c)) return c;
        if (c == 'prs') return 'fa'; // Dari
        if (c == 'pus' || c == 'pbt') return 'ps';
        if (c == 'in') return 'id'; // old Indonesian code
        if (c == 'uzb') return 'uz';
        if (c == 'tuk') return 'tk';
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

  /// App language for a country (ISO 3166-1 alpha-2), used for "Automatic (by location)".
  static String forCountry(String? cc) {
    switch ((cc ?? '').toUpperCase()) {
      case 'AF':
        return 'ps';
      case 'IR':
      case 'TJ':
        return 'fa';
      case 'PK':
        return 'ur';
      case 'IN':
        return 'hi';
      case 'SA': case 'AE': case 'EG': case 'IQ': case 'JO': case 'KW': case 'QA': case 'BH': case 'OM':
      case 'YE': case 'SY': case 'LB': case 'PS': case 'LY': case 'TN': case 'DZ': case 'MA': case 'SD':
      case 'MR': case 'SO': case 'DJ': case 'KM':
        return 'ar';
      case 'TR':
        return 'tr';
      case 'UZ':
        return 'uz';
      case 'TM':
        return 'tk';
      case 'BR': case 'PT': case 'AO': case 'MZ': case 'CV': case 'GW': case 'ST': case 'TL':
        return 'pt';
      case 'IT': case 'SM': case 'VA':
        return 'it';
      case 'ID':
        return 'id';
      case 'JP':
        return 'ja';
      case 'KR':
        return 'ko';
      case 'BD':
        return 'bn';
      case 'RU': case 'BY': case 'KZ': case 'KG':
        return 'ru';
      case 'ES': case 'MX': case 'AR': case 'CO': case 'PE': case 'VE': case 'CL': case 'EC': case 'GT':
      case 'CU': case 'BO': case 'DO': case 'HN': case 'PY': case 'SV': case 'NI': case 'CR': case 'PA':
      case 'UY': case 'GQ': case 'PR':
        return 'es';
      case 'FR': case 'BE': case 'MC': case 'LU': case 'SN': case 'CI': case 'ML': case 'BF': case 'NE':
      case 'GN': case 'CD': case 'CG': case 'CM': case 'GA': case 'BJ': case 'TG': case 'MG': case 'HT':
        return 'fr';
      case 'DE': case 'AT': case 'CH': case 'LI':
        return 'de';
      case 'CN': case 'SG': case 'TW': case 'HK': case 'MO':
        return 'zh';
      default:
        return 'en';
    }
  }

  static List<String> _list(String key) => t(key).split(',');

  static String weekday(DateTime d) => _list('weekdays')[d.weekday - 1];
  static String weekdayLong(DateTime d) => _list('weekdaysLong')[d.weekday - 1];
  static String direction(int i) => _list('dirs')[i % 8];
}
