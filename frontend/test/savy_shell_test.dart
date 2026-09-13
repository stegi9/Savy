import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/core/theme/app_theme.dart';
import 'package:savy_frontend/core/theme/savy_palette.dart';
import 'package:savy_frontend/core/widgets/savy_shell.dart';
import 'package:savy_frontend/core/widgets/savy_widgets.dart';

void main() {
  group('SavyShell.tabFor', () {
    test('associa ogni percorso alla voce giusta della barra', () {
      expect(SavyShell.tabFor('/dashboard'), SavyTab.home);
      expect(SavyShell.tabFor('/transactions'), SavyTab.movimenti);
      expect(SavyShell.tabFor('/reports'), SavyTab.report);
      expect(SavyShell.tabFor('/analytics/deep-dive'), SavyTab.report);
      expect(SavyShell.tabFor('/chat'), SavyTab.coach);
      expect(SavyShell.tabFor('/settings'), SavyTab.impostazioni);
      expect(SavyShell.tabFor('/settings/ai'), SavyTab.impostazioni);
      expect(SavyShell.tabFor('/categories'), SavyTab.impostazioni);
      // Conti e bollette si aprono dalla home: la barra resta su Home.
      expect(SavyShell.tabFor('/accounts'), SavyTab.home);
      expect(SavyShell.tabFor('/bills'), SavyTab.home);
    });
  });

  group('SavyPalette', () {
    test('entrambi i temi espongono la tavolozza', () {
      expect(AppTheme.lightTheme.extension<SavyPalette>(), SavyPalette.light);
      expect(AppTheme.darkTheme.extension<SavyPalette>(), SavyPalette.dark);
    });

    testWidgets('senza estensione si ricava dalla luminosità', (tester) async {
      late SavyPalette trovata;
      await tester.pumpWidget(
        Theme(
          data: ThemeData(brightness: Brightness.dark),
          child: Builder(builder: (context) {
            trovata = context.savy;
            return const SizedBox();
          }),
        ),
      );
      expect(trovata, SavyPalette.dark);
    });
  });

  group('SavyBottomNav', () {
    testWidgets('mostra le cinque voci e evidenzia quella corrente',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(
            bottomNavigationBar: SavyBottomNav(current: SavyTab.report),
          ),
        ),
      );
      for (final voce in [
        'Home',
        'Movimenti',
        'Report',
        'Coach',
        'Impostazioni'
      ]) {
        expect(find.text(voce), findsOneWidget);
      }
      final attiva = tester.widget<Text>(find.text('Report'));
      final inattiva = tester.widget<Text>(find.text('Home'));
      expect(attiva.style?.color, isNot(inattiva.style?.color));
    });
  });

  group('SavySegmented', () {
    testWidgets('riporta la voce toccata', (tester) async {
      String? scelto;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: SavySegmented<String>(
              value: 'a',
              segments: const [
                SavySegment('a', 'Uno'),
                SavySegment('b', 'Due')
              ],
              onChanged: (v) => scelto = v,
            ),
          ),
        ),
      );
      await tester.tap(find.text('Due'));
      expect(scelto, 'b');
    });
  });
}
