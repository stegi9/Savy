import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/core/providers/ai_provider.dart';
import 'package:savy_frontend/core/providers/bank_provider.dart';
import 'package:savy_frontend/core/providers/preferences_provider.dart';
import 'package:savy_frontend/features/onboarding/presentation/screens/primi_passi_screen.dart';

import 'helpers/test_app.dart';

/// La guida ai primi passi, dopo la registrazione.
void main() {
  List<Override> stato({bool ai = false, bool banca = false}) => [
        aiConfiguredProvider.overrideWithValue(ai),
        bankConnectionsProvider.overrideWith((ref) => Future.value([
              if (banca) {'id': 'b1'},
            ])),
      ];

  testWidgets('elenca tutti i passi', (tester) async {
    await pumpApp(tester, const PrimiPassiScreen(), overrides: stato());

    for (final titolo in [
      'Collega il tuo modello AI',
      'Collega la banca',
      'Carica un estratto conto',
      'Sistema le categorie',
      'Cos\'è un trasferimento',
      'Leggi il report dettagliato',
    ]) {
      expect(find.text(titolo), findsOneWidget, reason: titolo);
    }
  });

  testWidgets('chiave AI e banca risultano fatte dallo stato vero',
      (tester) async {
    await pumpApp(tester, const PrimiPassiScreen(),
        overrides: stato(ai: true, banca: true));
    expect(find.byIcon(Icons.check_circle_rounded), findsNWidgets(2));
  });

  testWidgets('dal passo della banca si apre la guida', (tester) async {
    await pumpApp(tester, const PrimiPassiScreen(), overrides: stato());

    await tester.tap(find.text('Collega la banca'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Leggi la guida'));
    await tester.pumpAndSettle();

    expect(find.text('pagina /settings/bank/guida'), findsOneWidget);
  });

  testWidgets('il trasferimento si spiega con un esempio', (tester) async {
    await pumpApp(tester, const PrimiPassiScreen(), overrides: stato());

    await tester.tap(find.text('Cos\'è un trasferimento'));
    await tester.pumpAndSettle();

    expect(find.text('Totale dei conti: invariato'), findsOneWidget);
    // Con un conto solo non c'è dove trasferire: si propone il secondo.
    expect(find.text('Aggiungi un secondo conto'), findsOneWidget);
  });

  testWidgets('saltare la guida la chiude per sempre e porta alla dashboard',
      (tester) async {
    await pumpApp(tester, const PrimiPassiScreen(), overrides: stato());
    final container = ProviderScope.containerOf(
        tester.element(find.byType(PrimiPassiScreen)));
    await container.read(primiPassiProvider.notifier).daMostrare();

    await tester.tap(find.text('Salta la guida'));
    await tester.pumpAndSettle();

    expect(find.text('pagina /dashboard'), findsOneWidget);
    expect(container.read(primiPassiProvider), isFalse);
  });

  testWidgets('si arriva in fondo passo dopo passo', (tester) async {
    await pumpApp(tester, const PrimiPassiScreen(), overrides: stato());

    await tester.tap(find.text('Iniziamo'));
    await tester.pumpAndSettle();
    expect(find.text('Passo 1 di 6'), findsOneWidget);

    for (var i = 0; i < 5; i++) {
      await tester.tap(find.text('Avanti'));
      await tester.pumpAndSettle();
    }
    expect(find.text('Passo 6 di 6'), findsOneWidget);

    await tester.tap(find.text('Vai alla dashboard'));
    await tester.pumpAndSettle();
    expect(find.text('pagina /dashboard'), findsOneWidget);
  });
}
