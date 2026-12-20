import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../models/dress.dart';
import '../../services/order_lifecycle_service.dart';

String customerDeliveryOrderReference(DressOrder order) {
  final tracking = order.orderTrackingId?.trim() ?? '';
  return tracking.isNotEmpty ? tracking : order.id;
}

String customerDeliveryOrderDescription(DressOrder order) {
  final garment = order.dressType.trim();
  final title = order.designTemplateTitle?.trim() ?? '';
  final description = order.designDescription?.trim() ?? '';
  final design = title.isNotEmpty ? title : description;
  if (garment.isEmpty) return design.isEmpty ? 'Tailoring order' : design;
  if (design.isEmpty || design.toLowerCase() == garment.toLowerCase()) {
    return garment;
  }
  return '$garment · $design';
}

/// The PIN is fetched on demand from the customer-authorized callable.
Future<void> showCustomerDeliveryPinDialog(
  BuildContext context,
  DressOrder order,
) => showDialog<void>(
  context: context,
  builder: (_) => CustomerDeliveryPinDialog(order: order),
);

class CustomerDeliveryPinDialog extends StatefulWidget {
  const CustomerDeliveryPinDialog({
    super.key,
    required this.order,
    this.loadPin,
  });

  final DressOrder order;
  final Future<String> Function(String orderId)? loadPin;

  @override
  State<CustomerDeliveryPinDialog> createState() =>
      _CustomerDeliveryPinDialogState();
}

class _CustomerDeliveryPinDialogState extends State<CustomerDeliveryPinDialog> {
  late Future<String> _pin;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _pin = (widget.loadPin ?? OrderLifecycleService.getCustomerDeliveryPin)(
      widget.order.id,
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Delivery PIN'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Order no. · ${customerDeliveryOrderReference(widget.order)}'),
        const SizedBox(height: 4),
        Text(customerDeliveryOrderDescription(widget.order)),
        const SizedBox(height: 16),
        FutureBuilder<String>(
          future: _pin,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const LinearProgressIndicator();
            }
            final pin = snapshot.data?.trim() ?? '';
            if (snapshot.hasError || !RegExp(r'^\d{4}$').hasMatch(pin)) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('The delivery PIN could not be loaded.'),
                  TextButton(
                    onPressed: () => setState(_load),
                    child: const Text('Retry'),
                  ),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  pin,
                  style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 8,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Share this PIN only with your assigned Partner when the order is delivered.',
                ),
              ],
            );
          },
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Close'),
      ),
    ],
  );
}
