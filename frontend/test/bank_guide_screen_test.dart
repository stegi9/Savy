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
    expect(
        find.text('Se il conto è in una banca già collegata'), findsOneWidget);
    expect(
      find.text('Un conto cointestato, o di un\'altra persona'),
      findsOneWidget,
    );
    // L'inciampo vero: il secondo conto va collegato prima nel pannello di
    // Enable Banking, con il pulsante che lì si chiama «Link accounts», e
    // solo dopo in Savy. Saltando il pannello la banca non condivide niente.
    expect(
      find.textContaining('premi «Link accounts»'),
      findsWidgets,
    );
    expect(find.textContaining('«Linked accounts»'), findsWidgets);
    expect(find.textContaining('Request unrestriction'), findsOneWidget);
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
