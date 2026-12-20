import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../core/order_sorting.dart';
import '../models/dress.dart';
import '../models/prd_catalog.dart';

class CustomerOrderDraftSummary {
  const CustomerOrderDraftSummary({
    required this.id,
    required this.dressType,
    required this.personName,
    required this.status,
    required this.updatedAt,
  });

  final String id;
  final String dressType;
  final String personName;
  final String status;
  final DateTime updatedAt;

  factory CustomerOrderDraftSummary.fromFirestore(
    String id,
    Map<String, dynamic> data,
  ) {
    final rawUpdatedAt = data['updatedAt'];
    return CustomerOrderDraftSummary(
      id: data['draftId']?.toString() ?? id,
      dressType: data['dressType']?.toString().trim().isNotEmpty == true
          ? data['dressType'].toString()
          : 'Dress draft',
      personName: data['personName']?.toString().trim().isNotEmpty == true
          ? data['personName'].toString()
          : 'Customer',
      status: data['status']?.toString() ?? 'draft',
      updatedAt: rawUpdatedAt is Timestamp
          ? rawUpdatedAt.toDate()
          : DateTime.now(),
    );
  }
}

class CustomerOrdersOverview {
  const CustomerOrdersOverview({required this.orders, required this.drafts});

  final List<DressOrder> orders;
  final List<CustomerOrderDraftSummary> drafts;

  List<DressOrder> get tailoringOrders => orders
      .where((order) => order.orderModuleType == OrderModuleType.coreTailoring)
      .toList(growable: false);

  List<DressOrder> get activeTailoringOrders => tailoringOrders
      .where(
        (order) =>
            order.status != OrderStatus.delivered &&
            order.status != OrderStatus.cancelled,
      )
      .toList(growable: false);

  List<DressOrder> get completedTailoringOrders => tailoringOrders
      .where((order) => order.status == OrderStatus.delivered)
      .toList(growable: false);

  List<OrderDashboardAlert> get tailoringAlerts => tailoringOrders
      .map(OrderDashboardAlert.fromOrder)
      .whereType<OrderDashboardAlert>()
      .toList(growable: false);

  static Future<CustomerOrdersOverview> load() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      return const CustomerOrdersOverview(orders: [], drafts: []);
    }

    final db = FirebaseFirestore.instance;
    Future<QuerySnapshot<Map<String, dynamic>>?> loadDrafts() async {
      try {
        return await db
            .collection('order_drafts')
            .where('customerUid', isEqualTo: uid)
            .get();
      } catch (_) {
        // Orders remain useful even if the optional draft query is unavailable.
        return null;
      }
    }

    final results = await Future.wait<dynamic>([
      db.collection('orders').where('customerId', isEqualTo: uid).get(),
      loadDrafts(),
    ]);

    final orderSnapshot = results[0] as QuerySnapshot<Map<String, dynamic>>;
    final draftSnapshot = results[1] as QuerySnapshot<Map<String, dynamic>>?;
    final orderDocs = [...orderSnapshot.docs]
      ..sort((a, b) => compareOrderMapsNewestFirst(a.data(), b.data()));
    final orders = orderDocs
        .map((doc) => DressOrder.fromFirestore(doc.id, doc.data()))
        .toList();
    final drafts =
        (draftSnapshot?.docs ??
                const <QueryDocumentSnapshot<Map<String, dynamic>>>[])
            .map(
              (doc) =>
                  CustomerOrderDraftSummary.fromFirestore(doc.id, doc.data()),
            )
            .where((draft) => draft.id.isNotEmpty && draft.status == 'draft')
            .toList()
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    return CustomerOrdersOverview(orders: orders, drafts: drafts);
  }
}

class OrderDashboardAlert {
  const OrderDashboardAlert({
    required this.order,
    required this.title,
    required this.message,
    required this.actionLabel,
    this.notificationAtOverride,
    this.isTailorMessage = false,
    this.requiresHandoverPin = false,
  });

  final DressOrder order;
  final String title;
  final String message;
  final String actionLabel;
  final DateTime? notificationAtOverride;
  final bool isTailorMessage;
  final bool requiresHandoverPin;

  DateTime get notificationAt =>
      notificationAtOverride ??
      (title == 'Measurement visit scheduled'
          ? order.measurementAppointmentScheduledAt ??
                order.measurementAppointmentAt ??
                order.orderDate
          : order.orderDate);

