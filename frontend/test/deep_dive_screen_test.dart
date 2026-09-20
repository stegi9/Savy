import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/core/providers/app_providers.dart';
import 'package:savy_frontend/core/utils/formatters.dart';
import 'package:savy_frontend/features/analytics/presentation/screens/deep_dive_screen.dart';

import 'helpers/test_app.dart';

void main() {
  final analisi = {
    'data': {
      'total_spent': 500.0,
      'total_income': 2000.0,
      'net_balance': 1500.0,
      'previous_total_spent': 400.0,
      'spending_velocity': 25.0,
      'projected_end_of_month': 900.0,
      'previous_start_date': '2026-08-01T00:00:00',
      'previous_end_date': '2026-08-31T23:59:59',
      'current_cumulative': [
        {
          'date': '2026-09-01',
          'daily_amount': 200.0,
          'cumulative_amount': 200.0
        },
        {
          'date': '2026-09-02',
          'daily_amount': 300.0,
          'cumulative_amount': 500.0
        },
      ],
      'previous_cumulative': [
        {
          'date': '2026-08-01',
          'daily_amount': 400.0,
          'cumulative_amount': 400.0
        },
      ],
      'categories_comparison': [
        {
          'category_id': 'c1',
          'category_name': 'Spesa',
          'color': '#068559',
          'current_amount': 300.0,
          'previous_amount': 200.0,
          'change_percentage': 50.0,
          'is_anomaly': true,
          'trend_data': [],
        },
        {
          'category_id': 'c2',
          'category_name': 'Trasporti',
          'color': '#176DA7',
          'current_amount': 200.0,
          'previous_amount': 200.0,
          'change_percentage': 0.0,
          'is_anomaly': false,
          'trend_data': [],
        },
      ],
      'ai_insights': [
        {
          'insight_type': 'warning',
          'title': 'Spesa aumentata',
          'message':
              'Hai speso 300,00 € (+50,0% rispetto al periodo precedente).',
          'category_id': 'c1',
        },
      ],
    }
  };

  Future<void> apri(WidgetTester tester, {Map<String, dynamic>? dati}) =>
      pumpApp(
        tester,
        const DeepDiveScreen(),
        overrides: [
          deepDiveProvider.overrideWith((ref) => Future.value(dati ?? analisi)),
          categoriesProvider.overrideWith((ref) => Future.value(const [])),
        ],
      );

  testWidgets('mostra i numeri del periodo con lo stile dell\'app',
      (tester) async {
    await apri(tester);

    expect(find.text('Report dettagliato'), findsOneWidget);
    expect(find.text('Uscite'), findsOneWidget);
    expect(find.text('Entrate'), findsOneWidget);
    expect(find.text('Bilancio'), findsOneWidget);
    expect(find.text('Ritmo di spesa'), findsOneWidget);
    // Gli importi sono formattati come nel resto dell'app, non «€500.00».
    expect(find.text(Fmt.euro(500)), findsWidgets);
    expect(find.text(Fmt.euro(1500, signed: true)), findsOneWidget);
    expect(find.text('+25%'), findsOneWidget);
    expect(find.textContaining('€'), findsWidgets);
  });

  testWidgets('il titolo segue il periodo scelto nel report', (tester) async {
    await apri(tester);

    // Il periodo iniziale è il mese in corso, lo stesso del report.
    expect(find.text(Fmt.monthYear(DateTime.now())), findsOneWidget);
    // E i filtri sono quelli condivisi: mese, anno o date.
    expect(find.text('Mese'), findsOneWidget);
    expect(find.text('Anno'), findsOneWidget);
    expect(find.text('Date'), findsOneWidget);
  });

  testWidgets('cambia vista fra distribuzione, andamento e confronto',
      (tester) async {
    await apri(tester);

    expect(find.text('Dove sono andati i soldi'), findsOneWidget);
    expect(find.text('Spesa'), findsOneWidget);

    await tester.tap(find.text('Confronto'));
    await tester.pumpAndSettle();
    expect(find.text('Categoria per categoria'), findsOneWidget);
    expect(find.textContaining('prima: '), findsWidgets);
    expect(find.text('+50%'), findsOneWidget);

    await tester.tap(find.text('Andamento'));
    await tester.pumpAndSettle();
    expect(find.text('Quanto si accumula, giorno per giorno'), findsOneWidget);
    expect(find.text('Questo periodo'), findsOneWidget);
  });

  testWidgets('i rilievi portano ai movimenti della categoria', (tester) async {
    await apri(tester);

    expect(find.text('COSA SALTA ALL\'OCCHIO'), findsOneWidget);
    expect(find.text('Spesa aumentata'), findsOneWidget);

    await tester.tap(find.text('Spesa aumentata'));
    await tester.pumpAndSettle();
    expect(find.text('pagina /categories/:id/movimenti'), findsOneWidget);
  });

  testWidgets('senza uscite lo dice invece di mostrare grafici vuoti',
      (tester) async {
    await apri(tester, dati: {
      'data': {
        'total_spent': 0.0,
        'total_income': 0.0,
        'net_balance': 0.0,
        'previous_total_spent': 0.0,
        'spending_velocity': 0.0,
        'projected_end_of_month': 0.0,
        'previous_start_date': '2026-08-01T00:00:00',
        'previous_end_date': '2026-08-31T23:59:59',
        'current_cumulative': [],
        'previous_cumulative': [],
        'categories_comparison': [],
        'ai_insights': [],
      }
    });

    expect(find.text('Niente da mostrare'), findsOneWidget);
  });
}
