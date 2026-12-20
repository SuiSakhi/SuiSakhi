import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/app_state.dart';
import '../../services/workspace_profile_destination.dart';
import '../../services/workspace_profiles.dart';
import '../auth/app_pin.dart';
import 'profile_selection_screen.dart';

class WorkspaceProfileSwitcher extends StatefulWidget {
  const WorkspaceProfileSwitcher({super.key});

  @override
  State<WorkspaceProfileSwitcher> createState() =>
      _WorkspaceProfileSwitcherState();
}

class _WorkspaceProfileSwitcherState extends State<WorkspaceProfileSwitcher> {
  bool _busy = false;

  Future<void> _open() async {
    if (_busy) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    setState(() => _busy = true);
    try {
      final phone = user.phoneNumber;
      final accountId = phone == null
          ? null
          : await AppState.instance.fetchAccountIdForMobile(
              phone,
              rethrowOnError: true,
            );
      final active = accountId == null
          ? <Map<String, dynamic>>[]
          : await AppState.instance.fetchActiveProfilesForAccount(
              accountId,
              rethrowOnError: true,
            );
      final isAdmin = await AppState.instance.isConfiguredAdmin();
      if (!mounted || FirebaseAuth.instance.currentUser?.uid != user.uid) {
        return;
      }
      final profiles = workspaceProfiles(
        activeProfiles: active,
        isAdmin: isAdmin,
        customerName: AppState.instance.displayName,
      );
      final selected = await Navigator.of(context, rootNavigator: true)
          .push<Map<String, dynamic>>(
            MaterialPageRoute(
              builder: (_) => ProfileSelectionScreen(profiles: profiles),
            ),
          );
      if (!mounted ||
          selected == null ||
          FirebaseAuth.instance.currentUser?.uid != user.uid) {
        return;
      }
      String destination;
      if (selected['isSyntheticAdminProfile'] == true) {
        // Recheck before opening the admin workspace.
        if (!await AppState.instance.isConfiguredAdmin()) {
          throw StateError('Admin access could not be verified.');
        }
        destination = '/owner';
      } else if (selected['isSyntheticCustomerProfile'] == true) {
        destination = '/home';
      } else {
        final profileId = (selected['profileId'] ?? selected['docId'] ?? '')
            .toString()
            .trim();
        if (accountId == null || profileId.isEmpty) {
          throw StateError('This profile is unavailable.');
        }
        await AppState.instance.setActiveProfileForAccount(
          accountId: accountId,
          profileId: profileId,
        );
        destination = workspaceProfileDestination(
          selected,
          accountId: accountId,
          returning: true,
        );
      }
      try {
        await AppPinStore.saveDestination(user.uid, destination);
      } catch (_) {}
      if (mounted && FirebaseAuth.instance.currentUser?.uid == user.uid) {
        context.go(destination);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not open this profile. Check your connection and try again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: const Icon(Icons.manage_accounts_outlined),
        title: const Text('Switch profile'),
        subtitle: const Text(
          'Choose Customer, Admin or an active Partner profile',
        ),
        trailing: _busy
            ? const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.chevron_right),
        onTap: _busy ? null : _open,
      ),
    );
  }
}
