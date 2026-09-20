import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/core/providers/bank_provider.dart';
import 'package:savy_frontend/features/settings/presentation/screens/bank_guide_screen.dart';

import 'helpers/test_app.dart';

void main() {
  const ritorno = 'https://savy-api.onrender.com/api/v1/bank/callback';

  Future<void> apri(WidgetTester tester,
          {SezioneGuida sezione = SezioneGuida.inizio}) =>
      pumpApp(
        tester,
        BankGuideScreen(sezione: sezione),
        overrides: [
          bankRedirectUrlProvider.overrideWith((ref) => Future.value(ritorno)),
        ],
      );

  testWidgets('spiega il collegamento e mostra l\'indirizzo di ritorno',
      (tester) async {
    await apri(tester);

    expect(find.text('Guida al collegamento'), findsOneWidget);
    expect(find.text('COME FUNZIONA'), findsOneWidget);
    expect(find.text('PRIMA DI COMINCIARE'), findsOneWidget);
    // L'indirizzo da incollare nel pannello si trova anche da qui, senza
    // tornare indietro.
    expect(find.text(ritorno), findsOneWidget);
  });

  testWidgets('risponde alla domanda dei due conti', (tester) async {
    await apri(tester);

    expect(find.text('COLLEGARE DUE CONTI'), findsOneWidget);
    expect(find.text('Due conti nella stessa banca'), findsOneWidget);
    expect(find.text('Due conti in banche diverse'), findsOneWidget);
    expect(
      find.text('Un conto cointestato, o di un\'altra persona'),
      findsOneWidget,
    );
    // Il caso in cui il secondo conto non compare: è l'inciampo vero,
    // perché con l'uso gratuito la banca condivide solo i conti attivati
    // nel pannello.
    expect(
      find.textContaining('Activate by linking accounts'),
      findsWidgets,
    );
  });

  testWidgets('elenca cosa fare quando qualcosa non va', (tester) async {
    await apri(tester, sezione: SezioneGuida.problemi);

    expect(find.text('SE QUALCOSA NON VA'), findsOneWidget);
    expect(find.text('Voglio smettere'), findsOneWidget);

    // Le risposte stanno chiuse finché non si tocca la domanda.
    expect(
        find.textContaining('toglie il consenso a quella banca'), findsNothing);
    await tester.tap(find.text('Voglio smettere'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('toglie il consenso a quella banca'),
      findsOneWidget,
    );
  });
}
