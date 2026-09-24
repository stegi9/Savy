import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/core/providers/app_providers.dart';
import 'package:savy_frontend/core/providers/bank_provider.dart';
import 'package:savy_frontend/core/services/api_client.dart';
import 'package:savy_frontend/core/services/bank_settings_service.dart';
import 'package:savy_frontend/features/settings/presentation/screens/bank_screen.dart';

import 'helpers/test_app.dart';

class _FakeBankSettings extends BankSettingsNotifier {
  final BankSettings impostazioni;

  _FakeBankSettings(this.impostazioni);

  @override
  Future<BankSettings> build() async => impostazioni;
}

/// Risponde al riallineamento del saldo come il backend.
class _ApiFinta extends ApiClient {
  final Map<String, dynamic> esito;
  final riallineati = <String>[];

  /// Se c'è, la risposta arriva solo quando il test la completa: la banca
  /// può metterci decine di secondi.
  Completer<void>? attesa;

  _ApiFinta(this.esito) : super(baseUrl: 'http://test');

  @override
  Future<Map<String, dynamic>> alignBankBalance(String linkId) async {
    riallineati.add(linkId);
    await attesa?.future;
    return esito;
  }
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

  Future<_ApiFinta> apriCollegata(
      WidgetTester tester, Map<String, dynamic> esito) async {
    final api = _ApiFinta(esito);
    await pumpApp(
      tester,
      const BankScreen(),
      overrides: [
        apiClientProvider.overrideWithValue(api),
        bankSettingsProvider.overrideWith(() => _FakeBankSettings(
              const BankSettings(
                appId: 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee',
                privateKey: '-----BEGIN PRIVATE KEY-----',
              ),
            )),
        bankConnectionsProvider.overrideWith((ref) => Future.value([
              {
                'id': 'c1',
                'aspsp_name': 'UniCredit',
                'expired': false,
                'days_left': 170,
                'accounts': [
                  {'id': 'l1', 'name': 'Conto', 'account_id': 'acc-1'},
                ],
              },
            ])),
      ],
    );
    return api;
  }

  testWidgets('riallinea il saldo e spiega il disponibile della banca',
      (tester) async {
    final api = await apriCollegata(tester, {
      'aligned': true,
      'reason': null,
      'account_name': 'Intesa',
      'booked': 1234.56,
      'available': 1300.0,
      'savy_before': 1200.5,
      'savy_after': 1234.56,
    });

    await tester.tap(find.text('Riallinea il saldo'));
    await tester.pumpAndSettle();

    expect(api.riallineati, ['l1']);
    expect(find.text('Saldo riallineato'), findsOneWidget);
    expect(find.text('Saldo contabile della banca'), findsOneWidget);
    expect(find.textContaining('saldo disponibile'), findsOneWidget);
  });

  testWidgets('quando non può riallineare dice perché', (tester) async {
    await apriCollegata(tester, {
      'aligned': false,
      'reason': 'La banca non ha dato il saldo di questo conto.',
      'account_name': 'Intesa',
      'booked': null,
      'available': null,
      'savy_before': 1200.5,
      'savy_after': 1200.5,
    });

    await tester.tap(find.text('Riallinea il saldo'));
    await tester.pumpAndSettle();

    expect(find.text('Saldo non riallineato'), findsOneWidget);
    expect(find.text('La banca non ha dato il saldo di questo conto.'),
        findsOneWidget);
  });

  testWidgets('mentre la banca risponde si vede che sta leggendo',
      (tester) async {
    final api = await apriCollegata(tester, {
      'aligned': true,
      'reason': null,
      'account_name': 'Intesa',
      'booked': 1234.56,
      'available': null,
      'savy_before': 1200.5,
      'savy_after': 1234.56,
    });
    api.attesa = Completer<void>();

    await tester.tap(find.text('Riallinea il saldo'));
    await tester.pump();

    expect(find.textContaining('Chiedo il saldo alla banca'), findsOneWidget);
    expect(find.text('Riallinea il saldo'), findsNothing);
    // Un secondo tocco non manda un'altra lettura.
    await tester.tap(find.textContaining('Chiedo il saldo alla banca'));
    await tester.pump();
    expect(api.riallineati, ['l1']);

    api.attesa!.complete();
    await tester.pumpAndSettle();

    expect(find.text('Saldo riallineato'), findsOneWidget);
    expect(find.textContaining('Chiedo il saldo alla banca'), findsNothing);
  });
}
