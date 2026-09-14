import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// Formattazione di importi, date e colori come li legge un utente italiano.
///
/// Le date sono costruite a mano invece che con DateFormat('…', 'it'):
/// quest'ultimo richiede di caricare i dati della lingua in modo asincrono
/// all'avvio, e dimenticarlo fa crollare la schermata.
class Fmt {
  static final NumberFormat _euro =
      NumberFormat.currency(locale: 'it_IT', symbol: '€', decimalDigits: 2);

  static final NumberFormat _euroTondi =
      NumberFormat.currency(locale: 'it_IT', symbol: '€', decimalDigits: 0);

  /// «1.234,56 €». Il segno meno è quello tipografico, più leggibile del
  /// trattino accanto alle cifre.
  /// Quando è vero gli importi escono mascherati: lo imposta il provider
  /// della privacy, e le schermate con cifre lo osservano.
  static bool hideAmounts = false;

  /// Con [mask] falso l'importo si vede anche in modalità privacy: serve
  /// dove lo si sta scrivendo.
  static String euro(double value,
      {bool signed = false, bool round = false, bool mask = true}) {
    if (hideAmounts && mask) return '•••• €';
    final formatter = round ? _euroTondi : _euro;
    final testo = formatter.format(value.abs()).replaceAll(' ', ' ');
    if (value < 0) return '−$testo';
    if (signed && value > 0) return '+$testo';
    return testo;
  }

  /// Interpreta un importo scritto dall'utente: accetta sia la virgola sia
  /// il punto come separatore dei decimali.
  static double? parseAmount(String text) {
    var t = text.trim().replaceAll('€', '').replaceAll(' ', '');
    if (t.isEmpty) return null;
    if (t.contains(',')) t = t.replaceAll('.', '').replaceAll(',', '.');
    return double.tryParse(t);
  }

  static const List<String> mesi = [
    'gennaio',
    'febbraio',
    'marzo',
    'aprile',
    'maggio',
    'giugno',
    'luglio',
    'agosto',
    'settembre',
    'ottobre',
    'novembre',
    'dicembre',
  ];

  static const List<String> giorni = [
    'lunedì',
    'martedì',
    'mercoledì',
    'giovedì',
    'venerdì',
    'sabato',
    'domenica',
  ];

  static String month(int m) => mesi[(m - 1) % 12];

  static String monthShort(int m) => month(m).substring(0, 3);

  /// «13 settembre».
  static String dayMonth(DateTime d) => '${d.day} ${month(d.month)}';

  /// «Martedì 13 settembre».
  static String longDate(DateTime d) =>
      capitalize('${giorni[d.weekday - 1]} ${dayMonth(d)}');

  /// «Settembre 2026».
  static String monthYear(DateTime d) =>
      capitalize('${month(d.month)} ${d.year}');

  /// Intestazione di un gruppo di movimenti: «Oggi · 13 settembre».
  static String dayHeader(DateTime d, {DateTime? now}) {
    final oggi = _soloGiorno(now ?? DateTime.now());
    final giorno = _soloGiorno(d);
    final diff = oggi.difference(giorno).inDays;
    final base = giorno.year == oggi.year
        ? dayMonth(giorno)
        : '${dayMonth(giorno)} ${giorno.year}';
    if (diff == 0) return 'Oggi · $base';
    if (diff == 1) return 'Ieri · $base';
    return base;
  }

  static DateTime _soloGiorno(DateTime d) => DateTime(d.year, d.month, d.day);

  static String capitalize(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  /// Iniziali per le tessere dei conti: «Intesa Sanpaolo» → «IS».
  static String initials(String name) {
    final parole = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList(growable: false);
    if (parole.isEmpty) return '?';
    if (parole.length == 1) return parole.first[0].toUpperCase();
    return (parole[0][0] + parole[1][0]).toUpperCase();
  }

  /// Colore da «#RRGGBB», con un ripiego se la stringa non è valida.
  static Color hexColor(String? hex,
      {Color fallback = const Color(0xFF8E8E93)}) {
    if (hex == null) return fallback;
    final codice = hex.replaceAll('#', '');
    if (codice.length != 6) return fallback;
    final valore = int.tryParse(codice, radix: 16);
    return valore == null ? fallback : Color(0xFF000000 | valore);
  }

  /// «#RRGGBB» da un colore opaco.
  static String hex(Color color) =>
      '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
}
