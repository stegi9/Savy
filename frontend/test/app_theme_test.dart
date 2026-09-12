import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/core/theme/app_colors.dart';
import 'package:savy_frontend/core/theme/app_theme.dart';

/// Costruire un tema passa da google_fonts, che carica i font in modo
/// asincrono attraverso il binding dei servizi. Per questo i test usano
/// `testWidgets` con `runAsync` invece di un semplice `test`: fuori da un
/// ambiente widget il caricamento solleva un errore asincrono che non ha
/// nulla a che vedere con il tema.
Future<ThemeData> _light(WidgetTester tester) async {
  late ThemeData theme;
  await tester.runAsync(() async => theme = AppTheme.lightTheme);
  return theme;
}

Future<ThemeData> _dark(WidgetTester tester) async {
  late ThemeData theme;
  await tester.runAsync(() async => theme = AppTheme.darkTheme);
  return theme;
}

void main() {
  group('AppTheme · tema chiaro', () {
    testWidgets('adotta la palette dell\'app', (tester) async {
      final theme = await _light(tester);
      // In Material 3 l'identità cromatica vive nel ColorScheme; primaryColor
      // è un residuo di Material 2 e non va usato come riferimento.
      expect(theme.colorScheme.primary, AppColors.primary);
      expect(theme.colorScheme.error, AppColors.error);
      expect(theme.scaffoldBackgroundColor, AppColors.background);
      expect(theme.colorScheme.surface, AppColors.surface);
    });

    testWidgets('dichiara la luminosità chiara e Material 3', (tester) async {
      final theme = await _light(tester);
      expect(theme.brightness, Brightness.light);
      expect(theme.useMaterial3, isTrue);
      expect(theme.colorScheme.brightness, Brightness.light);
    });

    testWidgets('il testo su superficie resta leggibile', (tester) async {
      final theme = await _light(tester);
      expect(theme.colorScheme.onSurface, AppColors.textPrimary);
      expect(theme.colorScheme.onPrimary, AppColors.textInverse);
    });
  });

  group('AppTheme · tema scuro', () {
    testWidgets('adotta le varianti scure della palette', (tester) async {
      final theme = await _dark(tester);
      expect(theme.colorScheme.primary, AppColors.primary);
      expect(theme.scaffoldBackgroundColor, AppColors.backgroundDark);
      expect(theme.colorScheme.surface, AppColors.surfaceDark);
    });

    testWidgets('dichiara la luminosità scura', (tester) async {
      final theme = await _dark(tester);
      expect(theme.brightness, Brightness.dark);
      expect(theme.colorScheme.brightness, Brightness.dark);
    });
  });

  group('AppTheme · coerenza fra i due temi', () {
    testWidgets('i due temi non condividono lo sfondo', (tester) async {
      final light = await _light(tester);
      final dark = await _dark(tester);
      expect(light.scaffoldBackgroundColor,
          isNot(dark.scaffoldBackgroundColor));
    });

    testWidgets('entrambi definiscono un tema testuale completo',
        (tester) async {
      for (final theme in [await _light(tester), await _dark(tester)]) {
        expect(theme.textTheme.bodyMedium, isNotNull);
        expect(theme.textTheme.titleLarge, isNotNull);
        expect(theme.textTheme.labelSmall, isNotNull);
      }
    });
  });
}
