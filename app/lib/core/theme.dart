import 'package:flutter/material.dart';

class AppTheme {
  static const seed = Color(0xFF534AB7);

  static ThemeData light() => _base(Brightness.light);
  static ThemeData dark() => _base(Brightness.dark);

  static ThemeData _base(Brightness b) {
    final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: b);
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      appBarTheme: const AppBarTheme(centerTitle: false, scrolledUnderElevation: 0),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
      listTileTheme: const ListTileThemeData(contentPadding: EdgeInsets.symmetric(horizontal: 16)),
    );
  }
}

/// Parses '#RRGGBB' into a Color.
Color hexColor(String hex) {
  final h = hex.replaceFirst('#', '');
  return Color(int.parse(h.length == 6 ? 'FF$h' : h, radix: 16));
}

/// Maps category icon names stored in the DB to Material icons.
IconData categoryIcon(String name) => switch (name) {
      'badge' => Icons.badge_outlined,
      'medical_services' => Icons.medical_services_outlined,
      'drive_eta' => Icons.drive_eta_outlined,
      'directions_car' => Icons.directions_car_outlined,
      'family_restroom' => Icons.family_restroom_outlined,
      'shield' => Icons.shield_outlined,
      'flight' => Icons.flight_outlined,
      'school' => Icons.school_outlined,
      'work' => Icons.work_outline,
      'home' => Icons.home_outlined,
      'receipt_long' => Icons.receipt_long_outlined,
      'gavel' => Icons.gavel_outlined,
      _ => Icons.folder_outlined,
    };
