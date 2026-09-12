import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/features/accounts/data/models/account_model.dart';

Map<String, dynamic> _conto({
  String id = 'a1',
  String nome = 'Intesa',
  String tipo = 'checking',
  dynamic saldoIniziale = 100.0,
  dynamic saldoCorrente = 250.0,
  String? colore = '#176DA7',
  String? icona = 'account_balance',
  bool archiviato = false,
  int movimenti = 3,
}) =>
    {
      'id': id,
      'name': nome,
      'account_type': tipo,
      'initial_balance': saldoIniziale,
      'current_balance': saldoCorrente,
      'currency': 'EUR',
      'color': colore,
      'icon': icona,
      'position': 0,
      'is_archived': archiviato,
      'transaction_count': movimenti,
    };

void main() {
  group('Account · lettura dal backend', () {
    test('legge tutti i campi', () {
      final c = Account.fromJson(_conto());
      expect(c.id, 'a1');
      expect(c.name, 'Intesa');
      expect(c.initialBalance, 100.0);
      expect(c.currentBalance, 250.0);
      expect(c.transactionCount, 3);
      expect(c.isArchived, isFalse);
    });

    test('accetta gli importi sia come numero sia come stringa', () {
      // Il formato dipende dal database sottostante: un dettaglio di
      // serializzazione non deve far crollare l'app.
      final numerico = Account.fromJson(_conto(saldoCorrente: 42.5));
      final testuale = Account.fromJson(_conto(saldoCorrente: '42.50'));
      expect(numerico.currentBalance, testuale.currentBalance);
    });

    test('sopravvive ai campi mancanti', () {
      final c = Account.fromJson({'id': 'x', 'name': 'Minimo'});
      expect(c.accountType, 'checking');
      expect(c.currentBalance, 0);
      expect(c.currency, 'EUR');
    });

    test('gli importi negativi restano negativi', () {
      final c = Account.fromJson(_conto(saldoCorrente: -85.30));
      expect(c.currentBalance, -85.30);
    });
  });

  group('Account · aspetto', () {
    test('il colore esadecimale diventa un colore opaco', () {
      final c = Account.fromJson(_conto(colore: '#AA5F04'));
      expect(c.displayColor, const Color(0xFFAA5F04));
      expect(c.displayColor.a, 1.0);
    });

    test('un colore assente o malformato non fa crollare nulla', () {
      for (final valore in [null, '', 'non-un-colore', '#ZZZZZZ']) {
        final c = Account.fromJson(_conto(colore: valore));
        expect(c.displayColor.a, 1.0, reason: 'colore di ripiego non valido');
      }
    });

    test('ogni tipo ha la sua icona', () {
      expect(Account.fromJson(_conto(icona: 'credit_card')).displayIcon,
          Icons.credit_card);
      expect(Account.fromJson(_conto(icona: 'payments')).displayIcon,
          Icons.payments_outlined);
      expect(Account.fromJson(_conto(icona: 'savings')).displayIcon,
          Icons.savings_outlined);
      // Un'icona sconosciuta ricade su quella predefinita invece di
      // lasciare uno spazio vuoto.
      expect(Account.fromJson(_conto(icona: 'boh')).displayIcon,
          Icons.account_balance_outlined);
    });

    test('i tipi hanno un nome in italiano', () {
      expect(Account.fromJson(_conto(tipo: 'card')).typeLabel, 'Carta');
      expect(Account.fromJson(_conto(tipo: 'cash')).typeLabel, 'Contanti');
      expect(Account.fromJson(_conto(tipo: 'savings')).typeLabel, 'Risparmio');
    });
  });

  group('Account · regole', () {
    test('un conto con movimenti non si elimina', () {
      expect(Account.fromJson(_conto(movimenti: 5)).canBeDeleted, isFalse);
    });

    test('un conto senza movimenti si elimina', () {
      expect(Account.fromJson(_conto(movimenti: 0)).canBeDeleted, isTrue);
    });
  });

  group('AccountsSummary', () {
    final risposta = {
      'accounts': [
        _conto(id: 'a1', nome: 'Intesa', saldoCorrente: 1000.0),
        _conto(id: 'a2', nome: 'Revolut', saldoCorrente: 250.0),
      ],
      'total_balance': 1250.0,
      'currency': 'EUR',
    };

    test('legge i conti e il totale', () {
      final s = AccountsSummary.fromJson(risposta);
      expect(s.accounts, hasLength(2));
      expect(s.totalBalance, 1250.0);
      expect(s.hasMultiple, isTrue);
    });

    test('trova un conto per identificativo', () {
      final s = AccountsSummary.fromJson(risposta);
      expect(s.byId('a2')?.name, 'Revolut');
      expect(s.byId('inesistente'), isNull);
      // Null significa "tutti i conti": non deve cercare nulla.
      expect(s.byId(null), isNull);
    });

    test('con un conto solo i filtri non servono', () {
      final s = AccountsSummary.fromJson({
        'accounts': [_conto()],
        'total_balance': 250.0,
        'currency': 'EUR',
      });
      expect(s.hasMultiple, isFalse);
    });

    test('una risposta vuota non fa crollare nulla', () {
      final s = AccountsSummary.fromJson({});
      expect(s.accounts, isEmpty);
      expect(s.totalBalance, 0);
    });
  });
}
