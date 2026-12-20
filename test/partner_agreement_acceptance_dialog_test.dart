import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suisakhi/models/partner_application.dart';
import 'package:suisakhi/models/security_template.dart';
import 'package:suisakhi/widgets/partner/partner_agreement_acceptance_dialog.dart';

SecurityTemplate document(String id, String title) => SecurityTemplate(
  id: id,
  sourcePackId: id,
  title: title,
  category: 'Partner Terms',
  section: 'partner',
  summary: 'Agreement summary',
  body: List.filled(
    70,
    'Agreement section with a long paragraph for review.',
  ).join('\\n\\n'),
  links: const [],
  audiences: const ['partner'],
  partnerCategories: const [],
  displayOrder: 0,
  isPublished: true,
  legalReviewComplete: true,
);

void main() {
  testWidgets(
    'long agreements can be reviewed and submitted on a narrow screen',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final now = DateTime(2026);
      final application = PartnerApplication(
        id: 'application',
        accountId: 'account',
        customerProfileId: 'customer',
        createdByUid: 'uid',
        partnerType: PartnerType.measurementPartner,
        status: PartnerApplicationStatus.draft,
        createdAt: now,
        updatedAt: now,
        contactName: 'Test Signatory',
        businessName: 'Test Business',
      );
      final documents = [
        document('partner_master', 'Partner Terms & Confidentiality'),
        document(
          'partner_safety',
          'Home Visit & Personal Safety — Partner Addendum',
        ),
      ];
      Map<String, dynamic>? result;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await showDialog<Map<String, dynamic>>(
                    context: context,
                    builder: (_) => PartnerAgreementAcceptanceDialog(
                      application: application,
                      documents: documents,
                      joiningSecurityDeposit: 100,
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
      expect(tester.takeException(), isNull);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Accept & submit'),
            )
            .onPressed,
        isNull,
      );

      for (var i = 0; i < documents.length; i++) {
        final view = find.text('View & accept').first;
        await tester.ensureVisible(view);
        await tester.tap(view);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Accept document'),
              )
              .onPressed,
          isNull,
        );
        final consent = find.text('I have read and accept this document.');
        await tester.ensureVisible(consent);
        await tester.tap(consent);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Accept document'));
        await tester.pumpAndSettle();
      }
      final deposit = find.text(
        'I understand and accept the refundable joining deposit terms.',
      );
      await tester.ensureVisible(deposit);
      await tester.tap(deposit);
      final authority = find.text(
        'I confirm I have authority to accept these agreements.',
      );
      await tester.ensureVisible(authority);
      await tester.tap(authority);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Accept & submit'));
      await tester.pumpAndSettle();
      expect(result?['acceptedDocumentIds'], [
        'partner_master',
        'partner_safety',
      ]);
      expect(result?['partnerLegalName'], 'Test Business');
      expect(result?['joiningSecurityDeposit']['accepted'], isTrue);
    },
  );
}
