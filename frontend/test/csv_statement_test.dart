import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/core/utils/csv_statement.dart';

void main() {
  group('CsvStatement.parseAmount', () {
    test('formati italiani e internazionali', () {
      expect(CsvStatement.parseAmount('-1.234,56'), -1234.56);
      expect(CsvStatement.parseAmount('1234.56'), 1234.56);
      expect(CsvStatement.parseAmount('12,50'), 12.5);
      expect(CsvStatement.parseAmount('€ 12,50'), 12.5);
      expect(CsvStatement.parseAmount('1,234.56'), 1234.56);
      expect(CsvStatement.parseAmount('1.234'), 1234);
      expect(CsvStatement.parseAmount('(12,50)'), -12.5);
      expect(CsvStatement.parseAmount('12,50-'), -12.5);
      expect(CsvStatement.parseAmount('+3,00'), 3);
      expect(CsvStatement.parseAmount(''), isNull);
      expect(CsvStatement.parseAmount('abc'), isNull);
    });
  });

  group('CsvStatement.parseDate', () {
    test('iso, italiano, anno a due cifre', () {
      expect(CsvStatement.parseDate('2026-09-13'), DateTime(2026, 9, 13));
      expect(CsvStatement.parseDate('13/09/2026'), DateTime(2026, 9, 13));
      expect(CsvStatement.parseDate('13.09.2026'), DateTime(2026, 9, 13));
      expect(CsvStatement.parseDate('13-09-26'), DateTime(2026, 9, 13));
      expect(
          CsvStatement.parseDate('2026-09-13T10:00:00'), DateTime(2026, 9, 13));
    });

    test('rifiuta date impossibili', () {
      expect(CsvStatement.parseDate('31/02/2026'), isNull);
      expect(CsvStatement.parseDate('13/13/2026'), isNull);
      expect(CsvStatement.parseDate('ieri'), isNull);
    });
  });

  group('CsvStatement.parse', () {
    test('separatore punto e virgola, virgolette, preambolo', () {
      const csv = 'Estratto conto\n'
          'Conto: IT00X\n'
          '\n'
          'Data;Descrizione;Importo\n'
          '13/09/2026;"ESSELUNGA; VIA ROMA";-62,40\n'
          '12/09/2026;STIPENDIO ACME;2.150,00\n';
      final t = CsvStatement.parse(utf8.encode(csv));
      expect(t.delimiter, ';');
      expect(t.headers, ['Data', 'Descrizione', 'Importo']);
      expect(t.rows, hasLength(2));
      expect(t.rows[0][1], 'ESSELUNGA; VIA ROMA');
    });

    test('separatore virgola con BOM', () {
      const csv = '﻿Date,Payee,Amount\n2026-09-13,Netflix,-13.99\n';
      final t = CsvStatement.parse(utf8.encode(csv));
      expect(t.delimiter, ',');
      expect(t.headers.first, 'Date');
      expect(t.rows.single, ['2026-09-13', 'Netflix', '-13.99']);
    });

    test('file in latin1 con accenti', () {
      final csv =
          latin1.encode('Data;Causale;Importo\n01/09/2026;Caffè;-1,20\n');
      final t = CsvStatement.parse(csv);
      expect(t.rows.single[1], 'Caffè');
    });

    test('file vuoto', () {
      expect(CsvStatement.parse([]).isEmpty, isTrue);
    });
  });

  group('CsvStatement.guessMapping', () {
    test('colonna importo unica', () {
      final t = CsvStatement.parse(
          utf8.encode('Data valuta;Causale;Importo\n01/09/2026;x;-1\n'));
      final m = CsvStatement.guessMapping(t)!;
      expect(m.date, 0);
      expect(m.merchant, 1);
      expect(m.amount, 2);
      expect(m.debit, isNull);
    });

    test('dare e avere separati', () {
      final t = CsvStatement.parse(
          utf8.encode('Data;Descrizione;Dare;Avere\n01/09/2026;x;10,00;\n'));
      final m = CsvStatement.guessMapping(t)!;
      expect(m.amount, isNull);
      expect(m.debit, 2);
      expect(m.credit, 3);
    });

    test('intestazioni sconosciute', () {
      final t = CsvStatement.parse(utf8.encode('A;B;C\n1;2;3\n'));
      expect(CsvStatement.guessMapping(t), isNull);
    });
  });

  group('CsvStatement.apply', () {
    test('produce righe con il segno giusto e scarta quelle illeggibili', () {
      final t = CsvStatement.parse(utf8.encode('Data;Descrizione;Dare;Avere\n'
          '01/09/2026;ESSELUNGA;62,40;\n'
          '02/09/2026;STIPENDIO;;2.150,00\n'
          'boh;ROTTA;1;\n'
          '03/09/2026;;1;\n'
          '04/09/2026;ZERO;;\n'));
      final r = CsvStatement.apply(t, CsvStatement.guessMapping(t)!);
      expect(r.righe.map((x) => x.amount), [-62.4, 2150.0]);
      expect(r.righe.first.toJson()['date'], '2026-09-01');
      expect(r.scarti, hasLength(2));
    });

    test('inversione del segno', () {
      final t = CsvStatement.parse(
          utf8.encode('Data;Descrizione;Importo\n01/09/2026;x;62,40\n'));
      final m = CsvStatement.guessMapping(t)!.copyWith(invertSign: true);
      expect(CsvStatement.apply(t, m).righe.single.amount, -62.4);
    });
  });

  test('CsvMapping va e torna da JSON', () {
    const m = CsvMapping(date: 0, merchant: 1, debit: 2, credit: 3);
    final copia = CsvMapping.fromJson(m.toJson());
    expect(copia.debit, 2);
    expect(copia.amount, isNull);
    expect(copia.isComplete, isTrue);
  });
}