  static OrderDashboardAlert? fromOrder(DressOrder order) {
    if (order.status == OrderStatus.cancelled &&
        order.cancelledBy == 'measurementPartner') {
      return OrderDashboardAlert(
        order: order,
        title: 'Order cancelled · refund follow-up',
        message: order.cancellationRefundDue > 0
            ? 'The Measurement Partner reported that the material is insufficient. A ₹${order.cancellationRefundDue.toStringAsFixed(0)} refund is with Helpdesk for processing.'
            : 'The Measurement Partner reported that the material is insufficient. Helpdesk has been notified.',
        actionLabel: 'View order update',
      );
    }
    if (order.status == OrderStatus.cancelled ||
        order.status == OrderStatus.delivered) {
      return null;
    }

    if (order.usesProductionAssignment &&
        order.paymentStatus == PaymentStatus.fullyPaid &&
        const [
          'assigned',
          'in_transit',
        ].contains(order.outboundHandoverStatus) &&
        const [
          OrderStatus.readyForPickup,
          OrderStatus.outForDelivery,
        ].contains(order.status)) {
      return OrderDashboardAlert(
        order: order,
        title: 'Tailoring order ready for handover',
        message:
            'Your assigned Partner is preparing delivery. Show the handover PIN here when the order is handed over.',
        actionLabel: 'Show handover PIN',
        requiresHandoverPin: true,
      );
    }

    final appointmentAt = order.measurementAppointmentAt;
    if (appointmentAt != null &&
        order.measurementStatus == 'appointment_scheduled') {
      const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      const months = [
        'Jan',
        'Feb',
        'Mar',
        'Apr',
        'May',
        'Jun',
        'Jul',
        'Aug',
        'Sep',
        'Oct',
        'Nov',
        'Dec',
      ];
      final localAppointment = appointmentAt.toLocal();
      final dateLabel =
          '${weekdays[localAppointment.weekday - 1]}, '
          '${months[localAppointment.month - 1]} ${localAppointment.day}';
      final arrivalWindow = switch (order.measurementAppointmentWindow) {
        'morning_9_1' => '9:00 AM–1:00 PM',
        'evening_4_7' => '4:00 PM–7:00 PM',
        _ => _formatAppointmentTime(localAppointment),
      };
      return OrderDashboardAlert(
        order: order,
        title: 'Measurement visit scheduled',
        message:
            'Your SuiSakhi Measurement Partner will visit on $dateLabel, $arrivalWindow.',
        actionLabel: 'View schedule',
      );
    }

    final fabricStatus = order.fabricRequirementReview?['status']?.toString();
    if (fabricStatus == 'shortfall_pending_customer') {
      return OrderDashboardAlert(
        order: order,
        title: 'Confirm additional fabric',
        message: 'Your Tailor is waiting for your confirmation.',
        actionLabel: 'Review order',
      );
    }

    if (order.assignmentStatus == 'awaiting_customer_decision') {
      return OrderDashboardAlert(
        order: order,
        title: 'Your Tailor accepted the order',
        message:
            'Review the total, any extra work, and the expected completion date.',
        actionLabel: 'Review response',
      );
    }

    if (order.status == OrderStatus.readyForPickup &&
        order.paymentStatus == PaymentStatus.advancePaid) {
      return OrderDashboardAlert(
        order: order,
        title: 'Balance payment needed',
        message: 'Your order is ready for dispatch after payment.',
        actionLabel: 'Pay balance',
      );
    }

    if (order.paymentStatus == PaymentStatus.pendingPayment &&
        (!order.usesProductionAssignment ||
            (order.assignmentStatus == 'awaiting_customer_decision' &&
                order.expectedReadyAt != null))) {
      return OrderDashboardAlert(
        order: order,
        title: 'Advance payment needed',
        message: 'Complete payment to move your order forward.',
        actionLabel: 'Pay advance',
      );
    }

    return null;
  }

  static String _formatAppointmentTime(DateTime appointment) {
    final hour = appointment.hour % 12 == 0 ? 12 : appointment.hour % 12;
    final minute = appointment.minute.toString().padLeft(2, '0');
    final period = appointment.hour < 12 ? 'AM' : 'PM';
    return '$hour:$minute $period';
  }
}
