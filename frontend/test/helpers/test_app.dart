import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:savy_frontend/core/providers/preferences_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:savy_frontend/core/theme/app_theme.dart';
import 'package:savy_frontend/features/accounts/data/models/account_model.dart';
import 'package:savy_frontend/features/accounts/presentation/providers/accounts_provider.dart';

/// Conti finti per i test delle schermate: nessuna chiamata di rete.
class FakeAccounts extends AccountsNotifier {
  final List<Account> conti;

  FakeAccounts(this.conti);

  @override
  Future<AccountsSummary> build() async => AccountsSummary(
        accounts: conti,
        totalBalance: conti.fold(0, (s, c) => s + c.currentBalance),
        currency: 'EUR',
      );
}

const contoIntesa = Account(
  id: 'acc-1',
  name: 'Intesa',
  accountType: 'checking',
  initialBalance: 1000,
  currentBalance: 1200.5,
  currency: 'EUR',
  color: '#176DA7',
);

const contoRevolut = Account(
  id: 'acc-2',
  name: 'Revolut',
  accountType: 'card',
  initialBalance: 0,
  currentBalance: 250,
  currency: 'EUR',
  color: '#5556FD',
);

/// Monta una schermata dentro l'app vera: tema, router e provider.
///
/// Il router serve perché le schermate usano `context.go`/`context.push`
/// e la barra di navigazione: senza, il primo tocco farebbe crollare il
/// test invece di dire cosa non va.
Widget testApp(
  Widget schermata, {
  List<Override> overrides = const [],
  List<Account> conti = const [contoIntesa],
}) {
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, __) => schermata),
      for (final p in const [
        '/dashboard',
        '/transactions',
        '/transactions/import',
        '/reports',
        '/chat',
        '/settings',
        '/categories',
        '/categories/new',
        '/categories/:id/movimenti',
        '/bills',
        '/accounts',
        '/analytics/deep-dive',
        '/settings/ai',
        '/settings/bank',
        '/settings/bank/guida',
        '/settings/rules',
        '/reset-password',
      ])
        GoRoute(path: p, builder: (_, __) => Text('pagina $p')),
    ],
  );
  return ProviderScope(
    overrides: [
      accountsProvider.overrideWith(() => FakeAccounts(conti)),
      // Letto solo al primo uso, quando pumpWidgetApp lo ha già preparato.
      sharedPreferencesProvider.overrideWith((ref) => _prefs!),
      ...overrides,
    ],
    child: MaterialApp.router(
      theme: AppTheme.lightTheme,
      routerConfig: router,
    ),
  );
}

/// Le schermate sono liste: con la finestra predefinita dei test (800×600)
/// quello che sta sotto la piega non viene nemmeno costruito. Si usa la
/// forma di un telefono, ma alto, così ogni sezione è presente.
SharedPreferences? _prefs;

Future<void> pumpWidgetApp(WidgetTester tester, Widget app) async {
  SharedPreferences.setMockInitialValues({});
  _prefs = await SharedPreferences.getInstance();
  tester.view.physicalSize = const Size(430, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(app);
  await tester.pumpAndSettle();
}

Future<void> pumpApp(
  WidgetTester tester,
  Widget schermata, {
  List<Override> overrides = const [],
  List<Account> conti = const [contoIntesa],
}) =>
    pumpWidgetApp(
        tester, testApp(schermata, overrides: overrides, conti: conti));
