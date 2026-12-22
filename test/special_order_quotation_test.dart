import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suisakhi/widgets/orders/bulk_quotation.dart';

void main() {
  testWidgets(
    'Admin can prepare a quotation with optional fields and a photo',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: BulkQuotationCard(
              ticketId: 'bulk-test-123',
              admin: true,
              closeOnSave: false,
              data: {'requestType': 'bulk_order'},
            ),
          ),
        ),
      );
      await tester.ensureVisible(find.text('Prepare quotation'));
      await tester.tap(find.text('Prepare quotation'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Prepare quotation'),
        ),
        findsOneWidget,
      );
      expect(find.text('Share quotation'), findsOneWidget);
      await tester.ensureVisible(find.text('Capture photo'));
      expect(find.text('Upload photo'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'See attached quote');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Share quotation'), findsNothing);
    },
  );

  testWidgets('Admin can open a rental payment request and validate its link', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: BulkQuotationCard(
              ticketId: 'rental-test-123',
              admin: true,
              closeOnSave: false,
              data: {
                'requestType': 'dress_rental',
                'bulkStage': 'invoiced',
                'bulkInvoice': {'invoiceNumber': 'SS-RENTAL-000001'},
                'bulkQuote': {
                  'dressType': 'Dress',
                  'quantity': 1,
                  'unitPrice': 500,
                  'subtotal': 500,
                  'platformFee': 0,
                  'gstPercent': 5,
                  'gstMode': 'intra_state',
                  'cgst': 12.5,
                  'sgst': 12.5,
                  'total': 525,
                },
              },
            ),
          ),
        ),
      ),
    );
    expect(find.text('Rental request no. rental-test-123'), findsOneWidget);
    await tester.ensureVisible(find.text('Request payment'));
    await tester.tap(find.text('Request payment'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).first,
      'http://example.test/pay',
    );
    await tester.tap(find.text('Send request'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid HTTPS payment link.'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Send request'), findsNothing);
  });

  testWidgets('Customer can see a rental quotation and payment message', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: BulkQuotationCard(
              ticketId: 'rental-test-456',
              data: {
                'requestType': 'dress_rental',
                'bulkStage': 'invoiced',
                'bulkInvoice': {'invoiceNumber': 'SS-RENTAL-000002'},
                'bulkQuote': {
                  'dressType': 'Dress',
                  'quantity': 1,
                  'unitPrice': 500,
                  'subtotal': 500,
                  'platformFee': 0,
                  'gstPercent': 5,
                  'gstMode': 'intra_state',
                  'cgst': 12.5,
                  'sgst': 12.5,
                  'total': 525,
                },
                'specialPaymentMessage': 'Please pay your invoice.',
              },
            ),
          ),
        ),
      ),
    );
    expect(find.text('Tax invoice'), findsOneWidget);
    expect(
      find.text('Payment request · Please pay your invoice.'),
      findsOneWidget,
    );
    expect(find.text('Request payment'), findsNothing);
  });
}
