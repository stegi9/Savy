import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Etichetta, icona e colore di un tipo di bolletta.
class BillStyle {
  final String label;
  final IconData icon;
  final Color color;

  const BillStyle(this.label, this.icon, this.color);

  static const Map<String, BillStyle> categorie = {
    'energy': BillStyle('Energia', Icons.bolt_rounded, Color(0xFFAA5F04)),
    'telco':
        BillStyle('Telefonia', Icons.smartphone_rounded, Color(0xFF176DA7)),
    'subscription': BillStyle(
        'Abbonamenti', Icons.subscriptions_outlined, Color(0xFF5556FD)),
    'other': BillStyle('Altro', Icons.receipt_long_outlined, Color(0xFF8E9F0F)),
  };

  static BillStyle of(String? categoria) =>
      categorie[categoria] ?? categorie['other']!;
}

/// Una bolletta con la sua prossima scadenza.
///
/// Il backend conosce solo il giorno del mese: se quel giorno è già passato
/// la prossima scadenza è il mese dopo, e un 31 diventa l'ultimo giorno nei
/// mesi più corti.
class BillDue {
  final Map<String, dynamic> bill;
  final DateTime date;

  /// Giorni da oggi alla scadenza: 0 è oggi.
  final int days;

  const BillDue._(this.bill, this.date, this.days);

  factory BillDue.of(Map<String, dynamic> bill, {DateTime? now}) {
    final adesso = now ?? DateTime.now();
    final giorno = math.max(1, math.min(31, _toInt(bill['due_day'])));
    // In UTC, così il cambio dell'ora legale non accorcia un giorno a 23 ore
    // e non sposta il conteggio.
    final oggi = DateTime.utc(adesso.year, adesso.month, adesso.day);

    DateTime scadenza(int anno, int mese) {
      final ultimo = DateTime.utc(anno, mese + 1, 0).day;
      return DateTime.utc(anno, mese, math.min(giorno, ultimo));
    }

    var data = scadenza(adesso.year, adesso.month);
    if (data.isBefore(oggi)) data = scadenza(adesso.year, adesso.month + 1);
    return BillDue._(bill, data, data.difference(oggi).inDays);
  }

  String get id => bill['id']?.toString() ?? '';

  String get name => bill['name']?.toString() ?? 'Bolletta';

  String? get provider {
    final p = bill['provider']?.toString().trim();
    return (p == null || p.isEmpty) ? null : p;
  }

  String? get category => bill['category']?.toString();

  double get amount => _toDouble(bill['amount']);

  BillStyle get style => BillStyle.of(category);

  /// «Oggi», «Domani», «Tra 5 giorni».
  String get countdown {
    if (days == 0) return 'Oggi';
    if (days == 1) return 'Domani';
    return 'Tra $days giorni';
  }

  static int _toInt(dynamic v) =>
      v is num ? v.toInt() : int.tryParse('$v') ?? 1;

  static double _toDouble(dynamic v) =>
      v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
}
