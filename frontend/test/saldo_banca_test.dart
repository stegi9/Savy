import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/core/providers/bank_provider.dart';
import 'package:savy_frontend/core/services/bank_settings_service.dart';
import 'package:savy_frontend/core/utils/formatters.dart';
import 'package:savy_frontend/features/accounts/data/models/account_model.dart';
import 'package:savy_frontend/features/accounts/presentation/screens/accounts_screen.dart';
import 'package:savy_frontend/features/settings/presentation/screens/bank_screen.dart';

import 'helpers/test_app.dart';

class _FakeBankSettings extends BankSettingsNotifier {
  @override
  Future<BankSettings> build() async => const BankSettings(
        appId: 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee',
        privateKey: '-----BEGIN PRIVATE KEY-----',
        appName: 'Savy personale',
      );
}

/// Il conto corrente collegato: la banca dice 1.200, i movimenti in Savy
/// 1.137,60 — una spesa da 62,40 registrata due volte.
final contoCollegato = Account.fromJson({
  'id': 'acc-1',
  'name': 'Intesa',
  'account_type': 'checking',
  'initial_balance': 1000,
  'current_balance': 1200,
  'book_balance': 1137.60,
  'bank_balance': 1200,
  'bank_balance_at': '2026-09-21T08:30:00',
  'currency': 'EUR',
  'color': '#176DA7',
  'transaction_count': 12,
});

void main() {
  group('il modello', () {
    test('legge il saldo della banca e ne segue il valore', () {
      expect(contoCollegato.bankBalance, 1200);
      expect(contoCollegato.followsBank, isTrue);
      // L'ora arriva in UTC senza fuso: va letta come tale.
      expect(contoCollegato.bankBalanceAt!.isUtc, isFalse);
      expect(
        contoCollegato.bankBalanceAt!.toUtc(),
        DateTime.utc(2026, 9, 21, 8, 30),
      );
    });

    test('lo scarto è quanto i movimenti si allontanano dalla banca', () {
      expect(contoCollegato.bankGap, closeTo(-62.40, 0.001));
    });

    test('senza saldo della banca non c\'è scarto', () {
      const conto = Account(
        id: 'c',
        name: 'Contanti',
        accountType: 'cash',
        initialBalance: 0,
        currentBalance: 50,
        bookBalance: 80,
        currency: 'EUR',
      );
      expect(conto.followsBank, isFalse);
      expect(conto.bankGap, 0);
    });

    test('un investimento non segue la banca', () {
      final conto = Account.fromJson({
        'id': 'i',
        'name': 'Broker',
        'account_type': 'investment',
        'initial_balance': 0,
        'current_balance': 5000,
        'book_balance': 4000,
        'bank_balance': 10,
        'currency': 'EUR',
      });
      expect(conto.followsBank, isFalse);
      expect(conto.bankGap, 0);
    });
  });

  group('la schermata dei conti', () {
    testWidgets('dice da dove viene il saldo e che c\'è da controllare',
        (tester) async {
      await pumpApp(tester, const AccountsScreen(), conti: [contoCollegato]);

      expect(find.textContaining('saldo dalla banca'), findsOneWidget);
      expect(find.text('Da controllare'), findsOneWidget);
    });

    testWidgets('al posto del campo del saldo spiega lo scarto',
        (tester) async {
      await pumpApp(tester, const AccountsScreen(), conti: [contoCollegato]);

      await tester.tap(find.text('Intesa'));
      await tester.pumpAndSettle();

      expect(find.text('Il saldo arriva dalla banca'), findsOneWidget);
      // Nessun campo da compilare: non cambierebbe il saldo mostrato.
      expect(find.text('Saldo attuale'), findsNothing);
      expect(
        find.textContaining('${Fmt.euro(62.40)} in meno della banca'),
        findsOneWidget,
      );
      expect(find.text('Allinea il saldo di partenza'), findsOneWidget);
    });
  });

  group('la schermata della banca', () {
    Future<void> apri(WidgetTester tester, {required bool usaSaldo}) => pumpApp(
          tester,
          const BankScreen(),
          overrides: [
            bankSettingsProvider.overrideWith(_FakeBankSettings.new),
            bankConnectionsProvider.overrideWith((ref) => Future.value([
                  {
                    'id': 'c1',
                    'aspsp_name': 'Intesa Sanpaolo',
                    'expired': false,
                    'days_left': 120,
                    'last_synced_at': null,
                    'accounts': [
                      {
                        'id': 'l1',
                        'name': 'Conto corrente',
                        'iban': '•••• 3456',
                        'account_id': 'acc-1',
                        'use_balance': usaSaldo,
                      },
                    ],
                  },
                ])),
          ],
        );

    testWidgets('un conto abbinato mostra l\'interruttore del saldo',
        (tester) async {
      await apri(tester, usaSaldo: true);

      expect(find.text('Saldo dalla banca'), findsOneWidget);
      expect(find.textContaining('stesso saldo della banca'), findsOneWidget);
    });

    testWidgets('spento, dice che il saldo è quello dei movimenti',
        (tester) async {
      await apri(tester, usaSaldo: false);

      expect(find.textContaining('somma dei movimenti'), findsOneWidget);
    });
  });
}
