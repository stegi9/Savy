import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/core/theme/app_colors.dart';

/// Luminanza relativa secondo WCAG 2.1.
double _luminance(Color c) {
  double channel(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
}

/// Rapporto di contrasto fra due colori opachi, da 1:1 a 21:1.
double _contrast(Color a, Color b) {
  final la = _luminance(a);
  final lb = _luminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

double _toLinear(double v) =>
    v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();

/// Coordinate OKLab: spazio percettivamente uniforme, quindi le distanze
/// euclidee al suo interno corrispondono a differenze visive reali.
List<double> _oklab(Color c) {
  final r = _toLinear(c.r), g = _toLinear(c.g), b = _toLinear(c.b);
  final l = math
      .pow(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b, 1 / 3)
      .toDouble();
  final m = math
      .pow(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b, 1 / 3)
      .toDouble();
  final s = math
      .pow(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b, 1 / 3)
      .toDouble();
  return [
    0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
    1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
    0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
  ];
}

/// Differenza percettiva fra due colori, sulla scala ×100 usata dal settore.
double _deltaE(Color a, Color b) {
  final x = _oklab(a), y = _oklab(b);
  return 100 *
      math.sqrt(math.pow(x[0] - y[0], 2) +
          math.pow(x[1] - y[1], 2) +
          math.pow(x[2] - y[2], 2));
}

/// Sotto questa differenza due tinte non sono separabili nemmeno da chi ha
/// visione cromatica piena.
const double _minSeparation = 15.0;

/// Soglie WCAG 2.1 livello AA.
const double _aaText = 4.5; // testo normale
const double _aaLarge = 3.0; // testo grande e componenti UI

void main() {
  // I test verificano proprietà della palette, non i singoli valori esadecimali:
  // un ritocco di design non deve far fallire la suite, una regressione di
  // leggibilità sì.

  group('AppColors · contrasto in tema chiaro', () {
    test('il testo primario è leggibile su entrambi gli sfondi chiari', () {
      expect(_contrast(AppColors.textPrimary, AppColors.background),
          greaterThanOrEqualTo(_aaText));
      expect(_contrast(AppColors.textPrimary, AppColors.surface),
          greaterThanOrEqualTo(_aaText));
    });

    test('il testo secondario raggiunge la soglia per il testo normale', () {
      expect(_contrast(AppColors.textSecondary, AppColors.background),
          greaterThanOrEqualTo(_aaText));
      expect(_contrast(AppColors.textSecondary, AppColors.surface),
          greaterThanOrEqualTo(_aaText));
    });

    test('il testo terziario raggiunge almeno la soglia per il testo grande',
        () {
      expect(_contrast(AppColors.textTertiary, AppColors.background),
          greaterThanOrEqualTo(_aaLarge));
    });

    test('le varianti semantiche per il testo sono leggibili su bianco', () {
      for (final entry in <String, Color>{
        'successText': AppColors.successText,
        'warningText': AppColors.warningText,
        'errorText': AppColors.errorText,
        'infoText': AppColors.infoText,
      }.entries) {
        expect(
          _contrast(entry.value, AppColors.surface),
          greaterThanOrEqualTo(_aaText),
          reason: '${entry.key} non raggiunge $_aaText:1 su surface',
        );
      }
    });
  });

  group('AppColors · contrasto in tema scuro', () {
    test('il testo primario è leggibile sugli sfondi scuri', () {
      expect(_contrast(AppColors.textPrimaryDark, AppColors.backgroundDark),
          greaterThanOrEqualTo(_aaText));
      expect(_contrast(AppColors.textPrimaryDark, AppColors.surfaceDark),
          greaterThanOrEqualTo(_aaText));
    });

    test('il testo secondario è leggibile sugli sfondi scuri', () {
      expect(_contrast(AppColors.textSecondaryDark, AppColors.backgroundDark),
          greaterThanOrEqualTo(_aaText));
      expect(_contrast(AppColors.textSecondaryDark, AppColors.surfaceDark),
          greaterThanOrEqualTo(_aaText));
    });
  });

  group('AppColors · colori delle categorie', () {
    test('sono dodici e tutti diversi fra loro', () {
      expect(AppColors.categoryColors, hasLength(12));
      expect(AppColors.categoryColors.toSet(), hasLength(12));
    });

    test('sono tutti completamente opachi', () {
      for (final c in AppColors.categoryColors) {
        expect(c.a, 1.0, reason: 'un colore di categoria non è opaco');
      }
    });

    test('ogni coppia resta distinguibile in un grafico a torta', () {
      // In una torta qualsiasi categoria può finire accanto a qualsiasi altra,
      // quindi il vincolo vale su tutte le 66 coppie, non solo sulle adiacenti.
      var worst = double.infinity;
      String? worstPair;

      for (var i = 0; i < AppColors.categoryColors.length; i++) {
        for (var j = i + 1; j < AppColors.categoryColors.length; j++) {
          final d =
              _deltaE(AppColors.categoryColors[i], AppColors.categoryColors[j]);
          if (d < worst) {
            worst = d;
            worstPair = 'slot $i e $j';
          }
        }
      }

      expect(
        worst,
        greaterThanOrEqualTo(_minSeparation),
        reason: 'la coppia più critica ($worstPair) differisce di solo '
            '${worst.toStringAsFixed(1)} su una soglia di $_minSeparation',
      );
    });
  });

  group('AppColors · completezza della palette', () {
    test('ogni colore di superficie ha la controparte per il tema scuro', () {
      expect(AppColors.backgroundDark, isNot(AppColors.background));
      expect(AppColors.surfaceDark, isNot(AppColors.surface));
      expect(AppColors.surfaceVariantDark, isNot(AppColors.surfaceVariant));
      expect(AppColors.dividerDark, isNot(AppColors.divider));
    });

    test('i colori di stato sono distinguibili fra loro', () {
      final states = <Color>[
        AppColors.success,
        AppColors.warning,
        AppColors.error,
        AppColors.info,
      ];
      expect(states.toSet(), hasLength(states.length));
    });
  });
}
