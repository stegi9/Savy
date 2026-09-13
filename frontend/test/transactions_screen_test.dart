import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/core/providers/app_providers.dart';
import 'package:savy_frontend/core/utils/formatters.dart';
import 'package:savy_frontend/features/transactions/presentation/screens/transactions_screen.dart';

import 'helpers/test_app.dart';

void main() {
  final oggi = DateTime.now();
  String iso(DateTime d) => d.toIso8601String();

  final movimenti = [
    {
      'id': 'tx-1',
      'user_id': 'u',
      'amount': 50.0,
      'merchant': 'Supermercato',
      'category_id': 'cat-1',
      'category_name': 'Spesa',
      'transaction_type': 'expense',
      'date': iso(oggi),
      'created_at': iso(oggi),
      'needs_review': false,
      'account_id': 'acc-1',
    },
    {
      'id': 'tx-2',
      'user_id': 'u',
      'amount': 1200.0,
      'merchant': 'Stipendio',
      'category_id': null,
      'transaction_type': 'income',
      'date': iso(oggi.subtract(const Duration(days: 1))),
      'created_at': iso(oggi),
      'needs_review': true,
      'account_id': 'acc-1',
    },
  ];

  final categorie = [
    {
      'id': 'cat-1',
      'name': 'Spesa',
      'color': '#068559',
      'icon': 'shopping_cart',
      'category_type': 'expense',
    },
  ];

  Widget app(List tx) => testApp(
        const TransactionsScreen(),
        overrides: [
          transactionsProvider.overrideWith((ref) => Future.value(tx)),
          categoriesProvider.overrideWith((ref) => Future.value(categorie)),
        ],
      );

  testWidgets('raggruppa per giorno con entrate in verde e uscite col meno',
      (tester) async {
    await pumpWidgetApp(tester, app(movimenti));

    expect(find.text('Movimenti'), findsOneWidget);
    expect(find.text('2 movimenti · tutti i conti'), findsOneWidget);
    expect(find.textContaining('OGGI'), findsOneWidget);
    expect(find.textContaining('IERI'), findsOneWidget);
    expect(find.text('Supermercato'), findsOneWidget);
    expect(find.text('Stipendio'), findsOneWidget);
    expect(find.text(Fmt.euro(-50)), findsWidgets);
    expect(find.text(Fmt.euro(1200, signed: true)), findsWidgets);
    expect(find.text('Spesa'), findsOneWidget);
    expect(find.text('Da categorizzare'), findsOneWidget);
  });

  testWidgets('il filtro «da categorizzare» tiene solo quelli senza categoria',
      (tester) async {
    await pumpWidgetApp(tester, app(movimenti));

    await tester.tap(find.byIcon(Icons.filter_list_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Da categorizzare').last);
    await tester.pumpAndSettle();

    expect(find.text('Stipendio'), findsOneWidget);
    expect(find.text('Supermercato'), findsNothing);
    expect(find.textContaining('1 movimento'), findsOneWidget);
  });

  testWidgets('senza movimenti spiega cosa fare', (tester) async {
    await pumpWidgetApp(tester, app(const []));

    expect(find.text('Nessun movimento'), findsOneWidget);
    expect(find.textContaining('Tocca «Nuova»'), findsOneWidget);
  });

  testWidgets('il pulsante Nuova apre il foglio del nuovo movimento',
      (tester) async {
    await pumpWidgetApp(tester, app(const []));

    await tester.tap(find.text('Nuova'));
    await tester.pumpAndSettle();

    expect(find.text('Nuovo movimento'), findsOneWidget);
    expect(find.text('Uscita'), findsOneWidget);
    expect(find.text('Entrata'), findsOneWidget);
    // Con un conto solo il trasferimento non si propone.
    expect(find.text('Trasferimento'), findsNothing);
  });

  testWidgets('con più conti mostra le pillole e il conto di ogni riga',
      (tester) async {
    await pumpApp(
      tester,
      const TransactionsScreen(),
      conti: const [contoIntesa, contoRevolut],
      overrides: [
        transactionsProvider.overrideWith((ref) => Future.value(movimenti)),
        categoriesProvider.overrideWith((ref) => Future.value(categorie)),
      ],
    );

    expect(find.text('Tutti'), findsOneWidget);
    expect(find.text('Revolut'), findsOneWidget);
    // «Intesa» compare nella pillola e accanto a ogni movimento.
    expect(find.text('Intesa'), findsNWidgets(3));
  });
}
