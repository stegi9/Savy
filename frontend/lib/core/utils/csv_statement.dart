import 'dart:convert';

/// Lettura di un estratto conto in CSV.
///
/// Ogni banca esporta un formato diverso: separatore, ordine delle colonne,
/// formato della data, importi con la virgola o con dare/avere separati.
/// Qui si fa il lavoro sporco una volta sola; la mappatura delle colonne la
/// conferma l'utente, e viene ricordata per la prossima volta.

class CsvTable {
  final List<String> headers;
  final List<List<String>> rows;
  final String delimiter;

  const CsvTable({
    required this.headers,
    required this.rows,
    required this.delimiter,
  });

  bool get isEmpty => rows.isEmpty;

  /// Impronta delle intestazioni: la stessa banca produce sempre le
  /// stesse, quindi basta a ritrovare la mappatura salvata.
  String get signature => headers.map((h) => h.trim().toLowerCase()).join('|');
}

/// Colonne scelte dall'utente. [debit]/[credit] servono alle banche che
/// tengono uscite ed entrate in due colonne invece che con il segno.
class CsvMapping {
  final int date;
  final int? amount;
  final int? debit;
  final int? credit;
  final int merchant;
  final int? description;

  /// Se vero, nella colonna importo le uscite sono positive (alcune banche
  /// esportano così): il segno va invertito.
  final bool invertSign;

  const CsvMapping({
    required this.date,
    required this.merchant,
    this.amount,
    this.debit,
    this.credit,
    this.description,
    this.invertSign = false,
  });

  bool get isComplete =>
      date >= 0 && merchant >= 0 && (amount != null || debit != null);

  CsvMapping copyWith({
    int? date,
    int? merchant,
    Object? amount = _keep,
    Object? debit = _keep,
    Object? credit = _keep,
    Object? description = _keep,
    bool? invertSign,
  }) {
    return CsvMapping(
      date: date ?? this.date,
      merchant: merchant ?? this.merchant,
      amount: amount == _keep ? this.amount : amount as int?,
      debit: debit == _keep ? this.debit : debit as int?,
      credit: credit == _keep ? this.credit : credit as int?,
      description:
          description == _keep ? this.description : description as int?,
      invertSign: invertSign ?? this.invertSign,
    );
  }

  static const _keep = Object();

  Map<String, dynamic> toJson() => {
        'date': date,
        'merchant': merchant,
        'amount': amount,
        'debit': debit,
        'credit': credit,
        'description': description,
        'invertSign': invertSign,
      };

  factory CsvMapping.fromJson(Map<String, dynamic> j) => CsvMapping(
        date: j['date'] as int,
        merchant: j['merchant'] as int,
        amount: j['amount'] as int?,
        debit: j['debit'] as int?,
        credit: j['credit'] as int?,
        description: j['description'] as int?,
        invertSign: j['invertSign'] as bool? ?? false,
      );
}

/// Una riga pronta per il backend.
class StatementRow {
  final DateTime date;

  /// Negativo è un'uscita.
  final double amount;
  final String merchant;
  final String? description;

  const StatementRow({
    required this.date,
    required this.amount,
    required this.merchant,
    this.description,
  });

  Map<String, dynamic> toJson() => {
        'date':
            '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
        'amount': amount,
        'merchant': merchant,
        if (description != null) 'description': description,
      };
}

class CsvStatement {
  /// Legge il file. Riconosce da solo il separatore (`;`, `,` o tab) e
  /// salta le righe di preambolo che alcune banche mettono prima
  /// dell'intestazione.
  static CsvTable parse(List<int> bytes) {
    var testo = _decode(bytes);
    if (testo.startsWith('﻿')) testo = testo.substring(1);
    final righe = const LineSplitter()
        .convert(testo)
        .where((l) => l.trim().isNotEmpty)
        .toList(growable: false);
    if (righe.isEmpty) {
      return const CsvTable(headers: [], rows: [], delimiter: ';');
    }

    final delimiter = _rilevaSeparatore(righe.take(20));
    final tabelle = righe.map((l) => _splitLine(l, delimiter)).toList();

    // L'intestazione è la prima riga con almeno tre colonne seguita da
    // righe con lo stesso numero di colonne.
    var inizio = 0;
    for (var i = 0; i < tabelle.length - 1; i++) {
      if (tabelle[i].length >= 3 &&
          tabelle[i + 1].length == tabelle[i].length) {
        inizio = i;
        break;
      }
    }
    final headers = tabelle[inizio].map((h) => h.trim()).toList();
    final rows = tabelle
        .skip(inizio + 1)
        .where((r) =>
            r.length >= headers.length - 1 && r.any((c) => c.trim().isNotEmpty))
        .map((r) => [
              for (var i = 0; i < headers.length; i++)
                i < r.length ? r[i].trim() : ''
            ])
        .toList();
    return CsvTable(headers: headers, rows: rows, delimiter: delimiter);
  }

