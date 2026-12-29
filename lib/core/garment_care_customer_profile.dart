/// Prefer the selected profile, then the default Customer profile for accounts
/// whose last selection was a Partner workspace.
List<String> garmentCareCustomerProfileCandidates(Map<String, dynamic> user) {
  final candidates = <String>[];
  for (final key in ['activeProfileId', 'defaultProfileId']) {
    final id = user[key]?.toString().trim() ?? '';
    if (id.isNotEmpty && !candidates.contains(id)) candidates.add(id);
  }
  return candidates;
}
