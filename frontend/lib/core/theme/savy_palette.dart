import 'package:flutter/material.dart';

import 'app_colors.dart';

/// Colori semantici delle schermate, per tema chiaro e scuro.
///
/// Il ColorScheme di Material non ha un posto per il bordo delle schede, i
/// tre livelli di grigio del testo o il vetro della barra di navigazione:
/// stanno qui, così ogni widget li chiede per nome invece di controllare a
/// mano se il tema è scuro.
@immutable
class SavyPalette extends ThemeExtension<SavyPalette> {
  final Color background;
  final Color surface;
  final Color glass;
  final Color stroke;
  final Color ink;
  final Color ink2;
  final Color ink3;
  final Color chip;
  final Color positive;
  final Color negative;
  final Color warn;
  final Color shadow;
  final Color wash1;
  final Color wash2;

  const SavyPalette({
    required this.background,
    required this.surface,
    required this.glass,
    required this.stroke,
    required this.ink,
    required this.ink2,
    required this.ink3,
    required this.chip,
    required this.positive,
    required this.negative,
    required this.warn,
    required this.shadow,
    required this.wash1,
    required this.wash2,
  });

  static const light = SavyPalette(
    background: AppColors.background,
    surface: AppColors.surface,
    glass: AppColors.glass,
    stroke: AppColors.stroke,
    ink: AppColors.textPrimary,
    ink2: AppColors.textSecondary,
    ink3: AppColors.textTertiary,
    chip: AppColors.chip,
    positive: AppColors.positive,
    negative: AppColors.negative,
    warn: AppColors.warn,
    shadow: AppColors.shadowLight,
    wash1: Color(0x290A84FF),
    wash2: Color(0x1F5556FD),
  );

  static const dark = SavyPalette(
    background: AppColors.backgroundDark,
    surface: AppColors.surfaceDark,
    glass: AppColors.glassDarkSurface,
    stroke: AppColors.strokeDark,
    ink: AppColors.textPrimaryDark,
    ink2: AppColors.textSecondaryDark,
    ink3: AppColors.textTertiaryDark,
    chip: AppColors.chipDark,
    positive: AppColors.positiveDark,
    negative: AppColors.negativeDark,
    warn: AppColors.warnDark,
    shadow: Color(0x8C000000),
    wash1: Color(0x380A84FF),
    wash2: Color(0x2E5556FD),
  );

  /// Ombra morbida e larga delle schede.
  List<BoxShadow> get cardShadow => [
        BoxShadow(color: shadow, blurRadius: 34, offset: const Offset(0, 10)),
      ];

  /// Ombra colorata sotto un pulsante pieno.
  static List<BoxShadow> glow(Color color, {double alpha = 0.3}) => [
        BoxShadow(
          color: color.withValues(alpha: alpha),
          blurRadius: 24,
          offset: const Offset(0, 10),
        ),
      ];

  @override
  SavyPalette copyWith({
    Color? background,
    Color? surface,
    Color? glass,
    Color? stroke,
    Color? ink,
    Color? ink2,
    Color? ink3,
    Color? chip,
    Color? positive,
    Color? negative,
    Color? warn,
    Color? shadow,
    Color? wash1,
    Color? wash2,
  }) {
    return SavyPalette(
      background: background ?? this.background,
      surface: surface ?? this.surface,
      glass: glass ?? this.glass,
      stroke: stroke ?? this.stroke,
      ink: ink ?? this.ink,
      ink2: ink2 ?? this.ink2,
      ink3: ink3 ?? this.ink3,
      chip: chip ?? this.chip,
      positive: positive ?? this.positive,
      negative: negative ?? this.negative,
      warn: warn ?? this.warn,
      shadow: shadow ?? this.shadow,
      wash1: wash1 ?? this.wash1,
      wash2: wash2 ?? this.wash2,
    );
  }

  @override
  SavyPalette lerp(SavyPalette? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return SavyPalette(
      background: l(background, other.background),
      surface: l(surface, other.surface),
      glass: l(glass, other.glass),
      stroke: l(stroke, other.stroke),
      ink: l(ink, other.ink),
      ink2: l(ink2, other.ink2),
      ink3: l(ink3, other.ink3),
      chip: l(chip, other.chip),
      positive: l(positive, other.positive),
      negative: l(negative, other.negative),
      warn: l(warn, other.warn),
      shadow: l(shadow, other.shadow),
      wash1: l(wash1, other.wash1),
      wash2: l(wash2, other.wash2),
    );
  }
}

extension SavyPaletteContext on BuildContext {
  /// La tavolozza del tema corrente.
  ///
  /// Se il tema non la dichiara, per esempio in un test che monta la
  /// schermata in un MaterialApp nudo, si ricava dalla luminosità.
  SavyPalette get savy {
    final theme = Theme.of(this);
    return theme.extension<SavyPalette>() ??
        (theme.brightness == Brightness.dark
            ? SavyPalette.dark
            : SavyPalette.light);
  }
}
