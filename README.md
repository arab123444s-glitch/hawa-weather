# Hawa Weather (هوا) — د هوا حالات او اټکل

یو خلاص سرچینه (open-source) Flutter اپ چې له یوه کوډ څخه په **Android، iOS، iPadOS، Web، Windows، macOS او Linux** چلیږي.

## ځانګړتیاوې
- اوسنی حالت، د ۲۴ ساعتونو او ۱۰ ورځو اټکل
- د راتلونکو ۲ ساعتونو د باران/واورې دقیقه‌یي اټکل (۱۵ دقیقې)
- د سخت باد، سیلاب، ګرمۍ، یخنۍ، تندر او واورې خبرداری
- د هوا کیفیت (AQI، PM2.5، PM10، ګرد او دوړې)
- UV، لندبل، فشار، لید، باد (لوری او تېزوالی)، لمر ختل/لوېدل
- په ساده پښتو هوښیار لنډیز او مشورې (چتري، ګرمې جامې، ماسک…)
- د کرهنې، سفر او بهر سپورت لپاره د ورځې درجه
- ښارونه لټول او خوندي کول، «زما موقعیت»
- پښتو (RTL) او انګلیسي، °C/°F، km/h/mph
- د هوا سره سم متحرک شالید (باران، واوره، ستوري)

### نوې بڼه (1.0.0+7)
- تیاره شین اسمان له نرمو ورېځو، لمر، سپوږمۍ، ستورو، باران، واورې، لړې او تندر سره متحرک انځور (د تلیفون کږېدو سره لږ خوځښت)
- کارتونه: راتلونکي ساعتونه (ګراف او ګوته کش کول)، 10 ورځې، ورښت، لمر او سپوږمۍ، فشار، باد، لندبل، داسې احساسېږي، ورېځې او لید، UV، د هوا کیفیت، ستاسو ورځ، د افغانستان نقشه
- 20 ژبې: پښتو، دري، English، العربية، اردو، Türkçe، Русский، Español، Français، Deutsch، 简体中文، हिन्दी، Oʻzbekcha، Türkmençe، Português، Italiano، Bahasa Indonesia، 日本語، 한국어، বাংলা
- د پښتو لپاره Vazirmatn فونټ (SIL OFL 1.1) — ښ ټ ډ ړ ږ ګ ڼ ۍ ې ئ سم ښکاري؛ AM/PM او واحدونه (km/h، mm، hPa، °C) تل په انګلیسي
- دوه نوي وېجټونه (کوچنی او منځنی) د اپ په څېر رنګونو، ★ ښار، لنډ مشوره، او راتلونکي ساعتونه

