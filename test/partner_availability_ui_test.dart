import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suisakhi/models/partner_workspace_module.dart';
import 'package:suisakhi/widgets/partner/partner_availability_card.dart';
import 'package:suisakhi/widgets/partner_workspace/partner_workspace_menu_tile.dart';

void main() {
  testWidgets('partner menu tiles paint ink on a Material', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PartnerWorkspaceMenuTile(
            module: const PartnerWorkspaceModule(
              code: 'test',
              label: 'Availability',
              subtitle: 'Manage hours',
              icon: Icons.schedule,
              section: 'work',
              state: PartnerWorkspaceModuleState.available,
            ),
            onTap: () => tapped = true,
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Availability'));
    expect(tapped, isTrue);
  });

  testWidgets('availability switch and hours dialog remain usable', (
    tester,
  ) async {
    bool? changed;
    List<AvailabilitySlot>? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => PartnerAvailabilityCard(
              title: 'Partner availability',
              available: false,
              loaded: true,
              saving: false,
              enabled: true,
              slots: const [],
              onAvailabilityChanged: (value) => changed = value,
              onEditHours: () async {
                saved = await showPartnerAvailabilityHoursDialog(
                  context,
                  title: 'Working hours',
                  initialSlots: const [],
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(Switch));
    expect(changed, isTrue);
    await tester.tap(find.text('Hours'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save hours'));
    await tester.pumpAndSettle();
    expect(saved, isNotEmpty);
    expect(saved!.first, containsPair('day', 'monday'));
    expect(tester.takeException(), isNull);
  });
}
