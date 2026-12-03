import 'package:flutter/material.dart';

class AppColors {
  // Rich Navy & Cobalt Brand Palette
  static const Color brand = Color(0xFF1E3A5F); // Crisp oceanic navy
  static const Color brandHover = Color(0xFF162D4A);
  static const Color brandLight = Color(0xFFEEF4FF);
  static const Color brandDark = Color(
    0xFF5B93E8,
  ); // Lively cobalt-blue for dark theme

  // Harmonious Accents & Alerts
  static const Color accent = Color(0xFFF5A623); // Warm luminous gold
  static const Color success = Color(0xFF16A37A); // Fresh emerald green
  static const Color warning = Color(0xFFFB8C3C); // Warm tangerine
  static const Color destructive = Color(0xFFE55353); // Clean coral red

  // Light Theme
  static const Color lightBg = Color(0xFFF6F8FC);
  static const Color lightCard = Color(0xFFFFFFFF);
  static const Color lightBorder = Color(0xFFE2E8F0);
  static const Color lightText = Color(0xFF0F172A);
  static const Color lightTextMuted = Color(0xFF64748B);
  static const Color lightSecondary = Color(0xFFF1F5F9);

  // Dark Theme
  static const Color darkBg = Color(0xFF0B1120);
  static const Color darkCard = Color(0xFF141E30);
  static const Color darkBorder = Color(0xFF223049);
  static const Color darkText = Color(0xFFF1F5F9);
  static const Color darkTextMuted = Color(0xFF94A3B8);
  static const Color darkSecondary = Color(0xFF1C283E);

  // Deck color palettes (vibrant, clean, modern)
  static const Map<String, Color> deckColors = {
    'violet': Color(0xFF7C6CF0),
    'amber': Color(0xFFF5A623),
    'emerald': Color(0xFF16A37A),
    'rose': Color(0xFFEC5B76),
    'sky': Color(0xFF2B9FE8),
  };

  static const Map<String, Color> deckBgLight = {
    'violet': Color(0xFFFAFAFF),
    'amber': Color(0xFFFFFCF5),
    'emerald': Color(0xFFF6FCFA),
    'rose': Color(0xFFFFF8F9),
    'sky': Color(0xFFF5FAFF),
  };

  static const Map<String, Color> deckBgDark = {
    'violet': Color(0xFF181C30),
    'amber': Color(0xFF1E1C1A),
    'emerald': Color(0xFF122223),
    'rose': Color(0xFF221721),
    'sky': Color(0xFF132030),
  };
}
