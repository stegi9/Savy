import 'package:flutter/material.dart';

/// Tavolozza di Savy.
///
/// I valori seguono le schermate di riferimento («App mobile con 11
/// schermate»): grigio caldo iOS come sfondo, superfici bianche con un bordo
/// appena accennato, blu di sistema come unico colore d'azione. Le varianti
/// per il tema scuro stanno accanto a quelle chiare, con il suffisso `Dark`.
class AppColors {
  // ============================================================================
  // PRIMARIO
  // ============================================================================
  static const Color primary = Color(0xFF0A84FF); // blu di sistema
  static const Color primaryLight = Color(0xFF64B5F6);
  static const Color primaryDark = Color(0xFF0066CC); // stato premuto
  static const Color primaryAccent = Color(0xFF5556FD); // indaco del coach

  // ============================================================================
  // SFUMATURE
  // ============================================================================
  static const Color gradientStart = Color(0xFF667EEA);
  static const Color gradientEnd = Color(0xFF764BA2);

  static const Color gradientBlueStart = Color(0xFF0A84FF);
  static const Color gradientBlueEnd = Color(0xFF5556FD);

  static const Color gradientGreenStart = Color(0xFF34C759);
  static const Color gradientGreenEnd = Color(0xFF30D158);

  // ============================================================================
  // SFONDI
  // ============================================================================
  static const Color background = Color(0xFFF5F5F7);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceVariant = Color(0xFFF2F2F7);
  static const Color surfaceElevated = Color(0xFFFEFEFE);

  /// Superficie traslucida della barra di navigazione e delle intestazioni
  /// fisse: lascia intravedere quello che scorre sotto.
  static const Color glass = Color(0xADFFFFFF);

  /// Bordo sottile di schede e campi.
  static const Color stroke = Color(0x14000000);

  /// Fondo di pillole, controlli segmentati e tracce delle barre.
  static const Color chip = Color(0x1A767684);

  // ============================================================================
  // TESTO
  // ============================================================================
  // Contrasti verificati su background (#F5F5F7) e surface (#FFFFFF).
  // Il grigio terziario delle schermate di riferimento (#A0A0AA) scende a
  // 2.4:1: qui resta un gradino più scuro, per superare 3:1.
  static const Color textPrimary = Color(0xFF0B0B10); // 18.9:1
  static const Color textSecondary = Color(0xFF6E6E78); // 4.6:1
  static const Color textTertiary = Color(0xFF86868B); // 3.3:1
  static const Color textInverse = Color(0xFFFFFFFF);

  // ============================================================================
  // STATO
  // ============================================================================
  static const Color success = Color(0xFF34C759);
  static const Color warning = Color(0xFFFF9500);
  static const Color error = Color(0xFFFF3B30);
  static const Color info = Color(0xFF0A84FF);

  // Varianti da usare quando il colore semantico fa da TESTO su sfondo chiaro:
  // i valori qui sopra sono pensati per riempimenti e badge e su bianco
  // scendono fino a 2.2:1, illeggibili. Questi superano 4.5:1.
  static const Color successText = Color(0xFF1D7A34); // 5.4:1 su surface
  static const Color warningText = Color(0xFFA25F00); // 5.0:1 su surface
  static const Color errorText = Color(0xFFC4271B); // 5.8:1 su surface
  static const Color infoText = Color(0xFF0060DF); // 5.6:1 su surface

  /// Importi in entrata, saldi in crescita.
  static const Color positive = Color(0xFF068559);

  /// Saldi negativi, budget sforati.
  static const Color negative = Color(0xFF9E0102);

  /// Scadenze imminenti.
  static const Color warn = Color(0xFFAA5F04);

  // ============================================================================
  // ACCENTI
  // ============================================================================
  static const Color accent = Color(0xFFFF2D55);
  static const Color accentOrange = Color(0xFFFF9500);
  static const Color accentPurple = Color(0xFF5556FD);
  static const Color accentTeal = Color(0xFF5AC8FA);
  static const Color accentIndigo = Color(0xFF5556FD);

  // ============================================================================
  // CATEGORIE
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
  // VETRO (compatibilità con i widget precedenti)
  // ============================================================================
  static const Color glassWhite = Color(0xCCFFFFFF);
  static const Color glassDark = Color(0x66000000);
  static const Color glassBlur = Color(0x33FFFFFF);

  // ============================================================================
  // DIVISORI
  // ============================================================================
  static const Color divider = Color(0xFFC6C6C8);
  static const Color dividerDark = Color(0xFF38383A);

  // ============================================================================
  // OMBRE
  // ============================================================================
  static const Color shadowLight = Color(0x1A0C1428);
  static const Color shadowMedium = Color(0x33000000);
  static const Color shadowHeavy = Color(0x4D000000);

  // ============================================================================
  // TEMA SCURO
  // ============================================================================
  static const Color backgroundDark = Color(0xFF08080C);
  static const Color surfaceDark = Color(0xFF15151B);
  static const Color surfaceVariantDark = Color(0xFF202028);
  static const Color glassDarkSurface = Color(0xAD202028);
  static const Color strokeDark = Color(0x1AFFFFFF);
  static const Color chipDark = Color(0x17FFFFFF);
  static const Color textPrimaryDark = Color(0xFFF5F5F7);
  static const Color textSecondaryDark = Color(0xFF9B9BA6);
  static const Color textTertiaryDark = Color(0xFF6E6E78);
  static const Color positiveDark = Color(0xFF23D310);
  static const Color negativeDark = Color(0xFFFF7A7A);
  static const Color warnDark = Color(0xFFE39B3C);

  // ============================================================================
  // EFFETTI
  // ============================================================================
  static const Color shimmerBase = Color(0xFFE0E0E0);
  static const Color shimmerHighlight = Color(0xFFF5F5F5);
  static const Color shimmerBaseDark = Color(0xFF2C2C2E);
  static const Color shimmerHighlightDark = Color(0xFF3A3A3C);
}
