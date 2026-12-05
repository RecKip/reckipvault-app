import 'package:flutter/material.dart';

/// RecKip Vault's design tokens. Same language as RecKip Pass and RecKip Spend:
/// cool grey-blue page, white cards with hairline borders, 18px radii,
/// Space Grotesk headings over Inter, filled inputs, pill chips.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.ink,
    required this.muted,
    required this.line,
    required this.border,
    required this.accent,
    required this.accentInk,
    required this.onAccent,
    required this.accentSoft,
    required this.good,
    required this.goodSoft,
    required this.warn,
    required this.warnSoft,
    required this.bad,
    required this.badSoft,
    required this.nav,
  });

  final Color bg, surface, surface2, ink, muted, line, border;
  final Color accent, accentInk, onAccent, accentSoft;
  final Color good, goodSoft, warn, warnSoft, bad, badSoft, nav;

  static const light = AppColors(
    bg: Color(0xFFF3F5FA),
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFEEF1F7),
    ink: Color(0xFF111827),
    muted: Color(0xFF5B6475),
    line: Color(0xFFE4E8F0),
    border: Color(0xFFDDE2EC),
    accent: Color(0xFF534AB7),
    accentInk: Color(0xFF3C3489),
    onAccent: Color(0xFFFFFFFF),
    accentSoft: Color(0xFFEEEDFE),
    good: Color(0xFF0F8A5F),
    goodSoft: Color(0xFFDEF5EA),
    warn: Color(0xFFA35A00),
    warnSoft: Color(0xFFFFF1DC),
    bad: Color(0xFFC52828),
    badSoft: Color(0xFFFDE6E6),
    nav: Color(0xFFFFFFFF),
  );

  static const dark = AppColors(
    bg: Color(0xFF0B0F19),
    surface: Color(0xFF141A29),
    surface2: Color(0xFF1C2438),
    ink: Color(0xFFE8ECF5),
    muted: Color(0xFF98A2B8),
    line: Color(0xFF222B40),
    border: Color(0xFF2A3550),
    accent: Color(0xFF9C94F2),
    accentInk: Color(0xFFC4BEFA),
    onAccent: Color(0xFF0B0F19),
    accentSoft: Color(0xFF26234A),
    good: Color(0xFF34D399),
    goodSoft: Color(0xFF17352B),
    warn: Color(0xFFFFB547),
    warnSoft: Color(0xFF2A2113),
    bad: Color(0xFFF87171),
    badSoft: Color(0xFF3A1D1D),
    nav: Color(0xFF0F1422),
  );

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) => t < 0.5 ? this : (other as AppColors? ?? this);
}

extension AppColorsX on BuildContext {
  AppColors get c => Theme.of(this).extension<AppColors>()!;
}

const radius = 18.0;
const fieldRadius = 14.0;
const headingFont = 'SpaceGrotesk';
const bodyFont = 'Inter';

class AppTheme {
  static ThemeData light() => _build(AppColors.light, Brightness.light);
  static ThemeData dark() => _build(AppColors.dark, Brightness.dark);

