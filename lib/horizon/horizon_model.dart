import 'dart:math';
import 'package:flutter/material.dart';
import '../models/weather.dart';
import '../utils/wmo.dart';

enum Precip { none, rain, snow, storm, fog }

/// Everything the landscape needs, pre-computed once per forecast.
/// Index i = hours since the first forecast hour (the current hour).
class HorizonModel {
  final Forecast f;
  final int n;
  final List<double> temp;
  final List<double> feels;
  final List<Color> skyTop;
  final List<Color> skyHorizon;
  final List<Color> dayTop; // the day's average sky, used when zoomed out
  final List<Color> dayHorizon;
  final List<double> light; // 0 night … 1 bright noon
  final List<double> cloud; // 0..1
  final List<double> intensity; // 0..1 precipitation strength
  final List<Precip> kind;
  final List<double> windLean; // -1..1
  final List<int> midnights; // indices where a new day starts
  final List<int> peaks; // daily max indices
  final List<int> valleys; // daily min indices
  final List<(double, double)> sunArcs; // (rise, set) in fractional hours
  final double tMin;
  final double tMax;
  final double nowOffset; // fractional hour of "now" relative to index 0

  HorizonModel._(this.f, this.n, this.temp, this.feels, this.skyTop, this.skyHorizon, this.dayTop, this.dayHorizon, this.light, this.cloud,
      this.intensity, this.kind, this.windLean, this.midnights, this.peaks, this.valleys, this.sunArcs,
      this.tMin, this.tMax, this.nowOffset);

  static final Map<Forecast, HorizonModel> _cache = {};

  factory HorizonModel.of(Forecast f) {
    final hit = _cache[f];
    if (hit != null) return hit;
    if (_cache.length > 12) _cache.clear();
    return _cache[f] = HorizonModel._build(f);
  }

  double hourOf(DateTime t) => t.difference(f.hours.first.time).inMinutes / 60.0;

  HourPoint at(int i) => f.hours[i.clamp(0, n - 1)];

  /// Linear interpolation of a per-hour series at fractional hour h.
  double lerpAt(List<double> s, double h) {
    if (s.isEmpty) return 0;
    final hc = h.clamp(0.0, (n - 1).toDouble());
    final a = hc.floor();
    final b = min(a + 1, n - 1);
    final t = hc - a;
    return s[a] + (s[b] - s[a]) * t;
  }

  Color colorAt(List<Color> s, double h) {
    final hc = h.clamp(0.0, (n - 1).toDouble());
    final a = hc.floor();
    final b = min(a + 1, n - 1);
    return Color.lerp(s[a], s[b], hc - a)!;
  }

