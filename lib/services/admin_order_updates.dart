import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

/// Watches the most recently updated orders and coalesces bursts of changes.
/// The callable remains the source of the displayed, authorized summaries.
class AdminOrderUpdates {
  AdminOrderUpdates(this.onUpdate);
  final void Function() onUpdate;
  final _subscriptions =
      <StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>[];
  Timer? _debounce;
  Timer? _fallback;

  void start() {
    for (final collection in ['orders', 'garment_care_orders']) {
      final subscription = FirebaseFirestore.instance
          .collection(collection)
          .orderBy('updatedAt', descending: true)
          .limit(1)
          .snapshots(includeMetadataChanges: true)
          .listen(
            (snapshot) {
              if (snapshot.metadata.isFromCache ||
                  snapshot.metadata.hasPendingWrites) {
                return;
              }
              // Bound refresh frequency even while orders keep changing.
              _debounce ??= Timer(const Duration(seconds: 10), () {
                _debounce = null;
                onUpdate();
              });
            },
            onError: (Object _) {
              // Some Helpdesk roles cannot read every collection directly.
              // The periodic callable refresh remains available in that case.
            },
          );
      _subscriptions.add(subscription);
    }
    _fallback = Timer.periodic(const Duration(minutes: 3), (_) => onUpdate());
  }

  void dispose() {
    _debounce?.cancel();
    _fallback?.cancel();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
  }
}
