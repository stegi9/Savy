import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/core/providers/app_providers.dart';
import 'package:savy_frontend/core/services/api_client.dart';
import 'package:savy_frontend/core/utils/formatters.dart';
import 'package:savy_frontend/features/transactions/presentation/screens/transactions_screen.dart';

import 'helpers/test_app.dart';

/// Registra i movimenti segnati come visti, come farebbe il backend.
class _ApiFinta extends ApiClient {
  final visti = <String>[];
  final rimessi = <String>[];

  _ApiFinta() : super(baseUrl: 'http://test');

  @override
  Future<void> markTransactionsReviewed(List<String> ids,
      {bool reviewed = true}) async {
    (reviewed ? visti : rimessi).addAll(ids);
  }
}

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

  group('revisione', () {
    Map<String, dynamic> arrivato(String id, String nome,
            {String source = 'bank', bool reviewed = false}) =>
        {
          'id': id,
          'user_id': 'u',
          'amount': 20.0,
          'merchant': nome,
          'category_id': 'cat-1',
          'category_name': 'Spesa',
          'transaction_type': 'expense',
          'date': iso(oggi),
          'created_at': iso(oggi),
          'needs_review': false,
          'reviewed': reviewed,
          'source': source,
          'account_id': 'acc-1',
        };

    final elenco = [
      arrivato('b1', 'Esselunga'),
      arrivato('b2', 'Trenitalia'),
      arrivato('b3', 'Farmacia', reviewed: true),
      arrivato('m1', 'Bar', source: 'manual'),
    ];

    Future<_ApiFinta> apri(WidgetTester tester) async {
      final api = _ApiFinta();
      await pumpWidgetApp(
        tester,
        testApp(
          const TransactionsScreen(filtro: 'rivedere'),
          overrides: [
            apiClientProvider.overrideWithValue(api),
            transactionsProvider.overrideWith((ref) => Future.value(elenco)),
            categoriesProvider.overrideWith((ref) => Future.value(categorie)),
          ],
        ),
      );
      return api;
    }

    testWidgets('mostra solo gli arrivati non ancora visti', (tester) async {
      await apri(tester);

      expect(find.textContaining('da rivedere'), findsOneWidget);
      expect(find.text('Esselunga'), findsOneWidget);
      expect(find.text('Trenitalia'), findsOneWidget);
      // Già visto, o scritto a mano: non c'è niente da rivedere.
      expect(find.text('Farmacia'), findsNothing);
      expect(find.text('Bar'), findsNothing);
      expect(find.text('Tutti visti'), findsOneWidget);
    });

    testWidgets('«va bene così» lo toglie, e si può annullare', (tester) async {
      final api = await apri(tester);

      await tester.tap(find.byTooltip('Va bene così').first);
      await tester.pumpAndSettle();

      expect(api.visti, hasLength(1));
      expect(find.byTooltip('Va bene così'), findsOneWidget);
      expect(find.text('Segnato come visto'), findsOneWidget);

      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(api.rimessi, api.visti);
    });

    testWidgets('«tutti visti» svuota la revisione', (tester) async {
      final api = await apri(tester);

      await tester.tap(find.text('Tutti visti'));
      await tester.pump();

      expect(api.visti, unorderedEquals(['b1', 'b2']));
      expect(find.text('Tutto rivisto'), findsOneWidget);
    });

    testWidgets('nella lista completa un punto segna quelli da vedere',
        (tester) async {
      await pumpWidgetApp(
        tester,
        testApp(
          const TransactionsScreen(),
          overrides: [
            transactionsProvider.overrideWith((ref) => Future.value(elenco)),
            categoriesProvider.overrideWith((ref) => Future.value(categorie)),
          ],
        ),
      );

      expect(find.byKey(const ValueKey('da-rivedere')), findsNWidgets(2));
      expect(find.byTooltip('Va bene così'), findsNothing);
    });
  });
}
