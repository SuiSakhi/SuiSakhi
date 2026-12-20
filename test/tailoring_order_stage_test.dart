import 'package:flutter_test/flutter_test.dart';
import 'package:suisakhi/core/tailoring_order_stage.dart';

Map<String, dynamic> order({
  String status = 'pending',
  String assignment = 'finalized',
  String payment = 'advancePaid',
  String measurement = 'completed',
  String inbound = 'receivedAtTailor',
  String outbound = '',
}) => {
  'orderType': 'tailoring',
  'assignmentVersion': 'v1',
  'orderStatus': status,
  'assignmentStatus': assignment,
  'paymentStatus': payment,
  'measurementStatus': measurement,
  'inboundPickupStatus': inbound,
  'outboundHandoverStatus': outbound,
};

void main() {
  test('stitching supersedes the retained pickup milestone', () {
    final waiting = order(
      assignment: 'searching',
      payment: 'unpaid',
      measurement: '',
      inbound: '',
    );
    final stitching = order(status: 'inStitching');
    final orders = [waiting, stitching];
    expect(orders.map(tailoringOrderStage), ['routing', 'stitching']);
    expect(orders.where((o) => tailoringOrderStage(o) == 'collected'), isEmpty);
    expect(
      orders.where((o) => tailoringOrderStage(o) == 'stitching'),
      hasLength(1),
    );
  });

  test('each production transition has one current stage', () {
    final cases = <Map<String, dynamic>, String>{
      order(assignment: 'searching'): 'routing',
      order(assignment: 'offered'): 'offered',
      order(assignment: 'awaiting_customer_decision'): 'accepted',
      order(measurement: 'appointment_scheduled'): 'measurement',
      order(measurement: 'partner_completed'): 'measurement',
      order(inbound: 'assigned'): 'pickup',
      order(inbound: 'collectedFromCustomer'): 'collected',
      order(): 'atTailor',
      order(inbound: '', status: 'atTailor'): 'atTailor',
      order(status: 'inStitching'): 'stitching',
      order(status: 'qcPending'): 'quality',
      order(status: 'qcPassed'): 'qcPassed',
      order(status: 'readyForPickup'): 'payment',
      order(status: 'readyForPickup', payment: 'fullyPaid'): 'ready',
      order(
        status: 'outForDelivery',
        payment: 'fullyPaid',
        outbound: 'in_transit',
      ): 'withPartner',
      order(
        status: 'readyForPickup',
        payment: 'fullyPaid',
        outbound: 'assigned',
      ): 'deliveryAssigned',
      order(assignment: 'unknown'): 'other',
      order(status: 'delivered', outbound: 'delivered'): 'delivered',
      order(status: 'cancelled'): 'cancelled',
    };
    for (final entry in cases.entries) {
      expect(
        tailoringOrderStage(entry.key),
        entry.value,
        reason: entry.key.toString(),
      );
    }
  });
}
