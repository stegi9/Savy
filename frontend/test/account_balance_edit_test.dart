import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/features/accounts/data/models/account_model.dart';
import 'package:savy_frontend/features/accounts/presentation/screens/accounts_screen.dart';

void main() {
  test('il saldo scritto nel modulo è quello che il conto mostra', () {
    // Il caso segnalato: saldo di partenza 5.802,46, movimenti per
    // -1.847,44, quindi il conto mostrava 3.955,02 anche dopo aver scritto
    // 5.802,46 come saldo attuale.
    const conto = Account(
      id: 'isy',
      name: 'Isybank',
      accountType: 'checking',
      initialBalance: 5802.46,
      currentBalance: 3955.02,
      currency: 'EUR',
    );

    final partenza = saldoDiPartenzaPer(conto, 5802.46);
    expect(partenza, 7649.90);

    // Con quel saldo di partenza, i movimenti portano esattamente alla
    // cifra scritta.
    final mostrato = partenza + (conto.currentBalance - conto.initialBalance);
    expect(mostrato, closeTo(5802.46, 0.001));
  });

  test('senza movimenti saldo attuale e di partenza coincidono', () {
    const conto = Account(
      id: 'c',
      name: 'Contanti',
      accountType: 'cash',
      initialBalance: 100,
      currentBalance: 100,
      currency: 'EUR',
    );
    expect(saldoDiPartenzaPer(conto, 250), 250);
  });
}
