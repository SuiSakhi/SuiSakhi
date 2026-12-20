import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suisakhi/widgets/partner/tailor_offer_acceptance_dialog.dart';

void main() {
  testWidgets('submits an additional amount and note, then closes cleanly', (
    tester,
  ) async {
    Map<String, dynamic>? proposal;
    final now = DateUtils.dateOnly(DateTime.now());

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                proposal = await showDialog<Map<String, dynamic>>(
                  context: context,
                  builder: (_) => TailorOfferAcceptanceDialog(
                    currentEstimate: 600,
                    firstDate: now.add(const Duration(days: 1)),
                    lastDate: now.add(const Duration(days: 366)),
                    initialExpectedReadyAt: now.add(const Duration(days: 14)),
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final amountField = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.labelText == 'Additional Tailor charge (optional)',
    );
    await tester.enterText(amountField, '800');
    await tester.pumpAndSettle();

    final remarksField = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.labelText == 'Reason for additional charge',
    );
    await tester.enterText(remarksField, 'Additional border work');
    await tester.tap(find.text('Send estimate'));
    await tester.pumpAndSettle();

    expect(proposal?['tailorAdditionalAmount'], 800.0);
    expect(proposal?['tailorAdditionalRemarks'], 'Additional border work');
    expect(proposal?['expectedReadyAt'], now.add(const Duration(days: 14)));
    expect(tester.takeException(), isNull);
  });
}