معلومات: [Open-Meteo](https://open-meteo.com) — وړیا، API کیلي نه غواړي، ECMWF، GFS، ICON او نور ماډلونه ګډوي.

## جوړول

1. Flutter نصب کړئ: https://docs.flutter.dev/get-started/install (Flutter 3.24 یا نوی)
2. په دې فولډر کې:
```
flutter pub get
flutter run
```

### د هر سیستم لپاره build
| سیستم | کمانډ | اړتیا |
|---|---|---|
| Android | `flutter build apk --release` یا `flutter build appbundle` | Android Studio |
| iOS / iPad | `flutter build ipa` | Mac + Xcode |
| Web | `flutter build web` | هیڅ |
| Windows | `flutter build windows` | Windows + Visual Studio |
| macOS | `flutter build macos` | Mac + Xcode |
| Linux | `flutter build linux` | Linux |

### په سټورونو کې خپرول
- **Google Play**: د پراختیاکوونکي حساب (یو ځل ۲۵ ډالره)، `appbundle` پورته کړئ.
- **Apple App Store** (iPhone او iPad): Apple Developer Program (کلنی ۹۹ ډالره)، په Xcode کې Archive او Upload.
- **Web**: د `build/web` فولډر وړیا په GitHub Pages، Netlify یا Firebase Hosting کې واچوئ.

## جوړښت
```
lib/
  main.dart               اپ، ژبه، تیم
  models/weather.dart     د معلوماتو ماډلونه
  services/weather_api.dart  Open-Meteo API
  services/storage.dart   ښارونه او تنظیمات خوندي کول
  utils/insights.dart     لنډیز، خبرداری، فعالیتونه
  utils/wmo.dart          د هوا کوډونه → پښتو متن، آیکون، رنګ
  utils/strings.dart      پښتو/انګلیسي متنونه
  screens/                اصلي او لټون پاڼې
  widgets/                کارتونه او متحرک شالید
```

## راتلونکي ګامونه (وړاندیز)
- Home screen widgets (Android/iOS)
- د خبرتیا (push) خبرداری د Firebase Cloud Messaging سره
- آفلاین cache
- د راډار نقشه (RainViewer API)
- دري ژبه

## نوې ځانګړتیاوې (v2)
- **وېجټ (Home-screen widget):** اندروید وېجټ چمتو دی (ښار، تودوخه، حالت، لوړه/ټیټه، د باران چانس). iOS وېجټ کوډ په `ios/HawaWidget/HawaWidget.swift` کې دی؛ په Xcode کې Widget Extension جوړ کړئ او App Group `group.com.amrullaharab.hawa` فعال کړئ.
- **خبرتیاوې:** هر ساعت په شالید کې هوا کتل کیږي (workmanager)؛ د سختې هوا خبرداری، د ژر باران خبر، او د سهار (۶–۹) لنډیز.
- **Start.io اعلانات:** د کور پاڼې لاندې بنر. App ID دلته کیږدئ:
  - اندروید: `android/app/src/main/AndroidManifest.xml` کې `211616401` (ځای پر ځای شوی)
  - iOS: `ios/Runner/Info.plist` کې `STARTIO_IOS_APP_ID`
  - د ازموینې اعلاناتو لپاره په `lib/widgets/ad_banner.dart` کې `testMode = true`.
- **پیکج نوم:** `com.amrullaharab.hawa`، د پلې‌سټور نوم: Hawa Weather.

## د نصب وړ APK په وړیا ډول جوړول (GitHub Actions)
1. دا فولډر GitHub ته پورته کړئ (main branch).
2. Actions → "Build Hawa" خپله چلیږي.
3. له Artifacts څخه `hawa-android` (APK او AAB)، `hawa-windows`، `hawa-linux`، `hawa-macos`، `hawa-web` او `hawa-ios-unsigned` ښکته کړئ.

## نوې نسخه (v3) — «Hawa Horizon»
- **بشپړ نوی انٹرفیس:** ټوله پرده د راتلونکو ۱۰ ورځو یوه ژوندۍ منظره ده. د غرونو څوکې او درې پخپله **تودوخه** ده (هره ورځ یوه څوکه، هره شپه یوه دره)، او پورته آسمان هر ساعت رښتینې هوا ښيي: ورېځې، باران، واوره، برېښنا، لړې، ستوري، او لمر/سپوږمۍ په خپل اصلي مسیر.
- **د وخت لېنز:** ځمکه ښي/چپ کش کړئ او په وخت کې سفر وکړئ (هر ساعت لږ لړزه/haptic). دوه ځله ټک یا «۴۸ ساعته / ۱۰ ورځې» تڼۍ د وخت اندازه بدلوي.
- **ښارونه:** پورته/ښکته کش کړئ — هر ښار خپله منظره لري. ښي اړخ ته د ښارونو کرښه.
- **د هوا کتاب (Almanac):** لاندې کرښه پورته کش کړئ: لنډیز، خبرداری، راتلونکي ۲ ساعته، باد (متحرک قطب‌نما)، UV او AQI ګېجونه، لندبل، فشار، لید، د لمر مسیر، او د کرهنې/سفر/سپورت درجې. ورځ کې روښانه کاغذ، شپه کې تور.
- **ټابلېټ، ویب او ډیسکټاپ:** پراخه پرده دوه برخې لري (منظره + Almanac). موږک/ټرېک‌پېډ هم کار کوي.
- **۱۲ ژبې:** پښتو، دري، English، العربية، اردو، Türkçe، Русский، Español، Français، Deutsch، 简体中文، हिन्दी. د وسیلې ژبه په ځان تعقیبوي؛ په تنظیماتو کې بدلېدای شي. پښتو/دري/عربي/اردو RTL.
- **سمونې:** منفي تودوخه اوس سمه ښکاري (`-3°` نه `3°-`) — ټول شمېرې او واحدونه LTR isolate شوي. د موقعیت ټولې حالتونه (بند GPS، رد شوې اجازه، د تل لپاره بنده) سم پیغام او د تنظیماتو تڼۍ لري. آفلاین کې وروستۍ خوندي هوا ښکاري.
- **چټک پیل:** نوی Native splash (Android 12 هم)، وروستۍ هوا له cache څخه سمدستي ښکاري او بیا په شالید کې تازه کېږي، او د لوګو څخه د آسمان د خلاصېدو انیمیشن.
- **نوی لوګو او نوم:** «Hawa Weather» په ټولو سیستمونو کې؛ نوی آیکون (باد + لمر) د Android adaptive، iOS، macOS، Windows او Web لپاره. سرچینه: `assets/brand/`.
- آیکونونه او splash بیا جوړول: `dart run flutter_launcher_icons` او `dart run flutter_native_splash:create`.

## د Android لاسلیک او نسخه (Signing & versionCode) — v4.0.1
- هر APK اوس د یوې **دایمي release کیلي** (`hawa` alias, PKCS12) په واسطه لاسلیک کېږي، نو نوې نسخه پر زړې باندې **Update** کېږي (لومړی ځل د v4.0.1 څخه مخکې زوړ اپ یو ځل حذف کړئ).
- کیلي په repo کې **نه** ده. GitHub Actions یې له دې secrets څخه جوړوي: `HAWA_KEYSTORE_B64_1..4` (د `.p12` base64، څلور ټوټې)، `HAWA_KEYSTORE_PASSWORD`، `HAWA_KEY_ALIAS`، `HAWA_KEY_PASSWORD`.
- محلي جوړونه: `android/key.properties` (storeFile=hawa-release.p12, storeType=PKCS12, storePassword, keyAlias, keyPassword) او `android/app/hawa-release.p12` کېږدئ. که نه وي، release د debug کیلي سره جوړېږي.
- **versionCode باید په هره نوې نسخه کې لوړ شي** — په `pubspec.yaml` کې د `+` وروسته شمېره (مثلاً `4.0.1+5` → `4.0.2+6`). Android ټیټ یا مساوي versionCode نه نصبوي.
- English: every release must bump the build number after `+` in `pubspec.yaml` (versionCode must strictly increase), and must be signed with the same `hawa` key — losing the key means users must uninstall to update.
