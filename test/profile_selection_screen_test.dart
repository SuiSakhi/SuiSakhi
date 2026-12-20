import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suisakhi/screens/profile/profile_selection_screen.dart';
import 'package:suisakhi/services/workspace_profiles.dart';

void main() {
  testWidgets('selects the configured Admin workspace', (tester) async {
    final profiles = workspaceProfiles(
      activeProfiles: [
        {
          'role': 'customer',
          'profileId': 'customer',
          'displayName': 'Customer',
        },
        {
          'role': 'partner',
          'partnerType': 'tailor',
          'profileId': 'tailor',
          'displayName': 'Tailor Shop',
        },
      ],
      isAdmin: true,
      customerName: 'Customer',
    );
    Map<String, dynamic>? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async {
                selected = await Navigator.of(context)
                    .push<Map<String, dynamic>>(
                      MaterialPageRoute(
                        builder: (_) =>
                            ProfileSelectionScreen(profiles: profiles),
                      ),
                    );
              },
              child: const Text('Open selector'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open selector'));
    await tester.pumpAndSettle();
    expect(find.text('Select Profile'), findsOneWidget);
    expect(find.text('Tailor Shop'), findsOneWidget);
    await tester.tap(find.text('SuiSakhi Admin'));
    await tester.pumpAndSettle();
    expect(selected?['isSyntheticAdminProfile'], isTrue);
  });
}
