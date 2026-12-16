import 'dart:async';
import 'package:flutter/material.dart';
import 'package:startapp_sdk/startapp.dart';
import '../services/background.dart';

/// Start.io banner (Android & iOS only). App ID lives in AndroidManifest.xml / Info.plist.
class AdBanner extends StatefulWidget {
  const AdBanner({super.key});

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
    _sdk.loadBannerAd(StartAppBannerType.BANNER).then((ad) {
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
    return SafeArea(top: false, child: SizedBox(height: 50, child: Center(child: StartAppBanner(_ad!))));
  }
}
