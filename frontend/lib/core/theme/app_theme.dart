import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'app_colors.dart';
import 'savy_palette.dart';

/// Tema di Savy, chiaro e scuro.
///
/// I due temi escono dalla stessa funzione e differiscono solo per la
/// tavolozza: così un ritocco di forma (raggi, spaziature, pesi) non può
/// dimenticarsi di uno dei due.
class AppTheme {
  /// Catena tipografica di sistema. Lasciando `fontFamily` nullo, Flutter usa
  /// il font predefinito della piattaforma: SF Pro su iPhone e Mac, Roboto su
  /// Android. È esattamente l'aspetto che questo tema vuole ottenere, senza
  /// scaricare nulla: l'app si apre subito anche offline e al primo avvio.
  static const List<String> _systemFonts = <String>[
    'SF Pro Text',
    'Roboto',
    'Segoe UI',
    'Helvetica Neue',
    'Arial',
  ];

  static TextStyle _font({
    double? fontSize,
    FontWeight? fontWeight,
    Color? color,
    double? letterSpacing,
    double? height,
  }) {
    return TextStyle(
      fontFamilyFallback: _systemFonts,
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
    );
  }

  static ThemeData get lightTheme => _build(Brightness.light);

  static ThemeData get darkTheme => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final p = isDark ? SavyPalette.dark : SavyPalette.light;

    final colorScheme = isDark
        ? const ColorScheme.dark(
            primary: AppColors.primary,
            primaryContainer: AppColors.primaryDark,
            secondary: AppColors.primaryAccent,
            secondaryContainer: AppColors.primaryAccent,
            surface: AppColors.surfaceDark,
            surfaceContainerHighest: AppColors.surfaceVariantDark,
            error: AppColors.error,
            onPrimary: AppColors.textInverse,
            onSecondary: AppColors.textInverse,
            onSurface: AppColors.textPrimaryDark,
            onSurfaceVariant: AppColors.textSecondaryDark,
            outline: AppColors.textTertiaryDark,
            outlineVariant: AppColors.strokeDark,
          )
        : const ColorScheme.light(
            primary: AppColors.primary,
            primaryContainer: AppColors.primaryLight,
            secondary: AppColors.primaryAccent,
            secondaryContainer: AppColors.primaryAccent,
            surface: AppColors.surface,
            surfaceContainerHighest: AppColors.surfaceVariant,
            error: AppColors.error,
            onPrimary: AppColors.textInverse,
            onSecondary: AppColors.textInverse,
            onSurface: AppColors.textPrimary,
            onSurfaceVariant: AppColors.textSecondary,
            outline: AppColors.textTertiary,
            outlineVariant: AppColors.stroke,
          );

