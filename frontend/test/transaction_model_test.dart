import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/features/transactions/data/models/transaction_model.dart';

void main() {
  group('TransactionModel', () {
    test('fromJson should parse valid JSON correctly', () {
      // Arrange
      final json = {
        'id': '123e4567-e89b-12d3-a456-426614174000',
        'merchant': 'Test Store',
        'amount': 50.0,
        'category_id': 'cat-123',
        'category_name': 'Shopping',
        'description': 'Test purchase',
        'date': '2024-01-01',
        'ai_confidence': 0.95,
        'needs_review': false,
        'created_at': '2024-01-01T00:00:00',
      };

      // Act
      final model = TransactionModel.fromJson(json);

      // Assert
      expect(model.id, '123e4567-e89b-12d3-a456-426614174000');
      expect(model.merchant, 'Test Store');
      expect(model.amount, 50.0);
      expect(model.categoryName, 'Shopping');
      expect(model.aiConfidence, 0.95);
      expect(model.needsReview, false);
    });

    test('fromJson should handle null category_name gracefully', () {
      // Arrange
      final json = {
        'id': '123e4567-e89b-12d3-a456-426614174000',
        'merchant': 'Test Store',
        'amount': 50.0,
        'category_name': null,
        'date': '2024-01-01',
        'needs_review': true,
        'created_at': '2024-01-01T00:00:00',
      };

      // Act
      final model = TransactionModel.fromJson(json);

      // Assert - null category_name returns null (safeString helper)
      expect(model.categoryName, isNull);
    });

    test('fromJson should handle null user_id gracefully', () {
      // Arrange
      final json = {
        'id': '123e4567-e89b-12d3-a456-426614174000',
        'merchant': 'Test Store',
        'amount': 50.0,
        'category_name': 'Shopping',
        'user_id': null,
        'date': '2024-01-01',
        'needs_review': false,
        'created_at': '2024-01-01T00:00:00',
      };

      // Act
      final model = TransactionModel.fromJson(json);

      // Assert - null user_id returns default 'unknown-user'
      expect(model.userId, 'unknown-user');
    });

    test('toEntity should convert to Transaction correctly', () {
      // Arrange
      final model = TransactionModel(
        id: '123e4567-e89b-12d3-a456-426614174000',
        userId: 'user-123',
        merchant: 'Test Store',
        amount: 50.0,
        categoryId: 'cat-123',
        categoryName: 'Shopping',
        description: 'Test purchase',
        date: DateTime(2024, 1, 1),
        aiConfidence: 0.95,
        needsReview: false,
        createdAt: DateTime(2024, 1, 1, 0, 0, 0),
      );

      // Act
      final entity = model.toEntity();

      // Assert
      expect(entity.id, '123e4567-e89b-12d3-a456-426614174000');
      expect(entity.merchant, 'Test Store');
      expect(entity.amount, 50.0);
      expect(entity.categoryName, 'Shopping');
      expect(entity.aiConfidence, 0.95);
      expect(entity.needsReview, false);
    });
  });
}

