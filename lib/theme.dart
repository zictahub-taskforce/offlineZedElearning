import 'package:flutter/material.dart';

/// Colours taken from the web platform, so the two feel like one product.
abstract class Brand {
  static const blue = Color(0xFF066AC9);

  /// The web login's brand panel.
  static const deep = Color(0xFF0C4A6E);
  static const sky = Color(0xFFBAE6FD);

  /// The web sidebar runs from [navy] to [slate].
  static const navy = Color(0xFF0F172A);
  static const slate = Color(0xFF1E293B);

  /// The web dashboard's greeting card.
  static const green = Color(0xFF0DC285);
  static const orange = Color(0xFFF4811F);
  static const purple = Color(0xFF8540F5);
  static const ink = Color(0xFF1D3B53);
  static const muted = Color(0xFF5F6B7A);
  static const line = Color(0xFFE3E8EF);
  static const page = Color(0xFFF5F7F9);
  static const success = Color(0xFF0A8F67);
  static const danger = Color(0xFFD6293E);
  static const amber = Color(0xFFB45309);
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: Brand.blue,
    primary: Brand.blue,
    surface: Colors.white,
    onSurface: Brand.ink,
    error: Brand.danger,
  );
  const button = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(10)),
  );
  const buttonPadding = EdgeInsets.symmetric(horizontal: 20, vertical: 16);
  const buttonText = TextStyle(
    fontFamily: 'Figtree',
    fontSize: 15,
    fontWeight: FontWeight.w600,
  );
  return ThemeData(
    colorScheme: scheme,
    fontFamily: 'Figtree',
    scaffoldBackgroundColor: Brand.page,
    textTheme: const TextTheme(
      displaySmall: TextStyle(fontSize: 34, fontWeight: FontWeight.w800),
      headlineMedium: TextStyle(fontSize: 26, fontWeight: FontWeight.w700),
      titleLarge: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
      titleMedium: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      bodyLarge: TextStyle(fontSize: 16, height: 1.5),
      bodyMedium: TextStyle(fontSize: 15, height: 1.4),
      bodySmall: TextStyle(fontSize: 13, color: Brand.muted),
    ).apply(bodyColor: Brand.ink, displayColor: Brand.ink),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: button,
        padding: buttonPadding,
        textStyle: buttonText,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: button,
        padding: buttonPadding,
        textStyle: buttonText,
        side: const BorderSide(color: Brand.line),
        backgroundColor: Colors.white,
      ),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(10)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(10)),
        borderSide: BorderSide(color: Color(0xFFB8C2CE)),
      ),
    ),
    dividerTheme: const DividerThemeData(color: Brand.line, space: 1),
    tooltipTheme: const TooltipThemeData(
      waitDuration: Duration(milliseconds: 400),
    ),
  );
}

/// Icon and colour for a subject, matching the web platform's sidebar.
(IconData, Color) subjectStyle(String name) => switch (name) {
  'Biology' => (Icons.park, const Color(0xFFD6293E)),
  'Chemistry' => (Icons.water_drop, const Color(0xFF17A2B8)),
  'Physics' => (Icons.bolt, const Color(0xFF0CBC87)),
  'Mathematics' => (Icons.calculate, const Color(0xFF066AC9)),
  'English' => (Icons.menu_book, const Color(0xFFE3A008)),
  'Geography' => (Icons.public, const Color(0xFF0E7490)),
  'Computer Studies' => (Icons.computer_outlined, const Color(0xFF475569)),
  'Civic Education' => (
    Icons.account_balance_outlined,
    const Color(0xFF92610A),
  ),
  _ => (Icons.school_outlined, const Color(0xFF475569)),
};
