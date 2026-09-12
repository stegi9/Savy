import 'package:flutter/material.dart';

/// Un conto dell'utente.
class Account {
  final String id;
  final String name;
  final String accountType;
  final double initialBalance;
  final double currentBalance;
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
    this.color,
    this.icon,
    this.position = 0,
    this.isArchived = false,
    this.transactionCount = 0,
  });

  factory Account.fromJson(Map<String, dynamic> json) => Account(
        id: json['id'] as String,
        name: json['name'] as String,
        accountType: json['account_type'] as String? ?? 'checking',
        initialBalance: _toDouble(json['initial_balance']),
        currentBalance: _toDouble(json['current_balance']),
        currency: json['currency'] as String? ?? 'EUR',
        color: json['color'] as String?,
        icon: json['icon'] as String?,
        position: (json['position'] as num?)?.toInt() ?? 0,
        isArchived: json['is_archived'] as bool? ?? false,
        transactionCount: (json['transaction_count'] as num?)?.toInt() ?? 0,
      );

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
      case 'account_balance_wallet':
        return Icons.account_balance_wallet_outlined;
      default:
        return Icons.account_balance_outlined;
    }
  }

  /// Nome del tipo, come lo legge l'utente.
  String get typeLabel {
    switch (accountType) {
      case 'card':
        return 'Carta';
      case 'cash':
        return 'Contanti';
      case 'savings':
        return 'Risparmio';
      case 'other':
        return 'Altro';
      default:
        return 'Conto corrente';
    }
  }

  bool get canBeDeleted => transactionCount == 0;
}

/// Tipi di conto selezionabili, con l'etichetta da mostrare.
const Map<String, String> accountTypeLabels = {
  'checking': 'Conto corrente',
  'card': 'Carta',
  'cash': 'Contanti',
  'savings': 'Risparmio',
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
