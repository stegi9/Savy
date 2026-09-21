import 'package:flutter/material.dart';

/// Un conto dell'utente.
class Account {
  final String id;
  final String name;
  final String accountType;
  final double initialBalance;

  /// Quanto vale oggi. Per un investimento con un valore di mercato è quel
  /// valore; per gli altri conti è il saldo dei movimenti.
  final double currentBalance;

  /// Il saldo dei soli movimenti: per un investimento, quanto si è versato.
  final double bookBalance;

  /// Il valore scritto dall'utente per un investimento, e quando.
  final double? marketValue;
  final DateTime? marketValueDate;

  /// Il saldo che la banca ha dichiarato all'ultima lettura, e quando,
  /// per i conti collegati. Quando c'è, [currentBalance] parte da qui.
  final double? bankBalance;
  final DateTime? bankBalanceAt;

  final String currency;
  final String? color;
  final String? icon;
  final int position;
  final bool isArchived;
  final int transactionCount;

  const Account({
    required this.id,
    required this.name,
    required this.accountType,
    required this.initialBalance,
    required this.currentBalance,
    required this.currency,
    double? bookBalance,
    this.marketValue,
    this.marketValueDate,
    this.bankBalance,
    this.bankBalanceAt,
    this.color,
    this.icon,
    this.position = 0,
    this.isArchived = false,
    this.transactionCount = 0,
  }) : bookBalance = bookBalance ?? currentBalance;

  factory Account.fromJson(Map<String, dynamic> json) => Account(
        id: json['id'] as String,
        name: json['name'] as String,
        accountType: json['account_type'] as String? ?? 'checking',
        initialBalance: _toDouble(json['initial_balance']),
        currentBalance: _toDouble(json['current_balance']),
        // Assente nei backend precedenti agli investimenti, dove saldo e
        // movimenti coincidono sempre.
        bookBalance: json['book_balance'] == null
            ? null
            : _toDouble(json['book_balance']),
        marketValue: json['market_value'] == null
            ? null
            : _toDouble(json['market_value']),
        marketValueDate:
            DateTime.tryParse(json['market_value_date'] as String? ?? ''),
        bankBalance: json['bank_balance'] == null
            ? null
            : _toDouble(json['bank_balance']),
        // Il server scrive l'ora in UTC senza dirlo: la si dichiara, così
        // l'ora mostrata è quella del telefono e non due ore indietro.
        bankBalanceAt: _utc(json['bank_balance_at'] as String?),
        currency: json['currency'] as String? ?? 'EUR',
        color: json['color'] as String?,
        icon: json['icon'] as String?,
        position: (json['position'] as num?)?.toInt() ?? 0,
        isArchived: json['is_archived'] as bool? ?? false,
        transactionCount: (json['transaction_count'] as num?)?.toInt() ?? 0,
      );

  static DateTime? _utc(String? testo) {
    if (testo == null || testo.isEmpty) return null;
    final ha = testo.endsWith('Z') || RegExp(r'[+-]\d\d:\d\d$').hasMatch(testo);
    return DateTime.tryParse(ha ? testo : '${testo}Z')?.toLocal();
  }

  /// Il backend può mandare i numeri come stringa o come numero a seconda
  /// del database sottostante: conviene accettarli entrambi invece di
  /// far crollare l'app su un dettaglio di serializzazione.
  static double _toDouble(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0;
  }

  /// Colore del conto, con un ripiego se il backend non ne ha assegnato uno.
  Color get displayColor {
    final hex = color;
    if (hex == null || hex.length != 7) return const Color(0xFF176DA7);
    final valore = int.tryParse(hex.substring(1), radix: 16);
    return valore == null
        ? const Color(0xFF176DA7)
        : Color(0xFF000000 | valore);
  }

  /// Icona corrispondente al tipo di conto.
  IconData get displayIcon {
    switch (icon) {
      case 'credit_card':
        return Icons.credit_card;
      case 'payments':
        return Icons.payments_outlined;
      case 'savings':
        return Icons.savings_outlined;
      case 'trending_up':
        return Icons.trending_up_rounded;
      case 'account_balance_wallet':
        return Icons.account_balance_wallet_outlined;
      default:
        return Icons.account_balance_outlined;
    }
  }

  /// Nome del tipo, come lo legge l'utente.
  String get typeLabel => accountTypeLabels[accountType] ?? 'Conto corrente';

  bool get canBeDeleted => transactionCount == 0;

  bool get isInvestment => accountType == 'investment';

  /// Guadagno o perdita di un investimento: quanto vale meno quanto si è
  /// versato. Zero per gli altri conti.
  double get gain => isInvestment ? currentBalance - bookBalance : 0;

  /// Vero quando il saldo del conto segue quello dichiarato dalla banca.
  bool get followsBank => bankBalance != null && !isInvestment;

  /// Quanto i movimenti registrati in Savy si discostano dal saldo della
  /// banca: negativo se in Savy risulta speso di più. Quasi sempre è un
  /// movimento doppio, o uno che la banca ha e Savy no. Zero per i conti
  /// che non seguono la banca.
  double get bankGap {
    if (!followsBank) return 0;
    final scarto = ((bookBalance - currentBalance) * 100).round() / 100;
    return scarto.abs() < 0.01 ? 0 : scarto;
  }

  /// Il rendimento in percentuale, se c'è una base su cui calcolarlo.
  double? get gainPercent =>
      isInvestment && bookBalance > 0 ? gain / bookBalance * 100 : null;
}

/// Tipi di conto selezionabili, con l'etichetta da mostrare.
const Map<String, String> accountTypeLabels = {
  'checking': 'Conto corrente',
  'card': 'Carta',
  'cash': 'Contanti',
  'savings': 'Risparmio',
  'investment': 'Investimento',
  'other': 'Altro',
};

/// I conti dell'utente più il totale, così come li restituisce il backend.
class AccountsSummary {
  final List<Account> accounts;
  final double totalBalance;
  final String currency;

  const AccountsSummary({
    required this.accounts,
    required this.totalBalance,
    required this.currency,
  });

  factory AccountsSummary.fromJson(Map<String, dynamic> json) =>
      AccountsSummary(
        accounts: (json['accounts'] as List? ?? [])
            .map((e) => Account.fromJson(e as Map<String, dynamic>))
            .toList(growable: false),
        totalBalance: Account._toDouble(json['total_balance']),
        currency: json['currency'] as String? ?? 'EUR',
      );

  static const empty =
      AccountsSummary(accounts: [], totalBalance: 0, currency: 'EUR');

  Account? byId(String? id) {
    if (id == null) return null;
    for (final a in accounts) {
      if (a.id == id) return a;
    }
    return null;
  }

  bool get hasMultiple => accounts.length > 1;
}
