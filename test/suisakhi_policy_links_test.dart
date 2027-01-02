import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suisakhi/widgets/common/suisakhi_policy_links.dart';

void main() {
  test('Policy Pack v0.6 URLs use the permanent MummasNest routes', () {
    final urls = SuiSakhiPolicyLinks.entries.map((entry) => entry.$2).toList();

    expect(urls, hasLength(8));
    expect(
      urls,
      everyElement(startsWith('https://www.mummasnest.com/suisakhi/')),
    );
    expect(urls.any((url) => url.contains('/preview/')), isFalse);
    expect(urls.any((url) => url.contains('suisakhi.com')), isFalse);
    expect(
      urls,
      containsAll([
        SuiSakhiPolicyLinks.landing,
        SuiSakhiPolicyLinks.legal,
        SuiSakhiPolicyLinks.privacy,
        SuiSakhiPolicyLinks.terms,
        SuiSakhiPolicyLinks.security,
        SuiSakhiPolicyLinks.grievance,
        SuiSakhiPolicyLinks.deletion,
        SuiSakhiPolicyLinks.customerPolicies,
      ]),
    );
  });

  testWidgets('policy links render with version and effective date', (
    tester,
  ) async {
    await tester.pumpWidget(const TestApp());

    expect(find.text('SuiSakhi policies · v0.6'), findsOneWidget);
    expect(find.text('Effective 2 January 2027'), findsOneWidget);
    for (final (label, _) in SuiSakhiPolicyLinks.entries) {
      expect(find.text(label), findsOneWidget);
    }
  });
}

class TestApp extends StatelessWidget {
  const TestApp({super.key});

  @override
  Widget build(BuildContext context) =>
      const MaterialApp(home: Scaffold(body: SuiSakhiPolicyLinks()));
}
