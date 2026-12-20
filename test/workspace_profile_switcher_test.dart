import 'package:flutter_test/flutter_test.dart';
import 'package:suisakhi/services/workspace_profiles.dart';
import 'package:suisakhi/services/workspace_profile_destination.dart';

void main() {
  test('configured admin sees Customer, active partners and Admin', () {
    final profiles = workspaceProfiles(
      activeProfiles: [
        {'role': 'customer', 'profileId': 'customer1'},
        {
          'role': 'partner',
          'partnerType': 'designer',
          'profileId': 'designer1',
        },
      ],
      isAdmin: true,
      customerName: 'Customer',
    );
    expect(profiles.map((p) => p['role']), ['customer', 'partner', 'owner']);
    expect(profiles.last['isSyntheticAdminProfile'], isTrue);
    expect(profiles.last.containsKey('profileId'), isFalse);
    expect(
      workspaceProfileDestination(profiles[1], accountId: 'account1'),
      '/partner/designer/catalogue?accountId=account1&profileId=designer1',
    );
  });

  test('account profile cannot grant admin access', () {
    final profiles = workspaceProfiles(
      activeProfiles: [
        {'role': 'OWNER', 'profileId': 'fake'},
        {'role': 'partner', 'profileId': 'partner1'},
      ],
      isAdmin: false,
      customerName: 'Customer',
    );
    expect(profiles.map((p) => p['role']), ['customer', 'partner']);
    expect(profiles.first['isSyntheticCustomerProfile'], isTrue);
  });

  test('admin is available without an account profile document', () {
    final profiles = workspaceProfiles(
      activeProfiles: [],
      isAdmin: true,
      customerName: '',
    );
    expect(profiles.map((p) => p['role']), ['customer', 'owner']);
    expect(workspaceProfileDestination(profiles.last, accountId: ''), '/owner');
  });
}
