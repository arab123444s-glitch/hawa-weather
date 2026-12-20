import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

/// Flutter has no built-in Material/Cupertino/Widgets translations for a few of
/// Hawa's languages (e.g. Turkmen, and Cupertino for Pashto). Fall back to the
/// default (English) framework strings for those instead of failing, while
/// Hawa's own strings stay fully translated.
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

class MaterialFallbackDelegate extends LocalizationsDelegate<MaterialLocalizations> {
  const MaterialFallbackDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MaterialLocalizations> load(Locale locale) =>
      GlobalMaterialLocalizations.delegate.isSupported(locale)
          ? GlobalMaterialLocalizations.delegate.load(locale)
          : DefaultMaterialLocalizations.load(locale);

  @override
  bool shouldReload(covariant LocalizationsDelegate<MaterialLocalizations> old) => false;
}

class WidgetsFallbackDelegate extends LocalizationsDelegate<WidgetsLocalizations> {
  const WidgetsFallbackDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<WidgetsLocalizations> load(Locale locale) =>
      GlobalWidgetsLocalizations.delegate.isSupported(locale)
          ? GlobalWidgetsLocalizations.delegate.load(locale)
          : DefaultWidgetsLocalizations.load(locale);

  @override
  bool shouldReload(covariant LocalizationsDelegate<WidgetsLocalizations> old) => false;
}
