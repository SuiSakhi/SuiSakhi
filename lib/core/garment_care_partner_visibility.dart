bool isGarmentCareJobAwaitingReturn(
  Map<String, dynamic> job,
  Iterable<Map<String, dynamic>> shipments,
) {
  if (job['status'] != 'completed') return false;
  final orderId = job['orderId']?.toString().trim() ?? '';
  final deliveryGroupId = job['deliveryGroupId']?.toString().trim() ?? '';
  if (orderId.isEmpty || deliveryGroupId.isEmpty) return false;
  return shipments.any(
    (shipment) =>
        shipment['orderId']?.toString() == orderId &&
        shipment['deliveryGroupId']?.toString() == deliveryGroupId &&
        shipment['shipmentType'] == 'customer_return' &&
        shipment['status'] != 'delivered',
  );
}
