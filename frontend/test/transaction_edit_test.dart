import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/core/providers/app_providers.dart';
import 'package:savy_frontend/core/utils/formatters.dart';
import 'package:savy_frontend/core/utils/periodi.dart';
import 'package:savy_frontend/features/categories/presentation/screens/category_transactions_screen.dart';
import 'package:savy_frontend/features/transactions/data/models/transaction_model.dart';
import 'package:savy_frontend/features/transactions/presentation/screens/transactions_screen.dart';
import 'package:savy_frontend/features/transactions/presentation/widgets/new_transaction_sheet.dart';

import 'helpers/test_app.dart';

void main() {
  final oggi = DateTime.now();
  final meseScorso = DateTime(oggi.year, oggi.month - 1, 1);
  String iso(DateTime d) => d.toIso8601String();

  final categorie = [
    {
      'id': 'cat-1',
      'name': 'Spesa',
      'color': '#068559',
      'icon': 'shopping_cart',
      'category_type': 'expense',
    },
  ];

  Map<String, dynamic> movimento({
    String id = 'tx-1',
    String nome = 'ESSELUNGA',
    double importo = 62.4,
    String tipo = 'expense',
    DateTime? data,
    String? nota,
    String? categoria = 'cat-1',
    String source = 'manual',
  }) =>
      {
        'id': id,
        'user_id': 'u',
        'amount': importo,
        'merchant': nome,
        'description': nota,
        'category_id': categoria,
        'category_name': categoria == null ? null : 'Spesa',
        'transaction_type': tipo,
        'date': iso(data ?? oggi),
        'created_at': iso(oggi),
        'needs_review': categoria == null,
        'account_id': 'acc-1',
        'source': source,
      };

  group('modifica di un movimento', () {
    Widget foglio(Map<String, dynamic> dati, {bool dueConti = false}) =>
        testApp(
          Scaffold(
            body: SingleChildScrollView(
              child: NewTransactionSheet(
                movimento: TransactionModel.fromJson(dati),
              ),
            ),
          ),
          conti: dueConti
              ? const [contoIntesa, contoRevolut]
              : const [contoIntesa],
          overrides: [
            categoriesProvider.overrideWith((ref) => Future.value(categorie)),
          ],
        );

    testWidgets('parte dal movimento com\'è', (tester) async {
      await pumpWidgetApp(
        tester,
        foglio(movimento(nota: 'PAGAMENTO POS', source: 'bank')),
      );

      expect(find.text('Modifica movimento'), findsOneWidget);
      expect(find.text('−62,4 €'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'ESSELUNGA'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'PAGAMENTO POS'), findsOneWidget);
      expect(find.textContaining('Arrivato dalla banca'), findsOneWidget);
      expect(find.text('Elimina movimento'), findsOneWidget);
    });

    testWidgets('una spesa si trasforma in entrata', (tester) async {
      await pumpWidgetApp(tester, foglio(movimento()));

      await tester.tap(find.text('Entrata'));
      await tester.pumpAndSettle();

      expect(find.text('+62,4 €'), findsOneWidget);
      expect(find.text('ENTRATA'), findsOneWidget);
    });

    testWidgets('con più conti diventa un trasferimento', (tester) async {
      await pumpWidgetApp(
        tester,
        foglio(movimento(tipo: 'income', categoria: null), dueConti: true),
      );

      await tester.tap(find.text('Trasferimento'));
      await tester.pumpAndSettle();

      // Le etichette dei campi sono in maiuscolo.
      expect(find.text('CONTO DI DESTINAZIONE'), findsOneWidget);
      expect(find.textContaining('non contano né come spesa'), findsOneWidget);
    });
  });

  testWidgets('toccando un movimento nell\'elenco si apre la modifica',
      (tester) async {
    await pumpApp(
      tester,
      const TransactionsScreen(),
      overrides: [
        transactionsProvider.overrideWith((ref) => Future.value([movimento()])),
        categoriesProvider.overrideWith((ref) => Future.value(categorie)),
      ],
    );

    await tester.tap(find.text('ESSELUNGA'));
    await tester.pumpAndSettle();

    expect(find.text('Modifica movimento'), findsOneWidget);
  });

  testWidgets('l\'elenco dei movimenti si restringe a un mese', (tester) async {
    await pumpApp(
      tester,
      const TransactionsScreen(),
      overrides: [
        transactionsProvider.overrideWith((ref) => Future.value([
              movimento(id: 'a', nome: 'Di questo mese'),
              movimento(id: 'b', nome: 'Del mese scorso', data: meseScorso),
            ])),
        categoriesProvider.overrideWith((ref) => Future.value(categorie)),
      ],
    );

    await tester.tap(find.byTooltip('Scegli il mese'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(
        '${Fmt.capitalize(Fmt.month(meseScorso.month))} ${meseScorso.year}'));
    await tester.pumpAndSettle();

    expect(find.text('Del mese scorso'), findsOneWidget);
    expect(find.text('Di questo mese'), findsNothing);
    expect(find.textContaining(nomeMese(meseScorso).toLowerCase()),
        findsOneWidget);
  });

  group('movimenti di una categoria', () {
    testWidgets('mostra il totale e cambia periodo', (tester) async {
      final richieste = <RicercaCategoria>[];
      await pumpApp(
        tester,
        const CategoryTransactionsScreen(categoryId: 'cat-1'),
        overrides: [
          categoriesProvider.overrideWith((ref) => Future.value(categorie)),
          categoryTransactionsProvider.overrideWith((ref, ricerca) {
            richieste.add(ricerca);
            return Future.value([
              movimento(id: 'a', importo: 20),
              movimento(id: 'b', nome: 'Coop', importo: 30.5),
            ]);
          }),
        ],
      );

      expect(find.text('Spesa'), findsWidgets);
      expect(find.text(Fmt.euro(50.5)), findsOneWidget);
      expect(find.textContaining('2 movimenti'), findsOneWidget);
      expect(richieste.last.dal, inizioMese(oggi));

      await tester.tap(find.text('Mese scorso'));
      await tester.pumpAndSettle();

      final atteso = inizioMese(meseScorso).isBefore(kMovimentiDal)
          ? kMovimentiDal
          : inizioMese(meseScorso);
      expect(richieste.last.dal, atteso);
      expect(richieste.last.al, fineMese(atteso));
    });

    testWidgets('senza movimenti invita ad allargare il periodo',
        (tester) async {
      await pumpApp(
        tester,
        const CategoryTransactionsScreen(categoryId: 'cat-1'),
        overrides: [
          categoriesProvider.overrideWith((ref) => Future.value(categorie)),
          categoryTransactionsProvider
              .overrideWith((ref, ricerca) => Future.value(const [])),
        ],
      );

      expect(find.text('Nessun movimento'), findsOneWidget);
      expect(find.textContaining('periodo più lungo'), findsOneWidget);
    });
  });
}
