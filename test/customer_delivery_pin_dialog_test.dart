import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suisakhi/models/dress.dart';
import 'package:suisakhi/services/customer_orders_overview_service.dart';
import 'package:suisakhi/widgets/orders/customer_delivery_pin_dialog.dart';

DressOrder exampleOrder({
  OrderStatus status = OrderStatus.readyForPickup,
  String outbound = 'assigned',
  PaymentStatus payment = PaymentStatus.fullyPaid,
  String? measurementStatus,
}) => DressOrder(
  id: 'order-1',
  orderTrackingId: '411057000004',
  dressType: 'Blouse',
  designTemplateTitle: 'Classic neck',
  tailorName: 'Tailor',
  status: status,
  orderDate: DateTime(2026, 12, 20),
  price: 1000,
  assignmentVersion: 'v1',
  paymentStatus: payment,
  outboundHandoverStatus: outbound,
  measurementStatus: measurementStatus,
);

void main() {
  test('handover alert appears only for paid orders ready for delivery', () {
    final alert = OrderDashboardAlert.fromOrder(
      exampleOrder(measurementStatus: 'appointment_scheduled'),
    );
    expect(alert?.requiresHandoverPin, isTrue);
    expect(
      OrderDashboardAlert.fromOrder(
        exampleOrder(status: OrderStatus.delivered),
      ),
      isNull,
    );
    expect(
      OrderDashboardAlert.fromOrder(
            exampleOrder(outbound: 'awaiting_assignment'),
          )?.requiresHandoverPin ??
          false,
      isFalse,
    );
    expect(
      OrderDashboardAlert.fromOrder(
            exampleOrder(payment: PaymentStatus.advancePaid),
          )?.requiresHandoverPin ??
          false,
      isFalse,
    );
  });

  testWidgets('shows order details and the fetched PIN in the dialog', (
    tester,
  ) async {
    String? requestedOrder;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomerDeliveryPinDialog(
            order: exampleOrder(),
            loadPin: (id) async {
              requestedOrder = id;
              return '1234';
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(requestedOrder, 'order-1');
    expect(find.text('Order no. · 411057000004'), findsOneWidget);
    expect(find.text('Blouse · Classic neck'), findsOneWidget);
    expect(find.text('1234'), findsOneWidget);
  });

  testWidgets('allows retry after a failed PIN request', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomerDeliveryPinDialog(
            order: exampleOrder(),
            loadPin: (_) async {
              if (++attempts == 1) throw StateError('Unavailable');
              return '5678';
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('The delivery PIN could not be loaded.'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('5678'), findsOneWidget);
    expect(attempts, 2);
  });
}
