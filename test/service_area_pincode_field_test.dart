import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suisakhi/widgets/partner/service_area_pincode_field.dart';

void main() {
  test('parses explicit PINs and the ANY option', () {
    expect(parseServiceAreaPincodes('411057, 411058; 411057'), [
      '411057',
      '411058',
    ]);
    expect(parseServiceAreaPincodes('[any]'), ['ANY']);
  });

  testWidgets('shows examples and validates the ANY option', (tester) async {
    final controller = TextEditingController();
    final form = GlobalKey<FormState>();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Form(
            key: form,
            child: ServiceAreaPincodeField(
              controller: controller,
              readOnly: false,
              anyDescription: 'Choose ANY for your city.',
              emptyDescription: 'Blank uses your city.',
            ),
          ),
        ),
      ),
    );
    expect(find.text('Example: 411057, 411058, 411059'), findsOneWidget);
    controller.text = '999999';
    expect(form.currentState!.validate(), isFalse);
    controller.text = 'ANY, 411057';
    expect(form.currentState!.validate(), isFalse);
    await tester.tap(find.text('Use ANY'));
    expect(controller.text, 'ANY');
    expect(form.currentState!.validate(), isTrue);
    await tester.pump();
  });
}
