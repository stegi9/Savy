import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/core/theme/app_colors.dart';
import 'package:savy_frontend/core/theme/app_theme.dart';

void main() {
  group('AppTheme · tema chiaro', () {
    test('adotta la palette dell\'app', () {
      final theme = AppTheme.lightTheme;
      // In Material 3 l'identità cromatica vive nel ColorScheme; primaryColor
      // è un residuo di Material 2 e non va usato come riferimento.
      expect(theme.colorScheme.primary, AppColors.primary);
      expect(theme.colorScheme.error, AppColors.error);
      expect(theme.scaffoldBackgroundColor, AppColors.background);
      expect(theme.colorScheme.surface, AppColors.surface);
    });

    test('dichiara la luminosità chiara e Material 3', () {
      final theme = AppTheme.lightTheme;
      expect(theme.brightness, Brightness.light);
      expect(theme.useMaterial3, isTrue);
      expect(theme.colorScheme.brightness, Brightness.light);
    });

    test('il testo su superficie resta leggibile', () {
      final theme = AppTheme.lightTheme;
      expect(theme.colorScheme.onSurface, AppColors.textPrimary);
      expect(theme.colorScheme.onPrimary, AppColors.textInverse);
    });
  });

  group('AppTheme · tema scuro', () {
    test('adotta le varianti scure della palette', () {
      final theme = AppTheme.darkTheme;
      expect(theme.colorScheme.primary, AppColors.primary);
      expect(theme.scaffoldBackgroundColor, AppColors.backgroundDark);
      expect(theme.colorScheme.surface, AppColors.surfaceDark);
    });

    test('dichiara la luminosità scura', () {
      final theme = AppTheme.darkTheme;
      expect(theme.brightness, Brightness.dark);
      expect(theme.colorScheme.brightness, Brightness.dark);
    });
  });

  group('AppTheme · coerenza fra i due temi', () {
    test('i due temi non condividono lo sfondo', () {
      final light = AppTheme.lightTheme;
      final dark = AppTheme.darkTheme;
      expect(light.scaffoldBackgroundColor,
          isNot(dark.scaffoldBackgroundColor));
    });

    test('entrambi definiscono un tema testuale completo',
        () {
      for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
        expect(theme.textTheme.bodyMedium, isNotNull);
        expect(theme.textTheme.titleLarge, isNotNull);
        expect(theme.textTheme.labelSmall, isNotNull);
      }
    });
  });
}
