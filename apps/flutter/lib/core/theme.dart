import 'package:flutter/material.dart';

/// PeerVPS's dark slate palette, shared by every view and platform.
abstract final class Palette {
  static const bg = Color(0xFF020617);
  static const panel = Color(0xFF0B1220);
  static const panelRaised = Color(0xFF111C30);
  static const border = Color(0xFF1E293B);
  static const text = Color(0xFFE2E8F0);
  static const muted = Color(0xFF94A3B8);
  static const faint = Color(0xFF64748B);
  static const accent = Color(0xFF22D3EE);
  static const accentDim = Color(0xFF0E7490);
  static const good = Color(0xFF34D399);
  static const warn = Color(0xFFFBBF24);
  static const bad = Color(0xFFFB7185);
  static const violet = Color(0xFFA78BFA);
}

ThemeData peerVpsTheme() {
  final base = ThemeData.dark(useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: Palette.bg,
    canvasColor: Palette.bg,
    colorScheme: base.colorScheme.copyWith(
      primary: Palette.accent,
      secondary: Palette.violet,
      surface: Palette.panel,
      error: Palette.bad,
      onPrimary: Palette.bg,
      onSurface: Palette.text,
    ),
    textTheme: base.textTheme.apply(bodyColor: Palette.text, displayColor: Palette.text),
    cardTheme: const CardThemeData(
      color: Palette.panel,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(14)),
        side: BorderSide(color: Palette.border),
      ),
    ),
    dividerTheme: const DividerThemeData(color: Palette.border, thickness: 1, space: 1),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: Palette.bg,
      hintStyle: const TextStyle(color: Palette.faint, fontSize: 12),
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Palette.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Palette.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Palette.accent),
      ),
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: Palette.accent,
      inactiveTrackColor: Palette.border,
      thumbColor: Palette.accent,
      overlayColor: Color(0x2222D3EE),
    ),
    snackBarTheme: const SnackBarThemeData(backgroundColor: Palette.panelRaised, contentTextStyle: TextStyle(color: Palette.text)),
    tabBarTheme: const TabBarThemeData(labelColor: Palette.accent, unselectedLabelColor: Palette.muted),
  );
}
