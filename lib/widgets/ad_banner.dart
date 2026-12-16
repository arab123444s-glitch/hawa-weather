import 'package:flutter/material.dart';
import 'package:startapp_sdk/startapp.dart';
import '../services/background.dart';

/// Start.io banner (Android & iOS only). App ID lives in AndroidManifest.xml / Info.plist.
class AdBanner extends StatefulWidget {
  const AdBanner({super.key});

  /// Set to false before publishing to the store to show real (paid) ads.
  static const testMode = false;

  @override
  State<AdBanner> createState() => _AdBannerState();
}

class _AdBannerState extends State<AdBanner> {
  final _sdk = StartAppSdk();
  StartAppBannerAd? _ad;

  @override
  void initState() {
    super.initState();
    if (!isMobile) return;
    _sdk.setTestAdsEnabled(AdBanner.testMode);
    _sdk.loadBannerAd(StartAppBannerType.BANNER).then((ad) {
      if (mounted) setState(() => _ad = ad);
    }).catchError((Object e) {
      debugPrint('Start.io banner error: $e');
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_ad == null) return const SizedBox.shrink();
    return SafeArea(top: false, child: Center(child: StartAppBanner(_ad!)));
  }
}
