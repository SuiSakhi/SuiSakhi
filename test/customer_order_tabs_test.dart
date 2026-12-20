import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suisakhi/widgets/orders/customer_order_tabs.dart';

void main() {
  for (final width in [320.0, 800.0]) {
    testWidgets(
      'order tabs show full labels and remain selectable at ${width}px',
      (tester) async {
        String selected = 'active';
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: width - 32,
                  child: StatefulBuilder(
                    builder: (context, setState) => CustomerOrderTabs(
                      selected: selected,
                      active: 0,
                      completed: 12,
                      drafts: 0,
                      alerts: 0,
                      onSelect: (value) => setState(() => selected = value),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        for (final label in ['Active', 'Completed', 'Drafts', 'Alerts']) {
          expect(find.text(label), findsOneWidget);
        }
        await tester.tap(find.text('Completed'));
        await tester.pumpAndSettle();
        expect(selected, 'completed');
        expect(tester.takeException(), isNull);
      },
    );
  }
}
