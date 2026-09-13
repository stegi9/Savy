import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/core/utils/bill_schedule.dart';
import 'package:savy_frontend/core/utils/formatters.dart';

void main() {
  group('Fmt.euro', () {
    test('formatta in italiano con il segno meno tipografico', () {
      expect(Fmt.euro(1234.5), '1.234,50 €');
      expect(Fmt.euro(-248.75), '−248,75 €');
    });

    test('aggiunge il più solo su richiesta', () {
      expect(Fmt.euro(12, signed: true), '+12,00 €');
      expect(Fmt.euro(0, signed: true), '0,00 €');
    });

    test('arrotonda senza decimali su richiesta', () {
      expect(Fmt.euro(1960.4, round: true), '1.960 €');
    });
  });

  group('Fmt.parseAmount', () {
    test('accetta virgola e punto come separatore decimale', () {
      expect(Fmt.parseAmount('62,40'), 62.40);
      expect(Fmt.parseAmount('62.40'), 62.40);
      expect(Fmt.parseAmount('1.234,56 €'), 1234.56);
    });

    test('restituisce null per testo vuoto o non numerico', () {
      expect(Fmt.parseAmount(''), isNull);
      expect(Fmt.parseAmount('abc'), isNull);
    });
  });

  group('Fmt date', () {
    final oggi = DateTime(2026, 9, 13);

    test('intestazione di gruppo per oggi, ieri e altri giorni', () {
      expect(Fmt.dayHeader(oggi, now: oggi), 'Oggi · 13 settembre');
      expect(Fmt.dayHeader(DateTime(2026, 9, 12), now: oggi),
          'Ieri · 12 settembre');
      expect(Fmt.dayHeader(DateTime(2026, 9, 9), now: oggi), '9 settembre');
      expect(
          Fmt.dayHeader(DateTime(2025, 12, 24), now: oggi), '24 dicembre 2025');
    });

    test('data lunga con giorno della settimana', () {
      expect(Fmt.longDate(oggi), 'Domenica 13 settembre');
    });
  });

  group('Fmt colori e iniziali', () {
    test('converte esadecimale e colore nei due versi', () {
      expect(Fmt.hexColor('#176DA7'), const Color(0xFF176DA7));
      expect(Fmt.hex(const Color(0xFF176DA7)), '#176DA7');
      expect(Fmt.hexColor('rosso', fallback: Colors.black), Colors.black);
    });

    test('iniziali dal nome', () {
      expect(Fmt.initials('Intesa Sanpaolo'), 'IS');
      expect(Fmt.initials('Revolut'), 'R');
      expect(Fmt.initials('  '), '?');
    });
  });

  group('BillDue', () {
    final oggi = DateTime(2026, 9, 13);

    test('scadenza nel mese corrente se non è ancora passata', () {
      final b = BillDue.of({'due_day': 15, 'amount': 86.4}, now: oggi);
      expect(b.date.day, 15);
      expect(b.date.month, 9);
      expect(b.days, 2);
      expect(b.countdown, 'Tra 2 giorni');
    });

    test('passa al mese successivo se il giorno è già trascorso', () {
      final b = BillDue.of({'due_day': 5, 'amount': 10}, now: oggi);
      expect(b.date.month, 10);
      expect(b.days, 22);
    });

    test('oggi conta come oggi, non come mese prossimo', () {
      final b = BillDue.of({'due_day': 13, 'amount': 10}, now: oggi);
      expect(b.days, 0);
      expect(b.countdown, 'Oggi');
    });

    test('il 31 si accorcia nei mesi più brevi', () {
      final b =
          BillDue.of({'due_day': 31, 'amount': 10}, now: DateTime(2026, 9, 1));
      expect(b.date, DateTime.utc(2026, 9, 30));
    });

    test('importi come stringa vengono accettati', () {
      expect(BillDue.of({'due_day': '20', 'amount': '41.90'}, now: oggi).amount,
          41.90);
    });
  });
}
