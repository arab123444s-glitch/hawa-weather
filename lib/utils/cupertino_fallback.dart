import 'package:flutter/cupertino.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

/// Cupertino has no Pashto (and a few other) translations; fall back to the
/// default (English) Cupertino strings instead of failing for those locales.
class CupertinoFallbackDelegate extends LocalizationsDelegate<CupertinoLocalizations> {
  const CupertinoFallbackDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<CupertinoLocalizations> load(Locale locale) =>
      GlobalCupertinoLocalizations.delegate.isSupported(locale)
          ? GlobalCupertinoLocalizations.delegate.load(locale)
          : DefaultCupertinoLocalizations.load(locale);

  @override
  bool shouldReload(covariant LocalizationsDelegate<CupertinoLocalizations> old) => false;
}
