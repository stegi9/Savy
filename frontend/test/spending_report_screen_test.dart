import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/core/providers/app_providers.dart';
import 'package:savy_frontend/core/utils/formatters.dart';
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
    }
  };

  Widget app(Map<String, dynamic> report) => testApp(
        const SpendingReportScreen(),
        overrides: [
          spendingReportProvider.overrideWith((ref) => Future.value(report)),
          deepDiveAnalyticsProvider
              .overrideWith((ref, periodo) => Future.value(analisi)),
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
    expect(find.text('RISPETTO AL MESE SCORSO'), findsOneWidget);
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
}
