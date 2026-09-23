import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/core/theme/app_theme.dart';
import 'package:savy_frontend/core/widgets/savy_reorder_sheet.dart';

/// Il foglio con cui si mettono in ordine conti e categorie.
void main() {
  const voci = [
    SavyReorderItem(
        id: 'a', label: 'Conto', icon: Icons.wallet, color: Colors.blue),
    SavyReorderItem(
        id: 'b', label: 'Carta', icon: Icons.credit_card, color: Colors.red),
    SavyReorderItem(
        id: 'c', label: 'Contanti', icon: Icons.money, color: Colors.green),
  ];

  Future<List<String>? Function()> apri(WidgetTester tester) async {
    List<String>? risultato;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => risultato = await showSavyReorderSheet(
                context,
                title: 'Ordina i conti',
                items: voci),
            child: const Text('apri'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('apri'));
    await tester.pumpAndSettle();
    return () => risultato;
  }

  testWidgets('senza spostamenti non si può salvare', (tester) async {
    await apri(tester);
    final salva = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(salva.onPressed, isNull);
  });

  testWidgets('trascinando dalla maniglia restituisce il nuovo ordine',
      (tester) async {
    final risultato = await apri(tester);

    // La prima voce scende sotto l'ultima.
    final maniglia = find.byIcon(Icons.drag_handle_rounded).first;
    final gesto = await tester.startGesture(tester.getCenter(maniglia));
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await gesto.moveBy(const Offset(0, 20));
      await tester.pump();
    }
    await gesto.up();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Salva ordine'));
    await tester.pumpAndSettle();

    expect(risultato(), ['b', 'c', 'a']);
  });
}
