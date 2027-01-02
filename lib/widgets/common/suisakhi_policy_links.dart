import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Canonical public SuiSakhi Policy Pack v0.6 URLs.
///
/// Keep these paths in one place so app surfaces do not drift to preview or
/// unbuilt SuiSakhi-domain URLs.
class SuiSakhiPolicyLinks extends StatelessWidget {
  const SuiSakhiPolicyLinks({
    super.key,
    this.title = 'SuiSakhi policies · v0.6',
    this.showTitle = true,
    this.compact = false,
    this.checkoutOnly = false,
  });

  final String title;
  final bool showTitle;
  final bool compact;
  final bool checkoutOnly;

  static const landing = 'https://www.mummasnest.com/suisakhi/';
  static const legal = 'https://www.mummasnest.com/suisakhi/legal/';
  static const privacy = 'https://www.mummasnest.com/suisakhi/privacy-policy/';
  static const terms = 'https://www.mummasnest.com/suisakhi/terms-of-service/';
  static const security =
      'https://www.mummasnest.com/suisakhi/account-security/';
  static const grievance =
      'https://www.mummasnest.com/suisakhi/legal-grievance/';
  static const deletion = 'https://www.mummasnest.com/suisakhi/delete-account/';
  static const customerPolicies =
      'https://www.mummasnest.com/suisakhi/customer-policies/';

  static const entries = <(String, String)>[
    ('Legal centre', legal),
    ('Privacy policy', privacy),
    ('Terms of service', terms),
    ('Account security', security),
    ('Legal grievance', grievance),
    ('Account deletion', deletion),
    ('Customer policies', customerPolicies),
    ('SuiSakhi overview', landing),
  ];
  static const checkoutEntries = <(String, String)>[
    ('Terms of service', terms),
    ('Customer policies', customerPolicies),
  ];

  static Future<void> open(BuildContext context, String url) async {
    final uri = Uri.parse(url);
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open the policy page.')),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open the policy page.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (showTitle) ...[
        Text(title, style: Theme.of(context).textTheme.titleSmall),
        SizedBox(height: compact ? 2 : 6),
      ],
      Wrap(
        spacing: compact ? 0 : 4,
        runSpacing: compact ? 0 : 2,
        children: [
          for (final (label, url) in (checkoutOnly ? checkoutEntries : entries))
            TextButton(
              onPressed: () => open(context, url),
              style: TextButton.styleFrom(
                visualDensity: compact
                    ? VisualDensity.compact
                    : VisualDensity.standard,
                padding: compact
                    ? const EdgeInsets.symmetric(horizontal: 6)
                    : null,
              ),
              child: Text(label),
            ),
        ],
      ),
      if (showTitle)
        Text(
          'Effective 2 January 2027',
          style: Theme.of(context).textTheme.bodySmall,
        ),
    ],
  );
}
