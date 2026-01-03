import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/features/dashboard/widgets/spending_pie_chart.dart';

void main() {
  group('CategorySpending', () {
    test('should create CategorySpending with correct values', () {
      // Arrange & Act
      final categorySpending = CategorySpending(
        name: 'Spesa',
        totalSpent: 150.0,
        percentage: 30.0,
        color: '#10B981',
      );

      // Assert
      expect(categorySpending.name, 'Spesa');
      expect(categorySpending.totalSpent, 150.0);
      expect(categorySpending.percentage, 30.0);
      expect(categorySpending.color, '#10B981');
    });
  });

  group('SpendingPieChart', () {
    testWidgets('should display "Nessun dato disponibile" when categories are empty',
        (WidgetTester tester) async {
      // Arrange
      const widget = SpendingPieChart(categories: []);

      // Act
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: widget)),
      );

      // Assert
      expect(find.text('Nessun dato disponibile'), findsOneWidget);
    });

    testWidgets('should display chart title when categories exist',
        (WidgetTester tester) async {
      // Arrange
      final categories = [
        CategorySpending(
          name: 'Test',
          totalSpent: 100.0,
          percentage: 100.0,
          color: '#FF0000',
        ),
      ];

      final widget = SpendingPieChart(categories: categories);

      // Act
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: widget)),
      );

      // Assert
      expect(find.text('Distribuzione Spese'), findsOneWidget);
    });
  });
}

