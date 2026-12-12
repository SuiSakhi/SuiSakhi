import 'package:flutter_test/flutter_test.dart';
import 'package:suisakhi/core/partner_task_visibility.dart';

void main() {
  test(
    'shared inbound pickup appears in Measurement workspace when Delivery profile owns the canonical task',
    () {
      final order = <String, dynamic>{
        'inboundPickupTaskForPartnerAccount': true,
        'inboundPickupStatus': 'assigned',
        'inboundPickupPartnerType': 'deliveryPartner',
        'inboundPickupPartnerProfileId': 'delivery-profile',
      };

      expect(isMeasurementWorkspaceInboundPickupTask(order), isTrue);
      expect(
        isMeasurementWorkspacePickupCategoryTask(order, 'measurement-profile'),
        isTrue,
      );
    },
  );

  test('cancelled or non-assigned pickup is not shown as actionable', () {
    final cancelled = <String, dynamic>{
      'inboundPickupTaskForPartnerAccount': true,
      'inboundPickupStatus': 'cancelled',
      'inboundPickupPartnerType': 'deliveryPartner',
    };
    final unassigned = <String, dynamic>{
      'inboundPickupTaskForPartnerAccount': false,
      'inboundPickupStatus': 'assigned',
      'inboundPickupPartnerType': 'measurementPartner',
    };

    expect(isMeasurementWorkspaceInboundPickupTask(cancelled), isFalse);
    expect(isMeasurementWorkspaceInboundPickupTask(unassigned), isFalse);
  });

  test(
    'final delivery stays limited to its explicitly assigned Measurement profile',
    () {
      final order = <String, dynamic>{
        'outboundHandoverStatus': 'assigned',
        'outboundHandoverPartnerType': 'measurementPartner',
        'outboundHandoverPartnerProfileId': 'measurement-profile',
      };

      expect(
        isMeasurementWorkspacePickupCategoryTask(order, 'measurement-profile'),
        isTrue,
      );
      expect(
        isMeasurementWorkspacePickupCategoryTask(order, 'other-profile'),
        isFalse,
      );
    },
  );
}
