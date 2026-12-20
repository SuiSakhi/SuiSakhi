String workspaceProfileDestination(
  Map<String, dynamic> profile, {
  required String accountId,
  bool returning = false,
}) {
  final role = (profile['role'] ?? 'customer').toString().trim().toLowerCase();

  final profileId =
      (profile['profileId'] ?? profile['docId'] ?? profile['id'] ?? '')
          .toString()
          .trim();

  final partnerType = (profile['partnerType'] ?? '').toString().trim();

  // COMMON CUSTOMER FOUNDATION
  if (role == 'customer') {
    return '/home';
  }

  // Verified Helpdesk access is a selectable workspace on the signed-in
  // person's account, alongside their ordinary Customer profile.
  if (role == 'support') {
    return '/support';
  }

  // ADMIN / OWNER
  if (role == 'owner') {
    return '/owner';
  }

  // LEGACY DIRECT TAILOR PROFILE
  if (role == 'tailor') {
    return '/tailor';
  }

  // LEGACY DIRECT DELIVERY PROFILE
  if (role == 'delivery' || role == 'delivery_partner') {
    return '/delivery/services';
  }

  // GENERIC PARTNER BUSINESS PROFILE
  if (role == 'partner') {
    switch (partnerType) {
      case 'tailor':
        return '/tailor'
            '?accountId=${Uri.encodeQueryComponent(accountId.trim())}'
            '&profileId=${Uri.encodeQueryComponent(profileId)}';

      case 'deliveryPartner':
        return '/delivery/services'
            '?accountId=${Uri.encodeQueryComponent(accountId.trim())}'
            '&profileId=${Uri.encodeQueryComponent(profileId)}';

      case 'measurementPartner':
        return '/partner/landing'
            '?accountId=${Uri.encodeQueryComponent(accountId.trim())}'
            '&profileId=${Uri.encodeQueryComponent(profileId)}'
            '&category=${Uri.encodeQueryComponent(partnerType)}';

      case 'designer':
        return '/partner/designer/catalogue'
            '?accountId=${Uri.encodeQueryComponent(accountId.trim())}'
            '&profileId=${Uri.encodeQueryComponent(profileId)}';

      default:
        return '/partner/landing'
            '?accountId=${Uri.encodeQueryComponent(accountId.trim())}'
            '&profileId=${Uri.encodeQueryComponent(profileId)}'
            '&category=${Uri.encodeQueryComponent(partnerType)}';
    }
  }

  return returning ? '/home' : '/onboarding';
}