    final buttonShape =
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));
    final buttonText =
        _font(fontSize: 16, fontWeight: FontWeight.w700, letterSpacing: -0.2);

    OutlineInputBorder inputBorder(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: color, width: width),
        );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: p.background,
      canvasColor: p.background,
      cardColor: p.surface,
      dividerColor: p.stroke,
      extensions: [p],
      textTheme: _buildTextTheme(p),
      appBarTheme: AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        backgroundColor: Colors.transparent,
        foregroundColor: p.ink,
        systemOverlayStyle:
            isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        titleTextStyle: _font(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: p.ink,
          letterSpacing: -0.4,
        ),
        toolbarTextStyle: _font(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: p.ink,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: p.surface,
        shadowColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: p.stroke),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: AppColors.textInverse,
          elevation: 0,
          shadowColor: Colors.transparent,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          shape: buttonShape,
          textStyle: buttonText,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: AppColors.textInverse,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          shape: buttonShape,
          textStyle: buttonText,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.ink,
          side: BorderSide(color: p.stroke),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          shape: buttonShape,
          textStyle: buttonText,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.primary,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          textStyle: _font(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.2,
          ),
        ),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: AppColors.primary,
        foregroundColor: AppColors.textInverse,
        elevation: 6,
        shape: StadiumBorder(),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.background,
        border: inputBorder(p.stroke),
        enabledBorder: inputBorder(p.stroke),
        focusedBorder: inputBorder(AppColors.primary, 1.5),
        errorBorder: inputBorder(p.negative),
        focusedErrorBorder: inputBorder(p.negative, 1.5),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        hintStyle: _font(color: p.ink3, fontSize: 15),
        labelStyle: _font(color: p.ink2, fontSize: 15),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surface,
        modalBackgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        modalBarrierColor: const Color(0x7306060C),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        titleTextStyle: _font(
          fontSize: 19,
          fontWeight: FontWeight.w700,
          color: p.ink,
          letterSpacing: -0.3,
        ),
        contentTextStyle: _font(fontSize: 14.5, color: p.ink2, height: 1.45),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor:
            isDark ? AppColors.surfaceVariantDark : AppColors.textPrimary,
        contentTextStyle: _font(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: _font(fontSize: 15, color: p.ink),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll(Colors.white),
        trackColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? p.positive : p.chip,
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: p.glass,
        selectedItemColor: AppColors.primary,
        unselectedItemColor: p.ink3,
        type: BottomNavigationBarType.fixed,
        elevation: 0,
      ),
      dividerTheme: DividerThemeData(color: p.stroke, thickness: 1, space: 1),
      chipTheme: ChipThemeData(
        backgroundColor: p.chip,
        selectedColor: AppColors.primary.withValues(alpha: 0.13),
        side: BorderSide(color: p.stroke),
        labelStyle: _font(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          color: p.ink2,
        ),
        shape: const StadiumBorder(),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: AppColors.primary,
        linearTrackColor: p.chip,
        circularTrackColor: p.chip,
      ),
    );
  }

  static TextTheme _buildTextTheme(SavyPalette p) {
    return TextTheme(
      displayLarge: _font(
          fontSize: 52,
          fontWeight: FontWeight.w700,
          color: p.ink,
          letterSpacing: -2.3,
          height: 1.1),
      displayMedium: _font(
          fontSize: 40,
          fontWeight: FontWeight.w700,
          color: p.ink,
          letterSpacing: -1.4,
          height: 1.15),
      displaySmall: _font(
          fontSize: 34,
          fontWeight: FontWeight.w700,
          color: p.ink,
          letterSpacing: -1.2,
          height: 1.2),
      headlineLarge: _font(
          fontSize: 30,
          fontWeight: FontWeight.w700,
          color: p.ink,
          letterSpacing: -1.0,
          height: 1.15),
      headlineMedium: _font(
          fontSize: 26,
          fontWeight: FontWeight.w700,
          color: p.ink,
          letterSpacing: -0.8,
          height: 1.2),
      headlineSmall: _font(
          fontSize: 22,
          fontWeight: FontWeight.w700,
          color: p.ink,
          letterSpacing: -0.45,
          height: 1.25),
      titleLarge: _font(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: p.ink,
          letterSpacing: -0.4,
          height: 1.3),
      titleMedium: _font(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          color: p.ink,
          letterSpacing: -0.2,
          height: 1.35),
      titleSmall: _font(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: p.ink,
          letterSpacing: -0.1,
          height: 1.4),
      bodyLarge: _font(
          fontSize: 16,
          fontWeight: FontWeight.w400,
          color: p.ink,
          letterSpacing: -0.2,
          height: 1.45),
      bodyMedium: _font(
          fontSize: 14.5,
          fontWeight: FontWeight.w400,
          color: p.ink2,
          letterSpacing: -0.1,
          height: 1.45),
      bodySmall: _font(
          fontSize: 12.5,
          fontWeight: FontWeight.w400,
          color: p.ink3,
          height: 1.4),
      labelLarge: _font(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: p.ink,
          letterSpacing: -0.2),
      labelMedium: _font(
          fontSize: 13.5, fontWeight: FontWeight.w600, color: p.ink),
      labelSmall: _font(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: p.ink3,
          letterSpacing: 0.6),
    );
  }

  // ============================================================================
  // OMBRE
  // ============================================================================
  static List<BoxShadow> get cardShadow => SavyPalette.light.cardShadow;

  static List<BoxShadow> get elevatedShadow => [
        const BoxShadow(
          color: AppColors.shadowMedium,
          offset: Offset(0, 4),
          blurRadius: 16,
        ),
      ];

  static List<BoxShadow> get floatingShadow => [
        const BoxShadow(
          color: AppColors.shadowHeavy,
          offset: Offset(0, 8),
          blurRadius: 24,
        ),
      ];
}
