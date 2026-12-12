import 'package:cloud_firestore/cloud_firestore.dart';

/// Gets the best available order creation timestamp without model fallbacks
/// that can make historical records appear newly created.
int orderTimestampMillis(Map<String, dynamic> data) {
  for (final key in const [
    'orderDate',
    'createdAt',
    'assignmentRequestedAt',
    'requestedAt',
    'submittedAt',
    'date',
  ]) {
    final value = _timestampMillis(data[key]);
    if (value > 0) return value;
  }
  return 0;
}

int compareOrderMapsNewestFirst(
  Map<String, dynamic> left,
  Map<String, dynamic> right,
) {
  final byDate = orderTimestampMillis(
    right,
  ).compareTo(orderTimestampMillis(left));
  if (byDate != 0) return byDate;
  return _orderIdentity(left).compareTo(_orderIdentity(right));
}

int _timestampMillis(dynamic value) {
  if (value is Timestamp) return value.millisecondsSinceEpoch;
  if (value is DateTime) return value.millisecondsSinceEpoch;
  if (value is num) return _normalizeEpoch(value.toInt());
  if (value is Map) {
    final seconds = value['seconds'] ?? value['_seconds'];
    if (seconds is num) {
      final nanos = value['nanoseconds'] ?? value['_nanoseconds'];
      return seconds.toInt() * 1000 +
          (nanos is num ? nanos.toInt() ~/ 1000000 : 0);
    }
  }
  final text = value?.toString().trim() ?? '';
  final numeric = int.tryParse(text);
  if (numeric != null) return _normalizeEpoch(numeric);
  return DateTime.tryParse(text)?.millisecondsSinceEpoch ?? 0;
}

int _normalizeEpoch(int value) =>
    value > 0 && value < 100000000000 ? value * 1000 : value;

String _orderIdentity(Map<String, dynamic> data) =>
    (data['orderId'] ?? data['id'] ?? data['orderNumber'] ?? '').toString();
