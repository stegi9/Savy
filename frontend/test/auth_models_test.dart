import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/features/auth/data/models/auth_models.dart';
import 'package:savy_frontend/features/auth/domain/entities/auth.dart';

void main() {
  group('AuthTokenModel', () {
    test('fromJson should parse valid JSON correctly', () {
      // Arrange
      final json = {
        'access_token': 'test_token_123',
        'token_type': 'bearer',
        'expires_in': 2592000,
      };

      // Act
      final model = AuthTokenModel.fromJson(json);

      // Assert
      expect(model.accessToken, 'test_token_123');
      expect(model.tokenType, 'bearer');
      expect(model.expiresIn, 2592000);
    });

    test('fromJson should use default token_type if missing', () {
      // Arrange
      final json = {
        'access_token': 'test_token_123',
        'expires_in': 2592000,
      };

      // Act
      final model = AuthTokenModel.fromJson(json);

      // Assert
      expect(model.tokenType, 'bearer');
    });

    test('toEntity should convert to AuthToken correctly', () {
      // Arrange
      final model = AuthTokenModel(
        accessToken: 'test_token_123',
        tokenType: 'bearer',
        expiresIn: 2592000,
      );

      // Act
      final entity = model.toEntity();

      // Assert
      expect(entity, isA<AuthToken>());
      expect(entity.accessToken, 'test_token_123');
      expect(entity.tokenType, 'bearer');
      expect(entity.expiresIn, 2592000);
    });
  });

  group('UserProfileModel', () {
    test('fromJson should parse valid JSON correctly', () {
      // Arrange
      final json = {
        'id': '123e4567-e89b-12d3-a456-426614174000',
        'email': 'test@example.com',
        'full_name': 'Test User',
        'current_balance': 1500.50,
        'currency': 'EUR',
        'created_at': '2024-01-01T00:00:00',
        'updated_at': '2024-01-02T00:00:00',
      };

      // Act
      final model = UserProfileModel.fromJson(json);

      // Assert
      expect(model.id, '123e4567-e89b-12d3-a456-426614174000');
      expect(model.email, 'test@example.com');
      expect(model.fullName, 'Test User');
      expect(model.currentBalance, 1500.50);
      expect(model.currency, 'EUR');
    });

    test('fromJson should use default currency if missing', () {
      // Arrange
      final json = {
        'id': '123e4567-e89b-12d3-a456-426614174000',
        'email': 'test@example.com',
        'full_name': 'Test User',
        'current_balance': 1500.50,
        'created_at': '2024-01-01T00:00:00',
        'updated_at': '2024-01-02T00:00:00',
      };

      // Act
      final model = UserProfileModel.fromJson(json);

      // Assert
      expect(model.currency, 'EUR');
    });

    test('toEntity should convert to UserProfile correctly', () {
      // Arrange
      final model = UserProfileModel(
        id: '123e4567-e89b-12d3-a456-426614174000',
        email: 'test@example.com',
        fullName: 'Test User',
        currentBalance: 1500.50,
        currency: 'EUR',
        createdAt: '2024-01-01T00:00:00',
        updatedAt: '2024-01-02T00:00:00',
      );

      // Act
      final entity = model.toEntity();

      // Assert
      expect(entity, isA<UserProfile>());
      expect(entity.id, '123e4567-e89b-12d3-a456-426614174000');
      expect(entity.email, 'test@example.com');
      expect(entity.fullName, 'Test User');
      expect(entity.currentBalance, 1500.50);
      expect(entity.currency, 'EUR');
      expect(entity.createdAt, isA<DateTime>());
      expect(entity.updatedAt, isA<DateTime>());
    });
  });
}

