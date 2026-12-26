import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../services/background.dart';
import '../services/storage.dart';
import '../ui/style.dart';
import '../utils/strings.dart';
import '../utils/units.dart';

/// Full-page settings: language, units, clock, notifications, motion, sources.
class SettingsScreen extends StatefulWidget {
  final Settings settings;
  final ValueChanged<Settings> onChanged;
  const SettingsScreen({super.key, required this.settings, required this.onChanged});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late Settings _s = widget.settings;

  void _upd(Settings n) {
    setState(() => _s = n);
    widget.onChanged(n);
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context); // rebuild right away when the language changes
    final rtl = S.rtl;
    // Re-read S.* every build: the language may just have changed.
    return Directionality(
      textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: Hw.bg,
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF0A1024), Color(0xFF141E3C)],
            ),
          ),
          child: SafeArea(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
              Row(children: [
                IconButton(
                  iconSize: 28,
                  icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                  onPressed: () => Navigator.pop(context),
                ),
                const SizedBox(width: 4),
                Expanded(child: Text(S.t('settings'), style: Hw.t(28, w: FontWeight.w800))),
              ]),
              _section(S.t('language'), Icons.translate_rounded),
              Wrap(spacing: 8, runSpacing: 8, children: [
                _langChip(null, S.t('autoLang'), sub: S.names[S.resolve(null, _s.geoLanguage)]),
                for (final code in S.supported) _langChip(code, S.names[code]!),
              ]),
              _section(S.t('tempUnit'), Icons.thermostat_rounded),
              _segment([
                (Units.ltr('°C'), !_s.fahrenheit, () => _upd(_s.copyWith(fahrenheit: false))),
                (Units.ltr('°F'), _s.fahrenheit, () => _upd(_s.copyWith(fahrenheit: true))),
              ]),
              _section(S.t('windUnit'), Icons.air_rounded),
              _segment([
                ('km/h', !_s.mph, () => _upd(_s.copyWith(mph: false))),
                ('mph', _s.mph, () => _upd(_s.copyWith(mph: true))),
              ]),
              _section(S.t('timeFormat'), Icons.schedule_rounded),
              _segment([
                ('${S.t('h12')}\n${Units.example(false)}', !_s.h24, () => _upd(_s.copyWith(h24: false))),
                ('${S.t('h24')}\n${Units.example(true)}', _s.h24, () => _upd(_s.copyWith(h24: true))),
              ], tall: true),
              _section(S.t('notifications'), Icons.notifications_active_rounded),
              if (!kIsWeb)
                FutureBuilder<bool>(
                  future: Background.notificationsAllowed(),
                  builder: (_, snap) => snap.data == false
                      ? _tile(
                          icon: Icons.notifications_off_rounded,
                          iconColor: const Color(0xFFFF6B6B),
                          title: S.t('nBlocked'),
                          onTap: () async {
                            final ok = await Background.askPermission();
                            if (!ok) await Geolocator.openAppSettings();
                            setState(() {});
                          },
                        )
                      : const SizedBox.shrink(),
                ),
              _switch(S.t('nMorning'), S.t('chDailySub'), _s.nMorning, (v) => _upd(_s.copyWith(nMorning: v))),
              if (_s.nMorning)
                _tile(
                  icon: Icons.alarm_rounded,
                  title: S.t('nMorningTime'),
                  trailing: Text(Units.hm(DateTime(2026, 1, 1, _s.morningMin ~/ 60, _s.morningMin % 60)),
                      style: Hw.t(18, w: FontWeight.w800, c: Hw.accent)),
                  onTap: () async {
                    final t = await showTimePicker(
                      context: context,
                      initialTime: TimeOfDay(hour: _s.morningMin ~/ 60, minute: _s.morningMin % 60),
                      builder: (c, child) => MediaQuery(
                        data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: _s.h24),
                        child: child!,
                      ),
                    );
                    if (t == null) return;
                    _upd(_s.copyWith(morningMin: t.hour * 60 + t.minute));
                  },
                ),
              _switch(
                  S.t('nHourly'),
                  S.f('nHourlySub', {'a': Units.hour(DateTime(2026, 1, 1, 6)), 'b': Units.hour(DateTime(2026, 1, 1, 22))}),
                  _s.nHourly,
                  (v) => _upd(_s.copyWith(nHourly: v))),
              _switch(S.t('nRain'), S.t('nRainSub'), _s.nRain, (v) => _upd(_s.copyWith(nRain: v))),
              _switch(S.t('nStorm'), S.t('nStormSub'), _s.nStorm, (v) => _upd(_s.copyWith(nStorm: v))),
              _switch(S.t('nExtreme'), S.t('nExtremeSub'), _s.nExtreme, (v) => _upd(_s.copyWith(nExtreme: v))),
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
                child: Text(S.t('nHomeCity'), style: Hw.t(13.5, c: Hw.faint)),
              ),
              _section(S.t('motion'), Icons.screen_rotation_alt_rounded),
              _switch(S.t('motion'), S.t('motionSub'), _s.motion, (v) => _upd(_s.copyWith(motion: v))),
              _section(S.t('sources'), Icons.info_outline_rounded),
              GlassCard(
                child: Text(
                  '${S.t('source')}\n'
                  'Weather data: MET Norway (CC BY 4.0)\n'
                  '${S.t('osm')}\n'
                  'Font: Vazirmatn (SIL OFL 1.1)',
                  style: Hw.t(14, c: Hw.soft, h: 1.6),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _section(String t, IconData i) => Padding(
        padding: const EdgeInsets.fromLTRB(6, 22, 6, 10),
        child: Row(children: [
          Icon(i, size: 20, color: Hw.faint),
          const SizedBox(width: 8),
          Expanded(child: Text(t, style: Hw.t(16, w: FontWeight.w800, c: Hw.soft))),
        ]),
      );

  Widget _langChip(String? code, String label, {String? sub}) {
    final on = _s.language == code;
    return Material(
      color: on ? Colors.white : Colors.white.withValues(alpha: .08),
      shape: StadiumBorder(side: BorderSide(color: Colors.white.withValues(alpha: on ? 1 : .2))),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: () => _upd(code == null ? _s.copyWith(systemLanguage: true) : _s.copyWith(language: code)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Text(
            sub == null ? label : '$label · $sub',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: on ? Hw.bg : Colors.white,
              // Each language name in its own script; Arabic-script names use Vazirmatn.
              fontFamily: code != null && S.isRtl(code) ? 'Vazirmatn' : Hw.family,
            ),
          ),
        ),
      ),
    );
  }

  Widget _segment(List<(String, bool, VoidCallback)> items, {bool tall = false}) => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: .08), borderRadius: BorderRadius.circular(18)),
        child: Row(children: [
          for (final (label, on, tap) in items)
            Expanded(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                decoration: BoxDecoration(
                  color: on ? Colors.white : Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: tap,
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: tall ? 10 : 13),
                    child: Text(label,
                        textAlign: TextAlign.center,
                        style: Hw.t(17, w: FontWeight.w800, c: on ? Hw.bg : Colors.white, h: 1.3)),
                  ),
                ),
              ),
            ),
        ]),
      );

  Widget _switch(String title, String sub, bool v, ValueChanged<bool> on) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: GlassCard(
          padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
          onTap: () => on(!v),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: Hw.t(17, w: FontWeight.w700)),
                Text(sub, style: Hw.t(13.5, c: Hw.soft)),
              ]),
            ),
            Switch(value: v, onChanged: on, activeThumbColor: Colors.white, activeTrackColor: const Color(0xFF3D7BFF)),
          ]),
        ),
      );

  Widget _tile({required IconData icon, required String title, Widget? trailing, Color? iconColor, VoidCallback? onTap}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: GlassCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          onTap: onTap,
          child: Row(children: [
            Icon(icon, color: iconColor ?? Colors.white, size: 26),
            const SizedBox(width: 12),
            Expanded(child: Text(title, style: Hw.t(16.5, w: FontWeight.w700, c: iconColor ?? Colors.white))),
            if (trailing != null) trailing,
          ]),
        ),
      );
}
