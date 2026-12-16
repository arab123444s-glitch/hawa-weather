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
    if ((c >= 71 && c <= 77) || c == 85 || c == 86) return Sky.snow;
    if (c >= 95) return Sky.storm;
    return Sky.cloudy;
  }

  static bool isThunder(int c) => c >= 95;
  static bool isHeavySnow(int c) => c == 75 || c == 86;
  static bool isFreezing(int c) => c == 56 || c == 57 || c == 66 || c == 67;

  static String text(int c) {
    final ps = !S.en;
    switch (c) {
      case 0: return ps ? 'صاف آسمان' : 'Clear sky';
      case 1: return ps ? 'اکثراً صاف' : 'Mostly clear';
      case 2: return ps ? 'نیمه ورېځ' : 'Partly cloudy';
      case 3: return ps ? 'ورېځ' : 'Overcast';
      case 45: case 48: return ps ? 'لړې' : 'Fog';
      case 51: case 53: case 55: return ps ? 'نری باران' : 'Drizzle';
      case 56: case 57: return ps ? 'کنګل نری باران' : 'Freezing drizzle';
      case 61: return ps ? 'سپک باران' : 'Light rain';
      case 63: return ps ? 'باران' : 'Rain';
      case 65: return ps ? 'دروند باران' : 'Heavy rain';
      case 66: case 67: return ps ? 'کنګل باران' : 'Freezing rain';
      case 71: return ps ? 'سپکه واوره' : 'Light snow';
      case 73: return ps ? 'واوره' : 'Snow';
      case 75: return ps ? 'درنه واوره' : 'Heavy snow';
      case 77: return ps ? 'ږلۍ' : 'Snow grains';
      case 80: case 81: return ps ? 'لنډ باران' : 'Rain showers';
      case 82: return ps ? 'سخت لنډ باران' : 'Violent showers';
      case 85: case 86: return ps ? 'د واورې لنډې ورښتې' : 'Snow showers';
      case 95: return ps ? 'تندر او برېښنا' : 'Thunderstorm';
      case 96: case 99: return ps ? 'تندر له ږلۍ سره' : 'Thunderstorm with hail';
      default: return ps ? 'نامعلوم' : 'Unknown';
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
