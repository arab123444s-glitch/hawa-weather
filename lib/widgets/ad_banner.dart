import 'dart:async';
import 'package:flutter/material.dart';
import 'package:startapp_sdk/startapp.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/background.dart';
import '../ui/style.dart';
import '../utils/strings.dart';

/// Start.io banner (Android & iOS only). App ID lives in AndroidManifest.xml / Info.plist.
class AdBanner extends StatefulWidget {
  /// BANNER (320×50, bottom bar) or MREC (300×250, card inside the list).
  final StartAppBannerType type;
  const AdBanner({super.key, this.type = StartAppBannerType.BANNER});

  bool get mrec => type == StartAppBannerType.MREC;

  /// Real ads by default. Build with `--dart-define=STARTIO_TEST=true`
  /// to show Start.io test ads (always filled) and check the integration.
  static const testMode = bool.fromEnvironment('STARTIO_TEST');

  @override
  State<AdBanner> createState() => _AdBannerState();
}

class _AdBannerState extends State<AdBanner> {
  final _sdk = StartAppSdk();
  StartAppBannerAd? _ad;
  Timer? _retry;
  int _attempt = 0;

  @override
  void initState() {
    super.initState();
    if (!isMobile) return;
    _sdk.setTestAdsEnabled(AdBanner.testMode);
    _load();
  }

  void _load() {
    _sdk.loadBannerAd(widget.type).then((ad) {
      if (mounted) setState(() => _ad = ad);
    }).catchError((Object e) {
      debugPrint('Start.io banner error: $e');
      // No fill yet (common for new apps): try again with back-off, up to ~10 min.
      _attempt++;
      if (_attempt <= 8 && mounted) {
        _retry = Timer(Duration(seconds: 15 * _attempt), _load);
      }
    });
  }

  @override
  void dispose() {
    _retry?.cancel();
    _ad?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_ad == null) return const SizedBox.shrink();
    if (widget.mrec) {
      // Card in the scroll list, styled like the other cards, clearly marked "Ad".
      return Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
        decoration: BoxDecoration(
          color: Hw.card,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: Hw.border),
        ),
        child: Column(children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: .12), borderRadius: BorderRadius.circular(8)),
              child: Text(S.t('adLabel'), style: Hw.t(11.5, w: FontWeight.w700, c: Hw.faint)),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(width: 300, height: 250, child: StartAppBanner(_ad!)),
        ]),
      );
    }
    return SafeArea(top: false, child: SizedBox(height: 50, child: Center(child: StartAppBanner(_ad!))));
  }
}


/// Full-screen ad only at natural breaks (closing the radar or the cities
/// screen), never at app start, at most once every 3 hours (saved on the phone).
class AdBreak {
  static const _key = 'adBreakAt';
  static const gap = Duration(hours: 3);
  static StartAppInterstitialAd? _ready;
  static bool _loading = false;
  static final DateTime _appStart = DateTime.now();

  /// Load one in the background when a screen that may end in a break opens.
  static Future<void> prepare() async {
    if (!isMobile || _ready != null || _loading) return;
    if (!await _due()) return;
    _loading = true;
    try {
      final sdk = StartAppSdk();
      sdk.setTestAdsEnabled(AdBanner.testMode);
      _ready = await sdk.loadInterstitialAd(onAdHidden: () => _ready = null, onAdNotDisplayed: () => _ready = null);
    } catch (e) {
      debugPrint('Start.io interstitial: $e');
    } finally {
      _loading = false;
    }
  }

  static Future<bool> _due() async {
    // Not in the first minute after start (no "app start" ads).
    if (DateTime.now().difference(_appStart) < const Duration(minutes: 1)) return false;
    final p = await SharedPreferences.getInstance();
    final last = p.getInt(_key) ?? 0;
    return DateTime.now().millisecondsSinceEpoch - last >= gap.inMilliseconds;
  }

  /// Show the prepared ad if one is ready and the 3-hour cap allows it.
  static Future<void> maybeShow() async {
    final ad = _ready;
    if (!isMobile || ad == null) return;
    if (!await _due()) return;
    _ready = null;
    try {
      final shown = await ad.show();
      if (shown) {
        final p = await SharedPreferences.getInstance();
        await p.setInt(_key, DateTime.now().millisecondsSinceEpoch);
      }
    } catch (e) {
      debugPrint('Start.io interstitial show: $e');
    }
  }
}