  static HorizonModel _build(Forecast f) {
    final hrs = f.hours;
    final n = hrs.length;
    final t0 = hrs.first.time;
    double hOf(DateTime t) => t.difference(t0).inMinutes / 60.0;

    final temp = [for (final h in hrs) h.temp];
    final feels = [for (final h in hrs) h.feels];
    var lo = temp.reduce(min);
    var hi = temp.reduce(max);
    if (hi - lo < 8) {
      final mid = (hi + lo) / 2;
      lo = mid - 4;
      hi = mid + 4;
    }

    // Sun events
    final arcs = <(double, double)>[];
    for (final d in f.days) {
      final r = hOf(d.sunrise), s = hOf(d.sunset);
      if (s > r) arcs.add((r, s));
    }

    final skyTop = <Color>[];
    final skyHor = <Color>[];
    final light = <double>[];
    final cloud = <double>[];
    final inten = <double>[];
    final kind = <Precip>[];
    final lean = <double>[];
    const dayTop = Color(0xFF2A5FEA), dayHor = Color(0xFF8DCBFF);
    const duskTop = Color(0xFF392C78), duskHor = Color(0xFFFF9A62);
    const nightTop = Color(0xFF050920), nightHor = Color(0xFF1A2152);

    for (int i = 0; i < n; i++) {
      final h = hrs[i];
      final x = i.toDouble();
      // Sun elevation proxy
      double s = -1;
      double dist = 99;
      for (final (r, st) in arcs) {
        if (x >= r && x <= st) s = sin(pi * (x - r) / (st - r));
        dist = min(dist, min((x - r).abs(), (x - st).abs()));
      }
      Color top, hor;
      double l;
      if (s >= 0) {
        top = Color.lerp(duskTop, dayTop, sqrt(s).clamp(0.0, 1.0))!;
        hor = Color.lerp(duskHor, dayHor, (s * 2.4).clamp(0.0, 1.0))!;
        l = 0.25 + 0.75 * s;
      } else {
        final k = (dist / 1.0).clamp(0.0, 1.0);
        top = Color.lerp(duskTop, nightTop, k)!;
        hor = Color.lerp(Color.lerp(duskHor, nightHor, 0.35)!, nightHor, k)!;
        l = 0.15 * (1 - k);
      }
      final sky = Wmo.sky(h.code);
      var p = Precip.none;
      double it = 0;
      final wetCode = Wmo.intensity(h.code);
      if (sky == Sky.fog) p = Precip.fog;
      if (wetCode > 0 || h.rain >= 0.1) {
        it = max(wetCode, (h.rain / 4).clamp(0.15, 1.0));
        if (h.rain < 0.05 && h.rainChance < 35) it *= 0.4;
        p = sky == Sky.storm
            ? Precip.storm
            : sky == Sky.snow
                ? Precip.snow
                : Precip.rain;
      }
      final c = (h.cloud / 100.0).clamp(0.0, 1.0);
      var g = c * 0.62;
      if (p == Precip.rain || p == Precip.snow) g += 0.18;
      if (p == Precip.storm) g += 0.32;
      if (p == Precip.fog) g += 0.3;
      g = g.clamp(0.0, 0.9);
      final day = s >= 0;
      top = Color.lerp(top, day ? const Color(0xFF66758A) : const Color(0xFF1B212D), g)!;
      hor = Color.lerp(hor, day ? const Color(0xFFAEB8C4) : const Color(0xFF2A303D), g)!;
      skyTop.add(top);
      skyHor.add(hor);
      light.add(l * (1 - g * 0.5));
      cloud.add(c);
      inten.add(it);
      kind.add(p);
      final toward = (h.windDir + 180) * pi / 180;
      lean.add((sin(toward) * (h.wind / 45)).clamp(-1.0, 1.0));
    }

    // Day boundaries & extremes
    final mids = <int>[];
    final peaks = <int>[];
    final valleys = <int>[];
    int start = 0;
    for (int i = 1; i <= n; i++) {
      final newDay = i == n || hrs[i].time.day != hrs[i - 1].time.day;
      if (!newDay) continue;
      if (i < n) mids.add(i);
      if (i - start >= 4) {
        int mx = start, mn = start;
        for (int k = start; k < i; k++) {
          if (temp[k] > temp[mx]) mx = k;
          if (temp[k] < temp[mn]) mn = k;
        }
        peaks.add(mx);
        valleys.add(mn);
      }
      start = i;
    }

    // Average sky per calendar day (smooth sky when zoomed out to 10 days)
    final dTop = List<Color>.filled(n, Colors.black);
    final dHor = List<Color>.filled(n, Colors.black);
    int a0 = 0;
    for (int i = 1; i <= n; i++) {
      if (i < n && hrs[i].time.day == hrs[i - 1].time.day) continue;
      Color avg(List<Color> l) {
        double r = 0, g = 0, b = 0;
        for (int k = a0; k < i; k++) {
          r += l[k].r;
          g += l[k].g;
          b += l[k].b;
        }
        final c = (i - a0).toDouble();
        return Color.from(alpha: 1, red: r / c, green: g / c, blue: b / c);
      }
      final t = avg(skyTop), h = avg(skyHor);
      for (int k = a0; k < i; k++) {
        dTop[k] = t;
        dHor[k] = h;
      }
      a0 = i;
    }

    final now = f.localNow;
    final nowOff = (now.difference(t0).inMinutes / 60.0).clamp(0.0, (n - 1).toDouble());

    return HorizonModel._(f, n, temp, feels, skyTop, skyHor, dTop, dHor, light, cloud, inten, kind, lean, mids, peaks,
        valleys, arcs, lo - 1, hi + 1, nowOff);
  }

