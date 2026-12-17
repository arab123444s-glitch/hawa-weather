import 'package:flutter/material.dart';
import 'strings.dart';

enum Sky { clear, partly, cloudy, fog, drizzle, rain, snow, storm }

/// WMO weather interpretation codes.
class Wmo {
  static Sky sky(int c) {
    if (c == 0 || c == 1) return Sky.clear;
    if (c == 2) return Sky.partly;
    if (c == 3) return Sky.cloudy;
    if (c == 45 || c == 48) return Sky.fog;
    if (c >= 51 && c <= 57) return Sky.drizzle;
    if ((c >= 61 && c <= 67) || (c >= 80 && c <= 82)) return Sky.rain;
    if ((c >= 71 && c <= 77) || c == 85 || c == 86 || c == 68 || c == 69) return Sky.snow;
    if (c >= 95) return Sky.storm;
    return Sky.cloudy;
  }

  static bool isThunder(int c) => c >= 95;
  static bool isHeavySnow(int c) => c == 75 || c == 86;
  static bool isFreezing(int c) => c == 56 || c == 57 || c == 66 || c == 67;

  static String key(int c) {
    switch (c) {
      case 0: return 'c0';
      case 1: return 'c1';
      case 2: return 'c2';
      case 3: return 'c3';
      case 45: case 48: return 'c45';
      case 51: case 53: case 55: return 'c51';
      case 56: case 57: return 'c56';
      case 61: return 'c61';
      case 63: return 'c63';
      case 65: return 'c65';
      case 66: case 67: return 'c66';
      case 68: case 69: return 'c68';
      case 71: return 'c71';
      case 73: return 'c73';
      case 75: return 'c75';
      case 77: return 'c77';
      case 80: case 81: return 'c80';
      case 82: return 'c82';
      case 85: case 86: return 'c85';
      case 95: return 'c95';
      case 96: case 99: return 'c96';
      default: return 'cX';
    }
  }

  static String text(int c) => S.t(key(c));

  /// 0..1 precipitation intensity hint from the code (used when mm is missing).
  static double intensity(int c) {
    switch (c) {
      case 51: case 56: case 61: case 71: case 80: case 85: case 68: return 0.35;
      case 53: case 63: case 73: case 81: case 77: return 0.6;
      case 55: case 57: case 65: case 66: case 67: case 75: case 82: case 86: case 69: case 95: case 96: case 99: return 1.0;
      default: return 0;
    }
  }

  static IconData icon(int c, {bool day = true}) {
    switch (sky(c)) {
      case Sky.clear: return day ? Icons.wb_sunny_rounded : Icons.nightlight_round;
      case Sky.partly: return day ? Icons.wb_cloudy_outlined : Icons.nights_stay_outlined;
      case Sky.cloudy: return Icons.cloud_rounded;
      case Sky.fog: return Icons.foggy;
      case Sky.drizzle: return Icons.grain_rounded;
      case Sky.rain: return Icons.water_drop_rounded;
      case Sky.snow: return Icons.ac_unit_rounded;
      case Sky.storm: return Icons.thunderstorm_rounded;
    }
  }

  static Color iconColor(int c, {bool day = true}) {
    switch (sky(c)) {
      case Sky.clear: return day ? const Color(0xFFFFC94D) : const Color(0xFFE8E6FF);
      case Sky.partly: return const Color(0xFFFFE29A);
      case Sky.cloudy: return const Color(0xFFE3E8F0);
      case Sky.fog: return const Color(0xFFD5D9E0);
      case Sky.drizzle:
      case Sky.rain: return const Color(0xFF8FD3FF);
      case Sky.snow: return Colors.white;
      case Sky.storm: return const Color(0xFFFFD54F);
    }
  }

  static List<Color> gradient(int c, bool day) {
    if (!day) {
      switch (sky(c)) {
        case Sky.clear:
        case Sky.partly: return const [Color(0xFF0B1026), Color(0xFF2B3A67)];
        case Sky.storm: return const [Color(0xFF0D0D1A), Color(0xFF2E2A4F)];
        default: return const [Color(0xFF1A2233), Color(0xFF3B4658)];
      }
    }
    switch (sky(c)) {
      case Sky.clear: return const [Color(0xFF2F80ED), Color(0xFF56CCF2)];
      case Sky.partly: return const [Color(0xFF4A7BD0), Color(0xFF8EB8E5)];
      case Sky.cloudy: return const [Color(0xFF5D6D82), Color(0xFF9AA8B8)];
      case Sky.fog: return const [Color(0xFF7D8590), Color(0xFFBFC5CC)];
      case Sky.drizzle:
      case Sky.rain: return const [Color(0xFF34495E), Color(0xFF6C8299)];
      case Sky.snow: return const [Color(0xFF8DA6C4), Color(0xFFDDE7F2)];
      case Sky.storm: return const [Color(0xFF232526), Color(0xFF414345)];
    }
  }
}
