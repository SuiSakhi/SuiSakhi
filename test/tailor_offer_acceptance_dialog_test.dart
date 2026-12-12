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
    await tester.enterText(
      find.byKey(const ValueKey('tailorAdditionalAmount')),
      '800',
    );
    await tester.enterText(
      find.byKey(const ValueKey('tailorAdditionalRemarks')),
      'Additional border work',
    );
    await tester.tap(find.text('Accept offer'));
    await tester.pumpAndSettle();

    expect(proposal?['amount'], 800.0);
    expect(proposal?['remarks'], 'Additional border work');
    expect(proposal?['expectedReadyAt'], now.add(const Duration(days: 14)));
    expect(tester.takeException(), isNull);
  });
}
