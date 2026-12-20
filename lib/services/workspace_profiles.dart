/// Builds selectable workspaces from active account profiles and verified access.
List<Map<String, dynamic>> workspaceProfiles({
  required List<Map<String, dynamic>> activeProfiles,
  required bool isAdmin,
  required String customerName,
}) {
  // Admin access comes from the configured UID, never an account profile.
  final profiles = activeProfiles
      .where(
        (p) => (p['role'] ?? '').toString().trim().toLowerCase() != 'owner',
      )
      .toList();
  if (!profiles.any(
    (p) => (p['role'] ?? '').toString().trim().toLowerCase() == 'customer',
  )) {
    profiles.insert(0, {
      'role': 'customer',
      'displayName': customerName.trim().isEmpty ? 'Customer' : customerName,
      'isDefaultProfile': true,
      'isSyntheticCustomerProfile': true,
    });
  }
  if (isAdmin) {
    profiles.add({
      'role': 'owner',
      'displayName': 'SuiSakhi Admin',
      'isSyntheticAdminProfile': true,
    });
  }
  return profiles;
}
