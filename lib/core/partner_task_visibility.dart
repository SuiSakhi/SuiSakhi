/// Whether an inbound pickup assigned to this authenticated partner account
/// should appear in its Measurement workspace. The backend only sets this flag
/// after checking the task's assigned account and approved Measurement profile.
bool isMeasurementWorkspaceInboundPickupTask(Map<String, dynamic> order) {
  return order['inboundPickupTaskForPartnerAccount'] == true &&
      order['inboundPickupStatus'] == 'assigned' &&
      const {
        'measurementPartner',
        'deliveryPartner',
      }.contains(order['inboundPickupPartnerType']);
}

/// Final garment delivery remains a Delivery-profile task. Show it in the
/// Measurement workspace only when it was explicitly assigned to that profile.
bool isMeasurementWorkspaceOutboundTask(
  Map<String, dynamic> order,
  String profileId,
) {
  return const {
        'assigned',
        'in_transit',
      }.contains(order['outboundHandoverStatus']) &&
      order['outboundHandoverPartnerType'] == 'measurementPartner' &&
      order['outboundHandoverPartnerProfileId'] == profileId;
}

bool isMeasurementWorkspacePickupCategoryTask(
  Map<String, dynamic> order,
  String profileId,
) =>
    isMeasurementWorkspaceInboundPickupTask(order) ||
    isMeasurementWorkspaceOutboundTask(order, profileId);
