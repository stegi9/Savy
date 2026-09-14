class TransactionModel {
  final String id;
  final String userId;
  final double amount;
  final String description;
  final String? categoryId;
  final String? categoryName;
  final String? categoryIcon;
  final String? categoryColor;
  final String transactionType; // 'expense' or 'income'
  final DateTime transactionDate;
  final DateTime createdAt;
  final bool needsReview;

  /// Conto su cui è registrato. Assente nelle risposte dei backend più vecchi.
  final String? accountId;

  /// Conto di destinazione, solo per i trasferimenti.
  final String? transferAccountId;

  /// Da dove è arrivato: 'bank', 'file' o 'manual'.
  final String? source;

  TransactionModel({
    required this.id,
    required this.userId,
    required this.amount,
    required this.description,
    this.categoryId,
    this.categoryName,
    this.categoryIcon,
    this.categoryColor,
    required this.transactionType,
    required this.transactionDate,
    required this.createdAt,
    this.needsReview = false,
    this.accountId,
    this.transferAccountId,
    this.source,
  });

  factory TransactionModel.fromJson(Map<String, dynamic> json) {
    return TransactionModel(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      amount: _parseDouble(json['amount']),
      description: json['description'] as String? ??
          json['merchant'] as String? ??
          'N/A',
      categoryId: json['category_id'] as String?,
      categoryName:
          json['category_name'] as String? ?? json['category'] as String?,
      categoryIcon: json['category_icon'] as String?,
      categoryColor: json['category_color'] as String?,
      transactionType: json['transaction_type'] as String? ?? 'expense',
      transactionDate: DateTime.parse(
          json['date'] as String? ?? json['transaction_date'] as String),
      createdAt: DateTime.parse(json['created_at'] as String),
      needsReview: json['needs_review'] as bool? ?? false,
      accountId: json['account_id'] as String?,
      transferAccountId: json['transfer_account_id'] as String?,
      source: json['source'] as String?,
    );
  }

  static double _parseDouble(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? 0.0;
    return 0.0;
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'user_id': userId,
      'amount': amount,
      'description': description,
      'category_id': categoryId,
      'transaction_type': transactionType,
      'transaction_date': transactionDate.toIso8601String(),
    };
  }
}
