/// The current operational stage of a tailoring order. Each order has at most
/// one stage. Pickup fields remain on the order as historical milestones.
String tailoringOrderStage(Map<String, dynamic> order) {
  String field(String key) => (order[key] ?? '').toString();
  final status = field('orderStatus');
  final assignment = field('assignmentStatus');
  final payment = field('paymentStatus');
  final inbound = field('inboundPickupStatus');
  final outbound = field('outboundHandoverStatus');
  final measurement = field('measurementStatus');

  if (status == 'cancelled' || assignment == 'cancelled') return 'cancelled';
  if (outbound == 'delivered' ||
      order['deliveredAt'] != null ||
      (field('assignmentVersion') != 'v1' && status == 'delivered')) {
    return 'delivered';
  }
  if (assignment == 'searching' ||
      assignment == 'queued_for_dispatch' ||
      assignment == 'reassigning') {
    return 'routing';
  }
  if (assignment == 'offered') return 'offered';
  if (assignment == 'awaiting_customer_decision') {
    return payment == 'pending_payment' ? 'payment' : 'accepted';
  }
  if (assignment != 'finalized') return 'other';

  // Later production stages take precedence over retained pickup milestones.
  if (status == 'inStitching') return 'stitching';
  if (status == 'qcPending') return 'quality';
  if (status == 'qcPassed') return 'qcPassed';
  if (status == 'outForDelivery' || status == 'readyForPickup') {
    if (outbound == 'assigned') return 'deliveryAssigned';
    if (outbound == 'in_transit') return 'withPartner';
    return payment == 'fullyPaid' ? 'ready' : 'payment';
  }
  if (payment == 'advancePaid' || payment == 'fullyPaid') {
    if (measurement != 'completed') {
      return 'measurement';
    }
    if (inbound == 'awaiting_assignment' || inbound == 'assigned') {
      return 'pickup';
    }
    if (inbound == 'receivedAtTailor' || status == 'atTailor') {
      return 'atTailor';
    }
    if (inbound == 'collectedFromCustomer' || status == 'pickedUp') {
      return 'collected';
    }
  }
  return 'other';
}

const tailoringOrderStageLabels = <String, String>{
  'routing': 'Waiting for routing',
  'offered': 'Offered to Tailor',
  'accepted': 'Accepted · customer review',
  'measurement': 'Measurement',
  'pickup': 'Pickup pending',
  'collected': 'Collected from customer',
  'atTailor': 'At Tailor',
  'stitching': 'Stitching',
  'quality': 'Quality check',
  'qcPassed': 'QC passed',
  'payment': 'Payment pending',
  'ready': 'Ready for delivery',
  'deliveryAssigned': 'Delivery assigned',
  'withPartner': 'Delivery in progress',
  'delivered': 'Delivered',
  'cancelled': 'Cancelled',
  'other': 'Other status',
};
