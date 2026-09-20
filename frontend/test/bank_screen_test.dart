import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/core/providers/bank_provider.dart';
import 'package:savy_frontend/core/services/bank_settings_service.dart';
import 'package:savy_frontend/features/settings/presentation/screens/bank_screen.dart';

import 'helpers/test_app.dart';

class _FakeBankSettings extends BankSettingsNotifier {
  final BankSettings impostazioni;

  _FakeBankSettings(this.impostazioni);

  @override
  Future<BankSettings> build() async => impostazioni;
}

void main() {
  const ritorno = 'https://savy-api.onrender.com/api/v1/bank/callback';

  testWidgets('senza applicazione guida alla configurazione', (tester) async {
    await pumpApp(
      tester,
      const BankScreen(),
      overrides: [
        bankSettingsProvider
            .overrideWith(() => _FakeBankSettings(const BankSettings())),
        bankRedirectUrlProvider.overrideWith((ref) => Future.value(ritorno)),
      ],
    );

    expect(find.text('Collegamento banca'), findsOneWidget);
    // L'indirizzo da incollare nel pannello è visibile e copiabile.
    expect(find.text(ritorno), findsOneWidget);
    expect(find.text('Scegli il file .pem'), findsOneWidget);
    expect(find.text('Verifica e salva'), findsOneWidget);
    // La guida completa è raggiungibile da qui: la schermata ripete solo
    // l'essenziale.
    expect(find.text('Guida completa, con i casi particolari'), findsOneWidget);
  });

  testWidgets('con una banca collegata mostra consenso e abbinamento',
      (tester) async {
    await pumpApp(
      tester,
      const BankScreen(),
      overrides: [
        bankSettingsProvider.overrideWith(() => _FakeBankSettings(
              const BankSettings(
                appId: 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee',
                privateKey: '-----BEGIN PRIVATE KEY-----',
                appName: 'Savy personale',
              ),
            )),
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
                  },
                ],
              },
            ])),
      ],
    );

    expect(find.text('Savy personale'), findsOneWidget);
    expect(find.text('Intesa Sanpaolo'), findsOneWidget);
    expect(find.textContaining('Consenso valido ancora 120 giorni'),
        findsOneWidget);
    expect(find.text('Conto corrente · •••• 3456'), findsOneWidget);
    // Il conto di Savy abbinato è fra le scelte, e c'è l'aggiornamento.
    expect(find.text('Intesa'), findsOneWidget);
    expect(find.text('Non importare'), findsOneWidget);
    expect(find.text('Aggiorna i movimenti ora'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    // La domanda che arriva subito dopo il primo collegamento, accanto al
    // pulsante che si sta per premere una seconda volta.
    expect(
      find.text('Ho due conti da collegare, come faccio?'),
      findsOneWidget,
    );
  });
}