  static ThemeData _build(AppColors c, Brightness b) {
    final scheme = ColorScheme(
      brightness: b,
      primary: c.accent,
      onPrimary: c.onAccent,
      primaryContainer: c.accentSoft,
      onPrimaryContainer: c.accentInk,
      secondary: c.accent,
      onSecondary: c.onAccent,
      secondaryContainer: c.accentSoft,
      onSecondaryContainer: c.accentInk,
      tertiary: c.warn,
      onTertiary: c.onAccent,
      error: c.bad,
      onError: Colors.white,
      errorContainer: c.badSoft,
      onErrorContainer: c.bad,
      surface: c.bg,
      onSurface: c.ink,
      onSurfaceVariant: c.muted,
      surfaceContainerLowest: c.surface,
      surfaceContainerLow: c.surface,
      surfaceContainer: c.surface,
      surfaceContainerHigh: c.surface2,
      surfaceContainerHighest: c.surface2,
      outline: c.border,
      outlineVariant: c.line,
      shadow: Colors.black,
      inverseSurface: c.ink,
      onInverseSurface: c.bg,
    );

    final base = ThemeData(useMaterial3: true, colorScheme: scheme, fontFamily: bodyFont, brightness: b);
    final t = base.textTheme;
    TextStyle h(double size, {FontWeight w = FontWeight.w700, double ls = -0.4}) =>
        TextStyle(fontFamily: headingFont, fontSize: size, fontWeight: w, letterSpacing: ls, color: c.ink, height: 1.15);

    final text = t.copyWith(
      displaySmall: h(34),
      headlineLarge: h(30, ls: -0.5),
      headlineMedium: h(26),
      headlineSmall: h(22),
      titleLarge: h(20, ls: -0.2),
      titleMedium: TextStyle(fontFamily: bodyFont, fontSize: 16, fontWeight: FontWeight.w600, color: c.ink),
      titleSmall: TextStyle(fontFamily: bodyFont, fontSize: 15, fontWeight: FontWeight.w600, color: c.ink),
      bodyLarge: TextStyle(fontFamily: bodyFont, fontSize: 16, color: c.ink, height: 1.45),
      bodyMedium: TextStyle(fontFamily: bodyFont, fontSize: 15, color: c.ink, height: 1.45),
      bodySmall: TextStyle(fontFamily: bodyFont, fontSize: 13, color: c.muted, height: 1.4),
      labelLarge: TextStyle(fontFamily: bodyFont, fontSize: 15, fontWeight: FontWeight.w600, color: c.ink),
      labelMedium: TextStyle(fontFamily: bodyFont, fontSize: 13, fontWeight: FontWeight.w500, color: c.muted),
      labelSmall: TextStyle(fontFamily: bodyFont, fontSize: 12, fontWeight: FontWeight.w600, color: c.muted),
    );

    final shape14 = RoundedRectangleBorder(borderRadius: BorderRadius.circular(fieldRadius));
    const btnSize = Size(64, 50);
    const btnText = TextStyle(fontFamily: bodyFont, fontSize: 16, fontWeight: FontWeight.w600);

    OutlineInputBorder ob(Color col, [double w = 1]) =>
        OutlineInputBorder(borderRadius: BorderRadius.circular(fieldRadius), borderSide: BorderSide(color: col, width: w));

    return base.copyWith(
      extensions: [c],
      scaffoldBackgroundColor: c.bg,
      canvasColor: c.bg,
      textTheme: text,
      dividerTheme: DividerThemeData(color: c.line, thickness: 1, space: 1),
      appBarTheme: AppBarTheme(
        backgroundColor: c.bg,
        foregroundColor: c.ink,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        centerTitle: true,
        titleTextStyle: TextStyle(fontFamily: bodyFont, fontSize: 17, fontWeight: FontWeight.w600, color: c.ink),
      ),
      cardTheme: CardThemeData(
        color: c.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: c.line),
        ),
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        minVerticalPadding: 10,
        titleTextStyle: TextStyle(fontFamily: bodyFont, fontSize: 15, fontWeight: FontWeight.w600, color: c.ink),
        subtitleTextStyle: TextStyle(fontFamily: bodyFont, fontSize: 13, color: c.muted),
        iconColor: c.muted,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surface2,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: ob(c.border),
        enabledBorder: ob(c.border),
        focusedBorder: ob(c.accent, 1.5),
        errorBorder: ob(c.bad),
        focusedErrorBorder: ob(c.bad, 1.5),
        labelStyle: TextStyle(color: c.muted, fontSize: 15),
        floatingLabelStyle: TextStyle(color: c.accent, fontSize: 15, fontWeight: FontWeight.w500),
        hintStyle: TextStyle(color: c.muted.withValues(alpha: 0.8)),
        prefixIconColor: c.muted,
        suffixIconColor: c.muted,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: c.accent,
          foregroundColor: c.onAccent,
          minimumSize: btnSize,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          shape: shape14,
          textStyle: btnText,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          backgroundColor: c.surface,
          foregroundColor: c.ink,
          minimumSize: btnSize,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          side: BorderSide(color: c.border),
          shape: shape14,
          textStyle: btnText,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: c.accent,
          shape: shape14,
          textStyle: const TextStyle(fontFamily: bodyFont, fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: c.ink)),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: c.accent,
        foregroundColor: c.onAccent,
        elevation: 4,
        highlightElevation: 6,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        extendedTextStyle: btnText,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: c.surface,
        selectedColor: c.accent,
        side: BorderSide(color: c.line),
        shape: const StadiumBorder(),
        labelStyle: TextStyle(
          fontFamily: bodyFont,
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: WidgetStateColor.resolveWith((s) => s.contains(WidgetState.selected) ? c.onAccent : c.ink),
        ),
        secondaryLabelStyle: TextStyle(fontFamily: bodyFont, fontSize: 13, color: c.onAccent, fontWeight: FontWeight.w600),
        checkmarkColor: c.onAccent,
        showCheckmark: false,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.accent : c.surface),
          foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.onAccent : c.muted),
          side: WidgetStatePropertyAll(BorderSide(color: c.line)),
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
          textStyle: const WidgetStatePropertyAll(TextStyle(fontFamily: bodyFont, fontSize: 14, fontWeight: FontWeight.w600)),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll(Colors.white),
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.accent : c.border),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: c.nav,
        surfaceTintColor: Colors.transparent,
        indicatorColor: c.accentSoft,
        height: 68,
        elevation: 0,
        labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
              fontFamily: bodyFont,
              fontSize: 11.5,
              fontWeight: s.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
              color: s.contains(WidgetState.selected) ? c.accent : c.muted,
            )),
        iconTheme: WidgetStateProperty.resolveWith(
            (s) => IconThemeData(color: s.contains(WidgetState.selected) ? c.accent : c.muted, size: 24)),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: c.nav,
        indicatorColor: c.accentSoft,
        selectedIconTheme: IconThemeData(color: c.accent),
        unselectedIconTheme: IconThemeData(color: c.muted),
        selectedLabelTextStyle: TextStyle(fontFamily: bodyFont, fontSize: 14, fontWeight: FontWeight.w600, color: c.accentInk),
        unselectedLabelTextStyle: TextStyle(fontFamily: bodyFont, fontSize: 14, color: c.ink),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.bg,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: c.border,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        titleTextStyle: h(20, ls: -0.2),
        contentTextStyle: TextStyle(fontFamily: bodyFont, fontSize: 15, color: c.ink, height: 1.5),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: c.ink,
        contentTextStyle: TextStyle(fontFamily: bodyFont, color: c.bg, fontSize: 14, fontWeight: FontWeight.w500),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: c.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: c.line)),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: c.accent, linearTrackColor: c.line),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.accent : Colors.transparent),
      ),
    );
  }
}