  static String _decode(List<int> bytes) {
    try {
      return utf8.decode(bytes);
    } on FormatException {
      // Gli export più vecchi sono in Windows-1252: latin1 ne legge le
      // lettere accentate senza far crollare tutto.
      return latin1.decode(bytes);
    }
  }

  static String _rilevaSeparatore(Iterable<String> righe) {
    var migliore = ';';
    var punteggio = -1;
    for (final sep in const [';', ',', '\t']) {
      final conteggi = righe.map((r) => _splitLine(r, sep).length).toList();
      final max = conteggi.fold<int>(0, (a, b) => a > b ? a : b);
      // Un separatore buono produce più di una colonna in quasi tutte le
      // righe, e sempre lo stesso numero.
      final coerenti = conteggi.where((c) => c == max && c > 1).length;
      if (coerenti > punteggio) {
        punteggio = coerenti;
        migliore = sep;
      }
    }
    return migliore;
  }

  /// Divide una riga rispettando le virgolette.
  static List<String> _splitLine(String riga, String sep) {
    final campi = <String>[];
    final buf = StringBuffer();
    var traVirgolette = false;
    for (var i = 0; i < riga.length; i++) {
      final ch = riga[i];
      if (ch == '"') {
        if (traVirgolette && i + 1 < riga.length && riga[i + 1] == '"') {
          buf.write('"');
          i++;
        } else {
          traVirgolette = !traVirgolette;
        }
      } else if (ch == sep && !traVirgolette) {
        campi.add(buf.toString());
        buf.clear();
      } else {
        buf.write(ch);
      }
    }
    campi.add(buf.toString());
    return campi;
  }

  /// Prova a indovinare le colonne dai nomi delle intestazioni.
  static CsvMapping? guessMapping(CsvTable table) {
    int trova(List<String> chiavi) {
      for (var i = 0; i < table.headers.length; i++) {
        final h = table.headers[i].toLowerCase();
        if (chiavi.any(h.contains)) return i;
      }
      return -1;
    }

    final date = trova(['data valuta', 'data contabile', 'data', 'date']);
    final debit = trova(['dare', 'uscite', 'uscita', 'addebit', 'debit']);
    final credit = trova(['avere', 'entrate', 'entrata', 'accredit', 'credit']);
    var amount = trova(['importo', 'amount', 'ammontare']);
    if (amount == debit || amount == credit) amount = -1;
    final merchant = trova([
      'descrizione',
      'causale',
      'beneficiario',
      'esercente',
      'controparte',
      'description',
      'merchant',
      'payee',
      'dettagli',
    ]);
    final description = trova(['note', 'memo', 'dettaglio operazione']);

    if (date < 0 || merchant < 0 || (amount < 0 && debit < 0)) return null;
    return CsvMapping(
      date: date,
      merchant: merchant,
      amount: amount >= 0 ? amount : null,
      debit: amount >= 0 ? null : (debit >= 0 ? debit : null),
      credit: amount >= 0 ? null : (credit >= 0 ? credit : null),
      description:
          description >= 0 && description != merchant ? description : null,
    );
  }

