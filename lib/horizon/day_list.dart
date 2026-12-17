import 'package:flutter/material.dart';
import '../models/weather.dart';
import '../utils/insights.dart';
import '../utils/strings.dart';
import '../utils/units.dart';
import '../utils/wmo.dart';

/// The 10-day forecast as a plain list: one day per row —
/// day name · weather icon · chance of rain · high / low.
class DayList extends StatelessWidget {
  final Forecast f;
  final ValueChanged<DayPoint>? onTap;
  const DayList({super.key, required this.f, this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = f.localNow;
    final today = DateTime(t.year, t.month, t.day);
    final days = f.days.where((d) => !DateTime(d.date.year, d.date.month, d.date.day).isBefore(today)).take(10).toList();
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0B1440),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 0, 14, 6),
          child: Row(children: [
            const Icon(Icons.calendar_month_rounded, color: Colors.white, size: 22),
            const SizedBox(width: 8),
            Expanded(
              child: Text(S.t('days10'),
                  style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800)),
            ),
          ]),
        ),
        for (int i = 0; i < days.length; i++) ...[
          if (i > 0) Divider(height: 1, thickness: 1, indent: 14, endIndent: 14, color: Colors.white.withValues(alpha: 0.10)),
          _row(days[i], i == 0),
        ],
        if (f.estimated)
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(14, 6, 14, 6),
            child: Text(S.t('estNote'), style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 13)),
          ),
      ]),
    );
  }

  Widget _row(DayPoint d, bool first) {
    final rain = d.rainChance;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap == null ? null : () => onTap!(d),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 14, 10),
        child: Row(children: [
          Expanded(
            child: Text(Insights.dayName(d.date, f),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    color: Colors.white, fontSize: 18, fontWeight: first ? FontWeight.w900 : FontWeight.w700)),
          ),
          SizedBox(
            width: 44,
            child: Icon(Wmo.icon(d.code), color: Wmo.iconColor(d.code), size: 32),
          ),
          SizedBox(
            width: 70,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.water_drop_rounded, size: 16, color: rain >= 20 ? const Color(0xFF7CC8FF) : const Color(0x80FFFFFF)),
              const SizedBox(width: 3),
              Text('${f.estimated ? '≈' : ''}${Units.pct(rain)}',
                  style: TextStyle(
                      color: rain >= 20 ? const Color(0xFFB8E2FF) : const Color(0xCCFFFFFF),
                      fontSize: 15,
                      fontWeight: FontWeight.w700)),
            ]),
          ),
          SizedBox(
            width: 52,
            child: Text(Units.temp(d.max),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
          ),
          SizedBox(
            width: 46,
            child: Text(Units.temp(d.min),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFFB9C9F0), fontSize: 18, fontWeight: FontWeight.w600)),
          ),
        ]),
      ),
    );
  }
}
