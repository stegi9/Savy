import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/core/theme/app_theme.dart';
import 'package:savy_frontend/core/widgets/savy_widgets.dart';

/// Lo stato d'errore riprova da solo: è quello che copre il risveglio del
/// backend gratuito, che dopo un'ora di inattività impiega fino a un minuto.
void main() {
  Widget app(VoidCallback onRetry) => MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(body: SavyErrorState(onRetry: onRetry)),
      );

  testWidgets('finché aspetta spiega che il server si sta svegliando',
      (tester) async {
    await tester.pumpWidget(app(() {}));
    await tester.pump();

    expect(find.text('Un attimo…'), findsOneWidget);
    expect(find.textContaining('si sta svegliando'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Riprova ora'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('riprova da solo a intervalli', (tester) async {
    var tentativi = 0;
    await tester.pumpWidget(app(() => tentativi++));
    await tester.pump();
    expect(tentativi, 0);

    await tester.pump(const Duration(seconds: 6));
    expect(tentativi, 1);

    await tester.pump(const Duration(seconds: 18));
    expect(tentativi, 4);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('dopo un po\' smette e lascia il pulsante', (tester) async {
    var tentativi = 0;
    await tester.pumpWidget(app(() => tentativi++));
    // Oltre i dodici tentativi non insiste: se il server non risponde in
    // più di un minuto, il problema non è il risveglio.
    await tester.pump(const Duration(minutes: 2));
    await tester.pump();

    expect(tentativi, 12);
    expect(find.text('Qualcosa non va'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tester.tap(find.text('Riprova ora'));
    expect(tentativi, 13);
  });

  testWidgets('con autoRetry falso non parte nessun timer', (tester) async {
    var tentativi = 0;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: SavyErrorState(onRetry: () => tentativi++, autoRetry: false),
      ),
    ));
    await tester.pump(const Duration(minutes: 1));

    expect(tentativi, 0);
    expect(find.text('Qualcosa non va'), findsOneWidget);
  });
}
