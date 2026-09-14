import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/core/providers/app_providers.dart';
import 'package:savy_frontend/core/utils/formatters.dart';
import 'package:savy_frontend/features/dashboard/presentation/screens/dashboard_screen.dart';

import 'helpers/test_app.dart';

void main() {
  final mese = Fmt.month(DateTime.now().month);

  Map<String, dynamic> dati({
    List bills = const [],
    List categorie = const [],
    double speso = 500,
    bool avvisi = true,
    double budget = 2000,
  }) =>
      {
        'profile': {'full_name': 'Mario Rossi', 'email': 'mario@example.com'},
        'settings': {
          'monthly_budget': budget,
          'budget_notifications': avvisi,
        },
        'bills': bills,
        'report': {
          'data': {
            'total_spent': speso,
            'total_income': 2150.0,
            'categories': categorie,
          }
        },
      };

  Widget app(Map<String, dynamic> d) => testApp(
        const DashboardScreen(),
        overrides: [
          dashboardDataProvider.overrideWith((ref) => Future.value(d)),
        ],
      );

  testWidgets('saluta per nome e mostra patrimonio e spese del mese',
      (tester) async {
    await pumpWidgetApp(tester, app(dati()));

    expect(find.text('Ciao, Mario'), findsOneWidget);
    expect(find.text('PATRIMONIO TOTALE'), findsOneWidget);
    expect(find.text(Fmt.euro(1200.5)), findsWidgets);
    expect(find.text('Spese di $mese'), findsOneWidget);
    expect(find.text(Fmt.euro(500)), findsOneWidget);
    expect(find.text('Nessuna spesa registrata questo mese.'), findsOneWidget);
  });

  testWidgets('le azioni rapide portano al nuovo movimento e al coach',
      (tester) async {
    await pumpWidgetApp(tester, app(dati()));

    expect(find.text('Nuova spesa'), findsOneWidget);
    expect(find.text('Coach AI'), findsOneWidget);
    expect(find.text('Aggiungi\nconto'), findsOneWidget);

    await tester.tap(find.text('Coach AI'));
    await tester.pumpAndSettle();
    expect(find.text('pagina /chat'), findsOneWidget);
  });

  testWidgets('senza bollette la sezione non compare', (tester) async {
    await pumpWidgetApp(tester, app(dati()));
    expect(find.text('Bollette in scadenza'), findsNothing);
  });

  testWidgets('con bollette mostra le prossime scadenze', (tester) async {
    final oggi = DateTime.now();
    await pumpWidgetApp(
      tester,
      app(dati(bills: [
        {
          'id': 'b1',
          'name': 'Enel Energia',
          'amount': 86.4,
          'due_day': oggi.day,
          'category': 'energy',
        },
      ])),
    );

    expect(find.text('Bollette in scadenza'), findsOneWidget);
    expect(find.text('Enel Energia'), findsOneWidget);
    expect(find.text('Energia · oggi'), findsOneWidget);
    expect(find.text('1 entro 7 giorni'), findsOneWidget);
  });

  testWidgets('avvisa quando una categoria sfora il budget', (tester) async {
    await pumpWidgetApp(
      tester,
      app(dati(categorie: [
        {
          'category_name': 'Bollette',
          'total_spent': 268.9,
          'budget_monthly': 250.0,
          'color': '#AA5F04',
        },
        {
          'category_name': 'Spesa',
          'total_spent': 100.0,
          'budget_monthly': 500.0,
          'color': '#068559',
        },
      ])),
    );

    expect(find.text('Un budget sforato'), findsOneWidget);
    expect(find.text('Bollette 108%'), findsOneWidget);
    // Sotto l'80% non fa notizia.
    expect(find.textContaining('Spesa 20%'), findsNothing);
  });

  testWidgets('gli avvisi di budget si possono spegnere', (tester) async {
    await pumpWidgetApp(
      tester,
      app(dati(
        avvisi: false,
        categorie: [
          {
            'category_name': 'Bollette',
            'total_spent': 268.9,
            'budget_monthly': 250.0,
          },
        ],
      )),
    );
    expect(find.text('Un budget sforato'), findsNothing);
  });

  testWidgets('con un errore offre di riprovare', (tester) async {
    await pumpApp(
      tester,
      const DashboardScreen(),
      overrides: [
        dashboardDataProvider
            .overrideWith((ref) => Future<Map<String, dynamic>>.error('x')),
      ],
    );
    expect(find.text('Riprova ora'), findsOneWidget);
    // Smonta la schermata: lo stato d'errore ha un timer che riprova.
    await tester.pumpWidget(const SizedBox());
  });
}
