import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/core/providers/app_providers.dart';
import 'package:savy_frontend/core/services/api_client.dart';
import 'package:savy_frontend/features/auth/presentation/screens/login_screen.dart';

import 'helpers/test_app.dart';

/// Client finto: accetta una sola coppia di credenziali.
class MockApiClient extends ApiClient {
  int tentativi = 0;

  MockApiClient() : super(baseUrl: 'http://test');

  @override
  Future<Map<String, dynamic>> login(String email, String password) async {
    tentativi++;
    if (email == 'demo@savy.app' && password == 'password123') {
      return {'access_token': 'fake_token', 'user_id': 'u1'};
    }
    throw Exception('Invalid credentials');
  }
}

void main() {
  late MockApiClient client;

  Widget app() => testApp(
        const LoginScreen(),
        overrides: [apiClientProvider.overrideWithValue(client)],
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
    await tester.enterText(password.first, 'password123');
    await tester.enterText(password.last, 'password124');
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
}
