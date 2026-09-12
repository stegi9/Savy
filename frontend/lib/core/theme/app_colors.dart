import 'package:flutter/material.dart';

/// SAVY Modern Color Palette - iOS/Revolut Inspired
/// Ultra-modern, sophisticated, premium feel
class AppColors {
  // ============================================================================
  // PRIMARY PALETTE - Deep Blue/Purple (Premium & Trustworthy)
  // ============================================================================
  static const Color primary = Color(0xFF0A84FF); // iOS Blue
  static const Color primaryLight = Color(0xFF64B5F6); // Lighter blue
  static const Color primaryDark = Color(0xFF0066CC); // Darker blue
  static const Color primaryAccent = Color(0xFF5E5CE6); // iOS Purple accent
  
  // ============================================================================
  // GRADIENT COLORS - For premium cards & backgrounds
  // ============================================================================
  static const Color gradientStart = Color(0xFF667EEA); // Purple
  static const Color gradientEnd = Color(0xFF764BA2); // Deep Purple
  
  static const Color gradientBlueStart = Color(0xFF0A84FF);
  static const Color gradientBlueEnd = Color(0xFF5E5CE6);
  
  static const Color gradientGreenStart = Color(0xFF34C759);
  static const Color gradientGreenEnd = Color(0xFF30D158);
  
  // ============================================================================
  // BACKGROUNDS - Elegant & Clean
  // ============================================================================
  static const Color background = Color(0xFFF5F5F7); // iOS light gray
  static const Color surface = Color(0xFFFFFFFF); // Pure white
  static const Color surfaceVariant = Color(0xFFF2F2F7); // iOS light surface
  static const Color surfaceElevated = Color(0xFFFEFEFE); // Slightly elevated
  
  // ============================================================================
  // TEXT COLORS - High contrast & readable
  // ============================================================================
  // Contrasti verificati su background (#F5F5F7) e surface (#FFFFFF).
  // I grigi iOS puri (#8E8E93 / #C7C7CC) scendevano a 2.99:1 e 1.55:1,
  // sotto la soglia WCAG: sono stati scuriti di un gradino.
  static const Color textPrimary = Color(0xFF000000); // True black — 19.3:1
  static const Color textSecondary = Color(0xFF6E6E73); // iOS gray scuro — 4.7:1
  static const Color textTertiary = Color(0xFF86868B); // iOS gray medio — 3.3:1
  static const Color textInverse = Color(0xFFFFFFFF); // White
  
  // ============================================================================
  // STATUS COLORS - iOS System Colors
  // ============================================================================
  static const Color success = Color(0xFF34C759); // iOS Green
  static const Color warning = Color(0xFFFF9500); // iOS Orange
  static const Color error = Color(0xFFFF3B30); // iOS Red
  static const Color info = Color(0xFF0A84FF); // iOS Blue

  // Varianti da usare quando il colore semantico fa da TESTO su sfondo chiaro:
  // i valori qui sopra sono pensati per riempimenti e badge e su bianco
  // scendono fino a 2.2:1, illeggibili. Questi superano 4.5:1.
  static const Color successText = Color(0xFF1D7A34); // 5.4:1 su surface
  static const Color warningText = Color(0xFFA25F00); // 5.0:1 su surface
  static const Color errorText = Color(0xFFC4271B); // 5.8:1 su surface
  static const Color infoText = Color(0xFF0060DF); // 5.6:1 su surface
  
  // ============================================================================
  // ACCENT COLORS - Vibrant & Modern
  // ============================================================================
  static const Color accent = Color(0xFFFF2D55); // iOS Pink
  static const Color accentOrange = Color(0xFFFF9500); // iOS Orange
  static const Color accentPurple = Color(0xFF5E5CE6); // iOS Purple
  static const Color accentTeal = Color(0xFF5AC8FA); // iOS Teal
  static const Color accentIndigo = Color(0xFF5856D6); // iOS Indigo
  
  // ============================================================================
  // CATEGORY COLORS - Distinct & Beautiful (iOS Inspired)
  // ============================================================================
  // Tavolozza da cui l'utente sceglie il colore di una categoria; le stesse
  // tinte finiscono nel grafico a torta delle spese, quindi devono restare
  // distinguibili a due a due anche per chi non distingue rosso e verde.
  //
  // I colori di sistema iOS usati in precedenza non reggevano: verde e menta
  // differivano di ΔE 2.9 e viola e indaco di 1.7 con protanopia, cioè erano
  // lo stesso colore. Questa serie è stata cercata per ottimizzazione e
  // verificata: ΔE minimo 15.5 a vista piena e 8.1 con daltonismo, su tutte
  // le 66 coppie.
  //
  // Cinque di questi colori stanno sotto 3:1 di contrasto sul bianco: ovunque
  // siano usati come riempimento serve un'etichetta testuale accanto, mai il
  // colore da solo a portare l'informazione.
  static const List<Color> categoryColors = [
    Color(0xFF9E0102), // Granata
    Color(0xFFFE77A6), // Rosa
    Color(0xFFAA5F04), // Bronzo
    Color(0xFF8E9F0F), // Oliva
    Color(0xFF23D310), // Verde brillante
    Color(0xFF068559), // Smeraldo
    Color(0xFF08B7C3), // Ciano
    Color(0xFF176DA7), // Blu
    Color(0xFF5556FD), // Indaco
    Color(0xFF9294FC), // Lavanda
    Color(0xFFC719C8), // Magenta
    Color(0xFF8D0677), // Prugna
  ];
  
  // ============================================================================
  // GLASSMORPHISM COLORS
  // ============================================================================
  static const Color glassWhite = Color(0xCCFFFFFF); // 80% white
  static const Color glassDark = Color(0x66000000); // 40% black
  static const Color glassBlur = Color(0x33FFFFFF); // 20% white
  
  // ============================================================================
  // BORDERS & DIVIDERS
  // ============================================================================
  static const Color divider = Color(0xFFC6C6C8); // iOS separator
  static const Color dividerDark = Color(0xFF38383A); // iOS separator (dark)

  // ============================================================================
  // SHADOWS & ELEVATION
  // ============================================================================
  static const Color shadowLight = Color(0x1A000000); // 10% black
  static const Color shadowMedium = Color(0x33000000); // 20% black
  static const Color shadowHeavy = Color(0x4D000000); // 30% black
  
  // ============================================================================
  // DARK MODE PALETTE
  // ============================================================================
  static const Color backgroundDark = Color(0xFF000000); // Pure black (iOS)
  static const Color surfaceDark = Color(0xFF1C1C1E); // iOS dark surface
  static const Color surfaceVariantDark = Color(0xFF2C2C2E); // iOS elevated dark
  static const Color textPrimaryDark = Color(0xFFFFFFFF); // White
  static const Color textSecondaryDark = Color(0xFF8E8E93); // iOS gray (same)
  
  // ============================================================================
  // SPECIAL EFFECTS
  // ============================================================================
  static const Color shimmerBase = Color(0xFFE0E0E0);
  static const Color shimmerHighlight = Color(0xFFF5F5F5);
  static const Color shimmerBaseDark = Color(0xFF2C2C2E);
  static const Color shimmerHighlightDark = Color(0xFF3A3A3C);
}
