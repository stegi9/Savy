import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/core/utils/periodi.dart';
import 'package:savy_frontend/features/accounts/data/models/account_model.dart';
import 'package:savy_frontend/features/accounts/presentation/screens/accounts_screen.dart';
import 'package:savy_frontend/features/transactions/presentation/widgets/new_transaction_sheet.dart';

void main() {
  group('mesi', () {
    test('si sceglie solo dal mese in cui partono i movimenti', () {
      final mesi = mesiDisponibili(oggi: DateTime(2026, 10, 3));
      expect(mesi, [
        DateTime(2026, 10),
        DateTime(2026, 9),
        DateTime(2026, 8),
      ]);
    });

    test('la fine del mese tiene conto dei mesi corti', () {
      expect(fineMese(DateTime(2026, 2, 10)), DateTime(2026, 2, 28));
      expect(fineMese(DateTime(2026, 12, 31)), DateTime(2026, 12, 31));
    });

    test('il nome porta l\'anno solo se non è quello in corso', () {
      final oggi = DateTime(2026, 9, 15);
      expect(nomeMese(DateTime(2026, 8), oggi: oggi), 'Agosto');
      expect(nomeMese(DateTime(2027, 1), oggi: oggi), 'Gennaio 2027');
    });
  });

  group('anni', () {
    test('si sceglie solo dagli anni in cui ci sono movimenti', () {
      expect(anniDisponibili(oggi: DateTime(2028, 3, 1)), [2028, 2027, 2026]);
      expect(anniDisponibili(oggi: DateTime(2026, 9, 20)), [2026]);
    });

    test('un anno va da gennaio a dicembre', () {
      expect(
          annoIntero(2026), (dal: DateTime(2026), al: DateTime(2026, 12, 31)));
    });
  });

  group('periodi', () {
    test('un mese intero', () {
      expect(etichettaPeriodo(meseIntero(DateTime(2026, 9, 4))),
          '1 – 30 settembre 2026');
    });

    test('a cavallo di due mesi', () {
      expect(
        etichettaPeriodo(
            (dal: DateTime(2026, 8, 28), al: DateTime(2026, 9, 3))),
        '28 agosto – 3 settembre 2026',
      );
    });

    test('un giorno solo', () {
      final giorno = DateTime(2026, 9, 12);
      expect(etichettaPeriodo((dal: giorno, al: giorno)), '12 settembre 2026');
    });

    test('la data per il backend ha gli zeri', () {
      expect(isoGiorno(DateTime(2026, 8, 1)), '2026-08-01');
    });
  });

  test('il tastierino riparte dall\'importo del movimento', () {
    expect(cifrePerImporto(62.4), '62,4');
    expect(cifrePerImporto(62.45), '62,45');
    expect(cifrePerImporto(1200), '1200');
    expect(cifrePerImporto(0.5), '0,5');
  });

  group('investimento', () {
    final investimento = Account.fromJson({
      'id': 'inv',
      'name': 'Broker',
      'account_type': 'investment',
      'initial_balance': 1000,
      'current_balance': 1100,
      'book_balance': 1000,
      'market_value': 1100,
      'market_value_date': '2026-09-10',
      'icon': 'trending_up',
    });

    test('il rendimento è il valore meno il versato', () {
      expect(investimento.isInvestment, isTrue);
      expect(investimento.typeLabel, 'Investimento');
      expect(investimento.gain, 100);
      expect(investimento.gainPercent, closeTo(10, 0.001));
      expect(investimento.marketValueDate, DateTime(2026, 9, 10));
    });

    test('il versato si corregge senza toccare il valore di mercato', () {
      // Scrivere 1.500 € versati deve spostare il saldo di partenza di 500,
      // non ricavarlo dal valore di mercato.
      expect(saldoDiPartenzaPer(investimento, 1500), 1500);
    });

    test('un conto normale non ha rendimento', () {
      const corrente = Account(
        id: 'c',
        name: 'Corrente',
        accountType: 'checking',
        initialBalance: 0,
        currentBalance: 300,
        currency: 'EUR',
      );
      expect(corrente.bookBalance, 300);
      expect(corrente.gain, 0);
      expect(corrente.gainPercent, isNull);
    });
  });
}