  /// Applica la mappatura. Le righe che non si riescono a leggere finiscono
  /// in [scarti], con il motivo, così l'utente sa cosa non è entrato.
  static ({List<StatementRow> righe, List<String> scarti}) apply(
    CsvTable table,
    CsvMapping m,
  ) {
    final righe = <StatementRow>[];
    final scarti = <String>[];
    for (final r in table.rows) {
      String cella(int? i) => (i == null || i < 0 || i >= r.length) ? '' : r[i];

      final data = parseDate(cella(m.date));
      if (data == null) {
        scarti.add('data non riconosciuta: «${cella(m.date)}»');
        continue;
      }

      double? importo;
      if (m.amount != null) {
        importo = parseAmount(cella(m.amount));
        if (importo != null && m.invertSign) importo = -importo;
      } else {
        final dare = parseAmount(cella(m.debit)) ?? 0;
        final avere = parseAmount(cella(m.credit)) ?? 0;
        // Nelle colonne separate gli importi sono quasi sempre positivi;
        // se una banca mette il segno anche lì, il valore assoluto lo
        // rende innocuo.
        importo = avere.abs() - dare.abs();
      }
      if (importo == null) {
        scarti.add('importo non riconosciuto: «${cella(m.amount)}»');
        continue;
      }
      if (importo == 0) continue;

      final esercente = _pulisci(cella(m.merchant));
      if (esercente.isEmpty) {
        scarti.add('descrizione vuota il ${cella(m.date)}');
        continue;
      }
      final desc = _pulisci(cella(m.description));
      righe.add(StatementRow(
        date: data,
        amount: importo,
        merchant:
            esercente.length > 255 ? esercente.substring(0, 255) : esercente,
        description: desc.isEmpty ? null : desc,
      ));
    }
    return (righe: righe, scarti: scarti);
  }

  static String _pulisci(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

  static final _formati = [
    RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})'), // 2026-09-13
    RegExp(r'^(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{4})'), // 13/09/2026
    RegExp(r'^(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{2})$'), // 13/09/26
  ];

  static DateTime? parseDate(String s) {
    final t = s.trim();
    if (t.isEmpty) return null;
    for (var i = 0; i < _formati.length; i++) {
      final m = _formati[i].firstMatch(t);
      if (m == null) continue;
      int anno, mese, giorno;
      if (i == 0) {
        anno = int.parse(m[1]!);
        mese = int.parse(m[2]!);
        giorno = int.parse(m[3]!);
      } else {
        giorno = int.parse(m[1]!);
        mese = int.parse(m[2]!);
        anno = int.parse(m[3]!);
        if (anno < 100) anno += 2000;
      }
      if (mese < 1 || mese > 12 || giorno < 1 || giorno > 31) return null;
      final d = DateTime(anno, mese, giorno);
      if (d.month != mese) return null; // 31 febbraio
      return d;
    }
    return null;
  }

  /// «-1.234,56», «1234.56», «€ 12,50», «(12,50)», «12,50-».
  static double? parseAmount(String s) {
    var t = s.trim().replaceAll('€', '').replaceAll('EUR', '').trim();
    if (t.isEmpty) return null;
    var negativo = false;
    if (t.startsWith('(') && t.endsWith(')')) {
      negativo = true;
      t = t.substring(1, t.length - 1);
    }
    if (t.endsWith('-')) {
      negativo = true;
      t = t.substring(0, t.length - 1);
    }
    if (t.startsWith('-') || t.startsWith('−')) {
      negativo = true;
      t = t.substring(1);
    } else if (t.startsWith('+')) {
      t = t.substring(1);
    }
    t = t.replaceAll(' ', '');

    final ultimaVirgola = t.lastIndexOf(',');
    final ultimoPunto = t.lastIndexOf('.');
    if (ultimaVirgola >= 0 && ultimoPunto >= 0) {
      // Entrambi: l'ultimo è il separatore dei decimali.
      t = ultimaVirgola > ultimoPunto
          ? t.replaceAll('.', '').replaceAll(',', '.')
          : t.replaceAll(',', '');
    } else if (ultimaVirgola >= 0) {
      t = t.replaceAll(',', '.');
    } else if (ultimoPunto >= 0) {
      // Un punto solo con tre cifre dopo è quasi certamente un migliaio.
      final dopo = t.length - ultimoPunto - 1;
      if (dopo == 3 && t.indexOf('.') == ultimoPunto) t = t.replaceAll('.', '');
    }
    final v = double.tryParse(t);
    if (v == null) return null;
    return negativo ? -v : v;
  }
}
