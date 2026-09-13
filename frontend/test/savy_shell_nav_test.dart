import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:savy_frontend/core/theme/app_colors.dart';
import 'package:savy_frontend/core/theme/app_theme.dart';
import 'package:savy_frontend/core/widgets/savy_shell.dart';

/// La barra in basso deve evidenziare la sezione in cui ci si trova,
/// anche passando da una scheda all'altra con la barra stessa.
void main() {
  Page<void> scheda(GoRouterState s, Widget w) =>
      NoTransitionPage<void>(key: s.pageKey, child: w);

  testWidgets('la voce evidenziata segue la navigazione', (tester) async {
    final router = GoRouter(
      initialLocation: '/dashboard',
      routes: [
        ShellRoute(
          builder: (context, state, child) =>
              SavyShell(location: state.uri.path, child: child),
          routes: [
            GoRoute(
                path: '/dashboard',
                pageBuilder: (c, s) => scheda(s, const Text('home'))),
            GoRoute(
                path: '/transactions',
                pageBuilder: (c, s) => scheda(s, const Text('movimenti'))),
            GoRoute(
                path: '/reports',
                pageBuilder: (c, s) => scheda(s, const Text('report'))),
            GoRoute(
                path: '/chat',
                pageBuilder: (c, s) => scheda(s, const Text('coach'))),
            GoRoute(
                path: '/settings',
                pageBuilder: (c, s) => scheda(s, const Text('impostazioni'))),
            GoRoute(
                path: '/categories',
                builder: (c, s) => const Text('categorie')),
            GoRoute(path: '/bills', builder: (c, s) => const Text('bollette')),
          ],
        ),
      ],
    );
    await tester.pumpWidget(ProviderScope(
      child:
          MaterialApp.router(theme: AppTheme.lightTheme, routerConfig: router),
    ));
    await tester.pumpAndSettle();

    Color? colore(String voce) =>
        tester.widget<Text>(find.text(voce)).style?.color;

    // La barra è una pillola bassa in fondo, non un pannello: un errore di
    // layout qui l'ha fatta diventare alta quanto lo schermo.
    expect(tester.getSize(find.byType(SavyBottomNav)).height, lessThan(100));
    expect(find.text('home'), findsOneWidget);

    expect(colore('Home'), AppColors.primary);
    expect(colore('Movimenti'), isNot(AppColors.primary));

    await tester.tap(find.text('Movimenti'));
    await tester.pumpAndSettle();
    expect(find.text('movimenti'), findsOneWidget);
    expect(colore('Movimenti'), AppColors.primary);
    expect(colore('Home'), isNot(AppColors.primary));

    await tester.tap(find.text('Impostazioni'));
    await tester.pumpAndSettle();
    expect(find.text('impostazioni'), findsOneWidget);
    expect(colore('Impostazioni'), AppColors.primary);
  });

  testWidgets('le sotto-pagine aperte con push tengono la sezione giusta',
      (tester) async {
    final router = GoRouter(
      initialLocation: '/settings',
      routes: [
        ShellRoute(
          builder: (context, state, child) =>
              SavyShell(location: state.uri.path, child: child),
          routes: [
            GoRoute(
                path: '/dashboard',
                pageBuilder: (c, s) => scheda(s, const Text('home'))),
            GoRoute(
                path: '/transactions',
                pageBuilder: (c, s) => scheda(s, const Text('movimenti'))),
            GoRoute(
                path: '/reports',
                pageBuilder: (c, s) => scheda(s, const Text('report'))),
            GoRoute(
                path: '/chat',
                pageBuilder: (c, s) => scheda(s, const Text('coach'))),
            GoRoute(
                path: '/settings',
                pageBuilder: (c, s) => scheda(s, const Text('impostazioni'))),
            GoRoute(
                path: '/categories',
                builder: (c, s) => const Text('categorie')),
            GoRoute(path: '/bills', builder: (c, s) => const Text('bollette')),
          ],
        ),
      ],
    );
    await tester.pumpWidget(ProviderScope(
      child:
          MaterialApp.router(theme: AppTheme.lightTheme, routerConfig: router),
    ));
    await tester.pumpAndSettle();

    Color? colore(String voce) =>
        tester.widget<Text>(find.text(voce)).style?.color;

    // Categorie è una sotto-pagina delle impostazioni: la voce resta quella.
    router.push('/categories');
    await tester.pumpAndSettle();
    expect(find.text('categorie'), findsOneWidget);
    expect(colore('Impostazioni'), AppColors.primary);

    // Da lì, toccando Home nella barra si cambia sezione.
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
    expect(colore('Home'), AppColors.primary);
    expect(colore('Impostazioni'), isNot(AppColors.primary));

    // Le bollette si aprono dalla home e restano sotto Home.
    router.push('/bills');
    await tester.pumpAndSettle();
    expect(find.text('bollette'), findsOneWidget);
    expect(colore('Home'), AppColors.primary);

    // Una pagina di un'altra sezione aperta con push sposta la voce.
    router.push('/transactions');
    await tester.pumpAndSettle();
    expect(colore('Movimenti'), AppColors.primary);
    expect(colore('Home'), isNot(AppColors.primary));
  });
}