  /// Temperature colour scale (°C).
  static Color tempColor(double c) {
    const stops = [-15.0, 0.0, 10.0, 20.0, 30.0, 40.0];
    const cols = [
      Color(0xFF7DA7FF),
      Color(0xFF9CD6FF),
      Color(0xFF6FE3C1),
      Color(0xFFFFD66E),
      Color(0xFFFF9A4D),
      Color(0xFFFF4F5E),
    ];
    if (c <= stops.first) return cols.first;
    for (int i = 1; i < stops.length; i++) {
      if (c <= stops[i]) return Color.lerp(cols[i - 1], cols[i], (c - stops[i - 1]) / (stops[i] - stops[i - 1]))!;
    }
    return cols.last;
  }
}

/// Scroll position and zoom of the landscape (shared by painters and the readout).
class HorizonController extends ChangeNotifier {
  double _scroll = 0; // in px, = lensHour * pxPerHour
  double _pxPerHour = 56;
  double get scroll => _scroll;
  double get pxPerHour => _pxPerHour;
  double get lensHour => _scroll / _pxPerHour;
  double maxHour = 0;

  void setLensHour(double h) {
    _scroll = h.clamp(0.0, maxHour) * _pxPerHour;
    notifyListeners();
  }

  void dragBy(double px) {
    _scroll = (_scroll + px).clamp(0.0, maxHour * _pxPerHour);
    notifyListeners();
  }

  void setZoom(double pxPerHour) {
    final h = lensHour;
    _pxPerHour = pxPerHour;
    _scroll = h.clamp(0.0, maxHour) * _pxPerHour;
    notifyListeners();
  }
}

/// Vertical layout of a horizon, in pixels. Text zones never overlap:
///   [0, skyTop)            city name / updated (drawn by the parent)
///   [skyTop, ridgeTop-26)  readout (time, temperature, chips); sun & moon ride here
///   [ridgeTop, ridgeBottom] the land (= temperature curve) with high/low flags
///   [labelY, bottom)       hour labels, then day names
class HLayout {
  final double skyTop;
  final double ridgeTop;
  final double ridgeBottom;
  final double labelY;
  final double dayY;
  const HLayout(this.skyTop, this.ridgeTop, this.ridgeBottom, this.labelY, this.dayY);

  static const labelsHeight = 64.0;

  factory HLayout.of(Size s, double skyTop) {
    final dayY = s.height - 30;
    final labelY = dayY - 30;
    final ridgeBottom = labelY - 26;
    final ridgeTop = ridgeBottom - (s.height * 0.16).clamp(80.0, 130.0);
    return HLayout(skyTop, ridgeTop, ridgeBottom, labelY, dayY);
  }

  double get readoutBottom => ridgeTop - 28;

  @override
  bool operator ==(Object other) =>
      other is HLayout &&
      other.skyTop == skyTop &&
      other.ridgeTop == ridgeTop &&
      other.labelY == labelY &&
      other.dayY == dayY;
  @override
  int get hashCode => Object.hash(skyTop, ridgeTop, labelY, dayY);
}

/// Screen geometry of the landscape.
class HGeom {
  final Size size;
  final double lensX;
  final double scroll;
  final double pxPerHour;
  final bool rtl;
  final HLayout l;
  HGeom(this.size, this.lensX, this.scroll, this.pxPerHour, this.rtl, this.l);

  double get w => size.width;
  double get h => size.height;
  double get ridgeTop => l.ridgeTop;
  double get ridgeBottom => l.ridgeBottom;
  double get labelY => l.labelY;
  double get horizonY => ridgeTop;
  double get cloudY => l.skyTop + (ridgeTop - l.skyTop) * 0.30;
  double get sunPeakY => l.skyTop + 40;

  double x(double hour) {
    final lx = lensX + hour * pxPerHour - scroll;
    return rtl ? w - lx : lx;
  }

  double hourAtX(double sx) {
    final lx = rtl ? w - sx : sx;
    return (lx - lensX + scroll) / pxPerHour;
  }

  double get lensScreenX => rtl ? w - lensX : lensX;

  (int, int) visible(int n, {int margin = 2}) {
    final a = hourAtX(rtl ? w : 0);
    final b = hourAtX(rtl ? 0 : w);
    final lo = (min(a, b).floor() - margin).clamp(0, n - 1);
    final hi = (max(a, b).ceil() + margin).clamp(0, n - 1);
    return (lo, hi);
  }

  double yOfTemp(double t, double tMin, double tMax) =>
      ridgeTop + (1 - ((t - tMin) / (tMax - tMin)).clamp(0.0, 1.0)) * (ridgeBottom - ridgeTop);
}
