import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/presentation/screens/login_screen.dart';
import 'features/auth/presentation/screens/password_reset_screen.dart';
import 'features/auth/presentation/screens/email_verification_screen.dart';
import 'features/dashboard/presentation/screens/dashboard_screen.dart';
import 'features/transactions/presentation/screens/transactions_screen.dart';
import 'features/categories/presentation/screens/categories_screen.dart';
import 'features/bills/presentation/screens/bills_screen.dart';
import 'features/settings/presentation/screens/settings_screen.dart';
import 'features/accounts/presentation/screens/accounts_screen.dart';
import 'features/settings/presentation/screens/ai_settings_screen.dart';
import 'features/reports/presentation/screens/spending_report_screen.dart';
import 'features/chat/presentation/screens/chat_screen.dart';
import 'features/optimization/presentation/screens/optimization_screen.dart';
import 'features/analytics/presentation/screens/deep_dive_screen.dart';
import 'features/onboarding/presentation/screens/onboarding_screen.dart';

import 'core/providers/preferences_provider.dart';
import 'core/providers/auth_provider.dart';

class SavyApp extends ConsumerWidget {
  const SavyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preferencesState = ref.watch(preferencesProvider);
    final router = ref.watch(routerProvider);

    return MaterialApp.router(
      title: 'Savy - Personal Finance Coach',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: preferencesState.themeMode,
      locale: preferencesState.locale,
      routerConfig: router,
    );
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  // Lo stato di autenticazione viene osservato tramite un Listenable passato
  // a GoRouter: la versione precedente creava un GoRouterRefreshStream il cui
  // metodo update() non veniva mai chiamato da nessuno, quindi il router non
  // si è mai accorto di un login o di un logout.
  final notificatore = _AuthListenable(ref);
  ref.onDispose(notificatore.dispose);

  return GoRouter(
    initialLocation: '/dashboard',
    refreshListenable: notificatore,
    // Il redirect è sincrono. Prima era asincrono e rileggeva il secure
    // storage a ogni navigazione: lento, e capace di far sfarfallare le
    // schermate mentre la lettura era in corso.
    redirect: (context, state) {
      final auth = ref.read(authStateProvider);
      final onboardingFatto = ref.read(onboardingCompletedProvider);
      final percorso = state.matchedLocation;

      // L'introduzione viene mostrata una volta sola, prima di tutto il resto.
      if (!onboardingFatto && percorso != '/onboarding') return '/onboarding';
      if (onboardingFatto && percorso == '/onboarding') {
        return auth.isAuthenticated ? '/dashboard' : '/login';
      }

      // Finché non si sa se l'utente è autenticato non si sposta nulla:
      // rimandarlo al login per poi riportarlo indietro è un lampo
      // fastidioso a ogni avvio.
      if (auth.isLoading) return null;

      const pubbliche = {
        '/onboarding',
        '/login',
        '/reset-password',
        '/verify-email'
      };
      final ePubblica = pubbliche.any(percorso.startsWith);

      if (!auth.isAuthenticated && !ePubblica) return '/login';

      if (auth.isAuthenticated &&
          (percorso == '/login' || percorso == '/onboarding')) {
        return '/dashboard';
      }

      return null;
    },
    routes: [
      GoRoute(
        path: '/onboarding',
        builder: (context, state) => const OnboardingScreen(),
      ),
      GoRoute(
        path: '/login',
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: '/reset-password',
        builder: (context, state) {
          final token = state.uri.queryParameters['token'];
          return PasswordResetScreen(token: token);
        },
      ),
      GoRoute(
        path: '/verify-email',
        builder: (context, state) {
          final token = state.uri.queryParameters['token'];
          return EmailVerificationScreen(token: token);
        },
      ),
      GoRoute(
        path: '/',
        redirect: (context, state) => '/dashboard',
      ),
      GoRoute(
        path: '/dashboard',
        builder: (context, state) => const DashboardScreen(),
      ),
      GoRoute(
        path: '/transactions',
        builder: (context, state) => const TransactionsScreen(),
      ),
      GoRoute(
        path: '/categories',
        builder: (context, state) => const CategoriesScreen(),
      ),
      GoRoute(
        path: '/bills',
        builder: (context, state) => const BillsScreen(),
      ),
      GoRoute(
        path: '/settings',
        builder: (context, state) => const SettingsScreen(),
      ),
      GoRoute(
        path: '/accounts',
        builder: (context, state) => const AccountsScreen(),
      ),
      GoRoute(
        path: '/settings/ai',
        builder: (context, state) => const AiSettingsScreen(),
      ),
      GoRoute(
        path: '/reports',
        builder: (context, state) => const SpendingReportScreen(),
      ),
      GoRoute(
        path: '/analytics/deep-dive',
        builder: (context, state) => const DeepDiveScreen(),
      ),
      GoRoute(
        path: '/chat',
        builder: (context, state) => const ChatScreen(),
      ),
      GoRoute(
        path: '/optimization',
        builder: (context, state) => const OptimizationScreen(),
      ),
    ],
  );
});

/// Avvisa GoRouter quando cambia lo stato di autenticazione.
///
/// Si limita a notificare sui cambi che contano: ricostruire il router a ogni
/// aggiornamento dello stato lo farebbe rivalutare anche quando cambia solo
/// il flag di caricamento.
class _AuthListenable extends ChangeNotifier {
  late final ProviderSubscription<AuthState> _iscrizione;
  late final ProviderSubscription<bool> _onboarding;

  _AuthListenable(Ref ref) {
    _onboarding = ref.listen<bool>(
      onboardingCompletedProvider,
      (_, __) => notifyListeners(),
    );
    _iscrizione = ref.listen<AuthState>(
      authStateProvider,
      (precedente, attuale) {
        if (precedente?.isAuthenticated != attuale.isAuthenticated ||
            precedente?.isLoading != attuale.isLoading) {
          notifyListeners();
        }
      },
    );
  }

  @override
  void dispose() {
    _iscrizione.close();
    _onboarding.close();
    super.dispose();
  }
}
