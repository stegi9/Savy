import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/core/providers/app_providers.dart';
import 'package:savy_frontend/core/services/api_client.dart';
import 'package:savy_frontend/features/auth/presentation/screens/login_screen.dart';

import 'helpers/test_app.dart';

/// Client finto: accetta una sola coppia di credenziali.
class MockApiClient extends ApiClient {
  int tentativi = 0;
  int avviiGoogle = 0;

  MockApiClient() : super(baseUrl: 'http://test');

  @override
  Future<Map<String, dynamic>> login(String email, String password) async {
    tentativi++;
    if (email == 'demo@savy.app' && password == 'password123') {
      return {'access_token': 'fake_token', 'user_id': 'u1'};
    }
    throw Exception('Invalid credentials');
  }

  @override
  Future<Map<String, dynamic>> startGoogleLogin() async {
    avviiGoogle++;
    return {
      'url': 'https://accounts.google.com/o/oauth2/v2/auth?x=1',
      'state': 'stato-1',
      'poll_token': 'segreto-1',
    };
  }

  @override
  Future<Map<String, dynamic>> googleSession({
    required String state,
    required String pollToken,
  }) async =>
      {'status': 'waiting'};
}

void main() {
  late MockApiClient client;

  Widget app({bool conGoogle = false}) => testApp(
        const LoginScreen(),
        overrides: [
          apiClientProvider.overrideWithValue(client),
          googleLoginEnabledProvider.overrideWith((ref) async => conGoogle),
        ],
      );

  setUp(() => client = MockApiClient());

  testWidgets('parte in modalità accesso', (tester) async {
    await pumpWidgetApp(tester, app());

    expect(find.text('Ciao di nuovo'), findsOneWidget);
    expect(find.text('Email'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Password dimenticata?'), findsOneWidget);
    // «Accedi» è sia la voce del selettore sia il pulsante.
    expect(find.text('Accedi'), findsNWidgets(2));
    expect(find.text('Nome'), findsNothing);
  });

  testWidgets('con i campi vuoti non chiama il server', (tester) async {
    await pumpWidgetApp(tester, app());

    await tester.tap(find.widgetWithText(FilledButton, 'Accedi'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Compila tutti i campi'), findsOneWidget);
    expect(client.tentativi, 0);
  });

  testWidgets('con credenziali sbagliate lo dice', (tester) async {
    await pumpWidgetApp(tester, app());

    await tester.enterText(
        find.widgetWithText(TextField, 'nome@esempio.it'), 'x@y.z');
    await tester.enterText(
        find.widgetWithText(TextField, '••••••••'), 'sbagliata');
    await tester.tap(find.widgetWithText(FilledButton, 'Accedi'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(client.tentativi, 1);
    expect(find.text('Email o password errati'), findsOneWidget);
  });

  testWidgets('passa a registrazione e torna indietro', (tester) async {
    await pumpWidgetApp(tester, app());

    await tester.tap(find.text('Registrati').first);
    await tester.pumpAndSettle();

    expect(find.text('Crea il tuo account Savy'), findsOneWidget);
    expect(find.text('Nome'), findsOneWidget);
    expect(find.text('Conferma'), findsOneWidget);
    expect(find.text('Crea account'), findsOneWidget);
    expect(find.text('Password dimenticata?'), findsNothing);

    await tester.tap(find.text('Accedi').last);
    await tester.pumpAndSettle();

    expect(find.text('Ciao di nuovo'), findsOneWidget);
    expect(find.text('Nome'), findsNothing);
  });

  testWidgets('in registrazione le due password devono coincidere',
      (tester) async {
    await pumpWidgetApp(tester, app());
    await tester.tap(find.text('Registrati').first);
    await tester.pumpAndSettle();

    await tester.enterText(
        find.widgetWithText(TextField, 'Nome e cognome'), 'Mario Rossi');
    await tester.enterText(
        find.widgetWithText(TextField, 'nome@esempio.it'), 'm@r.it');
    final password = find.widgetWithText(TextField, '••••••••');
    await tester.enterText(password.first, 'Password123!');
    await tester.enterText(password.last, 'Password124!');
    await tester.tap(find.widgetWithText(FilledButton, 'Crea account'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Le due password non coincidono'), findsOneWidget);
  });

  testWidgets('«Password dimenticata?» porta al recupero', (tester) async {
    await pumpWidgetApp(tester, app());

    await tester.tap(find.text('Password dimenticata?'));
    await tester.pumpAndSettle();

    expect(find.text('pagina /reset-password'), findsOneWidget);
  });

  testWidgets("senza Google configurato il pulsante non c'è", (tester) async {
    await pumpWidgetApp(tester, app());

    expect(find.text('Continua con Google'), findsNothing);
    expect(find.text('oppure'), findsNothing);
  });

  testWidgets("con Google configurato il pulsante apre l'attesa",
      (tester) async {
    await pumpWidgetApp(tester, app(conGoogle: true));

    expect(find.text('Continua con Google'), findsOneWidget);

    await tester.tap(find.text('Continua con Google'));
    // Non pumpAndSettle: il foglio d'attesa ha un giro di controllo ogni
    // tre secondi e una rotella che non si ferma mai, quindi non c'è un
    // momento in cui l'albero è fermo.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(client.avviiGoogle, 1);
    expect(find.text('Accedi con Google'), findsOneWidget);
    expect(find.text('Apri Google'), findsOneWidget);

    // Smonta il foglio: il suo timer sopravviverebbe al test.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('dopo credenziali errate suggerisce Google', (tester) async {
    await pumpWidgetApp(tester, app(conGoogle: true));

    await tester.enterText(
        find.widgetWithText(TextField, 'nome@esempio.it'), 'x@y.z');
    await tester.enterText(
        find.widgetWithText(TextField, '••••••••'), 'sbagliata');
    await tester.tap(find.widgetWithText(FilledButton, 'Accedi'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(
      find.textContaining("Se avevi creato l'account con Google"),
      findsOneWidget,
    );
  });

  testWidgets(
      'in registrazione una password debole dice cosa manca, '
      'senza chiamare il server', (tester) async {
    await pumpWidgetApp(tester, app());
    await tester.tap(find.text('Registrati').first);
    await tester.pumpAndSettle();

    // I requisiti sono scritti prima di sbagliare.
    expect(find.textContaining('almeno 8 caratteri'), findsOneWidget);

    await tester.enterText(
        find.widgetWithText(TextField, 'Nome e cognome'), 'Mario Rossi');
    await tester.enterText(
        find.widgetWithText(TextField, 'nome@esempio.it'), 'm@r.it');
    final password = find.widgetWithText(TextField, '••••••••');
    // Il caso del messaggio generico: otto caratteri, nessuna maiuscola.
    await tester.enterText(password.first, 'ciao1234');
    await tester.enterText(password.last, 'ciao1234');
    await tester.tap(find.widgetWithText(FilledButton, 'Crea account'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(
      find.text('La password deve contenere almeno una lettera maiuscola.'),
      findsOneWidget,
    );
    expect(find.text('Registrazione non riuscita. Riprova.'), findsNothing);
  });
}
