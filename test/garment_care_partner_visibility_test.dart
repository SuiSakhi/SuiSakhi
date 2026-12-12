import 'package:flutter_test/flutter_test.dart';
import 'package:suisakhi/core/garment_care_partner_visibility.dart';

void main() {
  const job = <String, dynamic>{
    'status': 'completed',
    'orderId': 'order-1',
    'deliveryGroupId': 'group-1',
  };

  test(
    'completed care remains visible while its return is with another Partner',
    () {
      expect(
        isGarmentCareJobAwaitingReturn(job, const [
          {
            'orderId': 'order-1',
            'deliveryGroupId': 'group-1',
            'shipmentType': 'customer_return',
            'deliveryMode': 'other_partner',
            'status': 'planned',
          },
        ]),
        isTrue,
      );
    },
  );

  test(
    'completed care leaves active work after customer delivery is complete',
    () {
      expect(
        isGarmentCareJobAwaitingReturn(job, const [
          {
            'orderId': 'order-1',
            'deliveryGroupId': 'group-1',
            'shipmentType': 'customer_return',
            'status': 'delivered',
          },
        ]),
        isFalse,
      );
    },
  );

  test(
    'does not keep a job active for a different garment or non-return shipment',
    () {
      expect(
        isGarmentCareJobAwaitingReturn(job, const [
          {
            'orderId': 'order-1',
            'deliveryGroupId': 'group-2',
            'shipmentType': 'customer_return',
            'status': 'planned',
          },
          {
            'orderId': 'order-1',
            'deliveryGroupId': 'group-1',
            'shipmentType': 'customer_pickup',
            'status': 'assigned',
          },
        ]),
        isFalse,
      );
    },
  );
}
