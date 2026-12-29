import 'package:flutter_test/flutter_test.dart';
import 'package:suisakhi/core/garment_care_customer_profile.dart';

void main() {
  test(
    'keeps the default Customer profile available after a Partner selection',
    () {
      expect(
        garmentCareCustomerProfileCandidates({
          'activeProfileId': 'partner',
          'defaultProfileId': 'customer',
        }),
        ['partner', 'customer'],
      );
    },
  );

  test('ignores blank and duplicate profile IDs', () {
    expect(
      garmentCareCustomerProfileCandidates({
        'activeProfileId': '  ',
        'defaultProfileId': 'customer',
      }),
      ['customer'],
    );
    expect(
      garmentCareCustomerProfileCandidates({
        'activeProfileId': 'customer',
        'defaultProfileId': 'customer',
      }),
      ['customer'],
    );
  });
}