/// Parses '#RRGGBB' into a Color.
Color hexColor(String hex) {
  final h = hex.replaceFirst('#', '');
  return Color(int.parse(h.length == 6 ? 'FF$h' : h, radix: 16));
}

/// Icons available for record types, by stored name.
const Map<String, IconData> categoryIcons = {
  'badge': Icons.badge_rounded,
  'account_balance': Icons.account_balance_rounded,
  'credit_card': Icons.credit_card_rounded,
  'phone': Icons.phone_iphone_rounded,
  'alternate_email': Icons.alternate_email_rounded,
  'key': Icons.key_rounded,
  'wifi': Icons.wifi_rounded,
  'bolt': Icons.bolt_rounded,
  'autorenew': Icons.autorenew_rounded,
  'medical_services': Icons.medical_services_rounded,
  'drive_eta': Icons.drive_eta_rounded,
  'directions_car': Icons.directions_car_rounded,
  'family_restroom': Icons.family_restroom_rounded,
  'shield': Icons.shield_rounded,
  'flight': Icons.flight_rounded,
  'school': Icons.school_rounded,
  'work': Icons.work_rounded,
  'home': Icons.home_rounded,
  'receipt_long': Icons.receipt_long_rounded,
  'gavel': Icons.gavel_rounded,
  'loyalty': Icons.loyalty_rounded,
  'account_balance_wallet': Icons.account_balance_wallet_rounded,
  'pets': Icons.pets_rounded,
  'savings': Icons.savings_rounded,
  'shopping_bag': Icons.shopping_bag_rounded,
  'devices': Icons.devices_rounded,
  'fitness_center': Icons.fitness_center_rounded,
  'restaurant': Icons.restaurant_rounded,
  'child_care': Icons.child_care_rounded,
  'menu_book': Icons.menu_book_rounded,
  'sports_soccer': Icons.sports_soccer_rounded,
  'music_note': Icons.music_note_rounded,
  'photo_camera': Icons.photo_camera_rounded,
  'local_hospital': Icons.local_hospital_rounded,
  'vaccines': Icons.vaccines_rounded,
  'construction': Icons.construction_rounded,
  'apartment': Icons.apartment_rounded,
  'business_center': Icons.business_center_rounded,
  'diamond': Icons.diamond_rounded,
  'star': Icons.star_rounded,
  'favorite': Icons.favorite_rounded,
  'folder': Icons.folder_rounded,
};

/// Maps category icon names to Material icons (rounded set).
IconData categoryIcon(String name) => categoryIcons[name] ?? Icons.folder_rounded;

/// Icon for a group type (Home, Business…).
IconData groupIcon(String? type) => switch (type) {
      'Home' => Icons.home_rounded,
      'Family' => Icons.family_restroom_rounded,
      'Business' => Icons.business_center_rounded,
      'Vehicle' => Icons.directions_car_rounded,
      'Property' => Icons.apartment_rounded,
      _ => Icons.workspaces_rounded,
    };
