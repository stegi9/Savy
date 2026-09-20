import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/core/providers/app_providers.dart';
import 'package:savy_frontend/core/utils/formatters.dart';
import 'package:savy_frontend/core/widgets/savy_widgets.dart';
import 'package:savy_frontend/features/reports/presentation/screens/spending_report_screen.dart';

import 'helpers/test_app.dart';

void main() {
  final conDati = {
    'data': {
      'total_spent': 500.0,
      'total_income': 2000.0,
      'total_budget': 1000.0,
      'categories': [
        {
          'category_name': 'Spesa',
          'total_spent': 300.0,
          'budget_monthly': 250.0,
          'percentage_of_total': 60.0,
          'color': '#068559',
          'transaction_count': 5,
          'icon': 'shopping_cart',
        },
        {
          'category_name': 'Trasporti',
          'total_spent': 200.0,
          'budget_monthly': 400.0,
          'percentage_of_total': 40.0,
          'color': '#176DA7',
          'transaction_count': 2,
          'icon': 'directions_car',
        },
      ],
    }
  };

  final analisi = {
    'data': {
      'total_spent': 500.0,
      'previous_total_spent': 400.0,
      'projected_end_of_month': 900.0,
      'previous_start_date': '2026-08-01T00:00:00',
      'previous_end_date': '2026-08-31T23:59:59',
    }
  };

  Widget app(Map<String, dynamic> report) => testApp(
        const SpendingReportScreen(),
        overrides: [
          spendingReportProvider.overrideWith((ref) => Future.value(report)),
          deepDiveProvider.overrideWith((ref) => Future.value(analisi)),
          categoriesProvider.overrideWith((ref) => Future.value(const [])),
        ],
      );

  testWidgets('mostra la torta, il budget e il confronto col mese scorso',
      (tester) async {
    await pumpWidgetApp(tester, app(conDati));

    expect(find.text('Report spese'), findsOneWidget);
    expect(find.text('TOTALE'), findsOneWidget);
    expect(find.text(Fmt.euro(500)), findsWidgets);
    // Legenda della torta, elenco per categoria e sezione budget nominano
    // entrambe le categorie.
    expect(find.text('Spesa'), findsNWidgets(3));
    expect(find.text('Trasporti'), findsNWidgets(3));
    expect(find.text('60%'), findsOneWidget);
    expect(find.text('40%'), findsOneWidget);
    expect(find.text('Sforato di ${Fmt.euro(50)}'), findsOneWidget);
    expect(find.text('Restano ${Fmt.euro(200)}'), findsOneWidget);
    expect(find.text('RISPETTO AL PERIODO PRECEDENTE'), findsOneWidget);
    expect(find.text('+25%'), findsOneWidget);
    expect(find.text('NOTA DEL COACH'), findsOneWidget);
    expect(find.textContaining('Spesa ha sforato il budget'), findsOneWidget);
  });

  testWidgets('senza spese mostra lo stato vuoto', (tester) async {
    await pumpWidgetApp(
      tester,
      app({
        'data': {
          'total_spent': 0.0,
          'total_income': 0.0,
          'total_budget': 1000.0,
          'categories': [],
        }
      }),
    );

    expect(find.text('Nessuna spesa registrata'), findsOneWidget);
    expect(find.text('NOTA DEL COACH'), findsNothing);
  });

  testWidgets('con un errore offre di riprovare', (tester) async {
    await pumpApp(
      tester,
      const SpendingReportScreen(),
      overrides: [
        spendingReportProvider
            .overrideWith((ref) => Future<Map<String, dynamic>>.error('x')),
      ],
    );
    expect(find.text('Riprova ora'), findsOneWidget);
    // Smonta la schermata: lo stato d'errore ha un timer che riprova.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('si può guardare un anno intero invece di un mese',
      (tester) async {
    await pumpWidgetApp(tester, app(conDati));

    // Si parte dal mese in corso.
    expect(find.textContaining(Fmt.monthYear(DateTime.now())), findsOneWidget);

    await tester.tap(find.text('Anno'));
    await tester.pumpAndSettle();

    final anno = DateTime.now().year;
    expect(find.textContaining('$anno · '), findsOneWidget);
    // Le pillole ora sono gli anni, non i mesi.
    expect(find.widgetWithText(SavyFilterPill, '$anno'), findsOneWidget);
  });

  testWidgets('il filtro per categoria si apre e si azzera', (tester) async {
    await pumpWidgetApp(tester, app(conDati));

    expect(find.text('Tutte le categorie'), findsOneWidget);

    await tester.tap(find.text('Tutte le categorie'));
    await tester.pumpAndSettle();

    expect(find.text('Quali categorie'), findsOneWidget);
    // I movimenti senza categoria sono una voce come le altre.
    expect(find.text('Senza categoria'), findsOneWidget);

    await tester.tap(find.text('Senza categoria'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Fatto'));
    await tester.pumpAndSettle();

    expect(find.text('1 categoria'), findsOneWidget);

    await tester.tap(find.text('Azzera'));
    await tester.pumpAndSettle();
    expect(find.text('Tutte le categorie'), findsOneWidget);
  });
}
