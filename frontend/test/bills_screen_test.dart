import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/core/providers/app_providers.dart';
import 'package:savy_frontend/core/utils/formatters.dart';
import 'package:savy_frontend/features/bills/presentation/screens/bills_screen.dart';

import 'helpers/test_app.dart';

void main() {
  final oggi = DateTime.now();
  // Un giorno che scade entro la settimana e uno più avanti nel mese, in
  // qualunque giorno venga eseguito il test.
  final traDue = oggi.add(const Duration(days: 2));
  final traVenti = oggi.add(const Duration(days: 20));

  final bollette = [
    {
      'id': 'bill-1',
      'name': 'Netflix',
      'amount': 15.99,
      'due_day': traDue.day,
      'category': 'subscription',
      'provider': 'Netflix',
    },
    {
      'id': 'bill-2',
      'name': 'Affitto',
      'amount': 800.0,
      'due_day': traVenti.day,
      'category': 'other',
    },
  ];

  Widget app(List b) => testApp(
        const BillsScreen(),
        overrides: [
          billsProvider.overrideWith((ref) => Future.value(b)),
        ],
      );

  testWidgets('divide le scadenze vicine da quelle più avanti', (tester) async {
    await pumpWidgetApp(tester, app(bollette));

    expect(find.text('Bollette'), findsOneWidget);
    expect(find.text('Netflix'), findsOneWidget);
    expect(find.text('Affitto'), findsOneWidget);
    expect(find.text(Fmt.euro(15.99)), findsWidgets);
    expect(find.text(Fmt.euro(800)), findsOneWidget);
    expect(find.text('Tra 2 giorni'), findsOneWidget);
    expect(find.text('IN SCADENZA'), findsOneWidget);
    expect(find.text('PIÙ AVANTI'), findsOneWidget);
    expect(find.text('ENTRO 7 GIORNI'), findsOneWidget);
    expect(find.text('TOTALE MESE'), findsOneWidget);
    expect(find.text(Fmt.euro(815.99)), findsOneWidget);
  });

  testWidgets('senza bollette invita ad aggiungerne una', (tester) async {
    await pumpWidgetApp(tester, app(const []));

    expect(find.text('Nessuna bolletta'), findsOneWidget);
    expect(find.text('Nuova bolletta'), findsWidgets);
  });

  testWidgets('«+ Nuova» apre il modulo', (tester) async {
    await pumpWidgetApp(tester, app(bollette));

    await tester.tap(find.text('+ Nuova'));
    await tester.pumpAndSettle();

    expect(find.text('Nuova bolletta'), findsWidgets);
    expect(find.text('Fornitore'), findsOneWidget);
    expect(find.text('Salva bolletta'), findsOneWidget);
  });
}
