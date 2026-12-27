import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_text_styles.dart';
import '../../core/app_state.dart';
import '../../core/order_sorting.dart';
import '../../models/dress.dart';
import '../../services/customer_orders_overview_service.dart';
import '../../services/order_lifecycle_service.dart';
import '../../widgets/home/customer_home_groups_section.dart';
import '../../widgets/home/home_reference_artwork.dart';
import '../../widgets/orders/customer_delivery_pin_dialog.dart';

class _GarmentCarePaymentNotice {
  const _GarmentCarePaymentNotice({
    required this.orderId,
    required this.orderNumber,
    required this.amountDue,
  });

  final String orderId;
  final String orderNumber;
  final double amountDue;
}

class _GarmentCareOrderNotice {
  const _GarmentCareOrderNotice({
    required this.orderId,
    required this.orderNumber,
    required this.title,
    required this.message,
    required this.updatedAt,
  });

  final String orderId;
  final String orderNumber;
  final String title;
  final String message;
  final DateTime updatedAt;
}

class _SpecialOrderNotice {
  const _SpecialOrderNotice({
    required this.title,
    required this.message,
    required this.updatedAt,
  });

  final String title;
  final String message;
  final DateTime updatedAt;
}

String _garmentCareHandoverNotice(Map<String, dynamic> orderData) {
  final address = orderData['pickupAddressSnapshot'];
  final addressData = address is Map
      ? Map<String, dynamic>.from(address)
      : const <String, dynamic>{};
  final phone = (addressData['mobileNumber'] ?? orderData['customerPhone'])
      ?.toString();
  final digits = (phone ?? '').replaceAll(RegExp(r'\D'), '');
  if (digits.length < 4) {
    return 'Care is complete. Delivery is the next step.';
  }
  final pin = digits.substring(digits.length - 4);
  return 'Care is complete. Your four-digit handover PIN is $pin. Share it with your Partner at delivery.';
}

void _showHomeNotificationsSheet(
  BuildContext context,
  List<OrderDashboardAlert> alerts,
  List<_GarmentCarePaymentNotice> carePaymentNotices,
  List<_GarmentCareOrderNotice> careOrderNotices,
  List<_SpecialOrderNotice> specialOrderNotices,
) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) {
      final hasNotices =
          alerts.isNotEmpty ||
          carePaymentNotices.isNotEmpty ||
          careOrderNotices.isNotEmpty ||
          specialOrderNotices.isNotEmpty;
      return SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(ctx).height * 0.82,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: Column(
              children: [
                const Icon(
                  Icons.notifications_active_outlined,
                  size: 42,
                  color: AppColors.primary,
                ),
                const SizedBox(height: 12),
                Text('Notifications', style: AppTextStyles.titleLarge),
                const SizedBox(height: 8),
                if (!hasNotices)
                  Expanded(
                    child: Center(
                      child: Text(
                        'You’re all caught up. Order updates will appear here.',
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: AppColors.textSecondary,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                else
                  Expanded(
                    child: ListView(
                      children: [
                        for (final notice in carePaymentNotices)
                          Card(
                            color: const Color(0xFFFFF2F7),
                            child: ListTile(
                              leading: const Icon(
                                Icons.local_laundry_service_outlined,
                                color: AppColors.primary,
                              ),
                              title: const Text('Garment Care payment is due'),
                              subtitle: Text(
                                'Order ${notice.orderNumber} · ₹${notice.amountDue.toStringAsFixed(0)} ready to pay',
                              ),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: () {
                                Navigator.pop(ctx);
                                context.push(
                                  '/garment-care/orders/${Uri.encodeComponent(notice.orderId)}',
                                );
                              },
                            ),
                          ),
                        for (final notice in careOrderNotices)
                          Card(
                            color: const Color(0xFFFFF2F7),
                            child: ListTile(
                              leading: const Icon(
                                Icons.local_laundry_service_outlined,
                                color: AppColors.primary,
                              ),
                              title: Text(notice.title),
                              subtitle: Text(
                                'Order ${notice.orderNumber} · ${notice.message}',
                              ),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: () {
                                Navigator.pop(ctx);
                                context.push(
                                  '/garment-care/orders/${Uri.encodeComponent(notice.orderId)}',
                                );
                              },
                            ),
                          ),
                        for (final notice in specialOrderNotices)
                          Card(
                            color: const Color(0xFFFFF2F7),
                            child: ListTile(
                              leading: const Icon(
                                Icons.groups_outlined,
                                color: AppColors.primary,
                              ),
                              title: Text(notice.title),
                              subtitle: Text(notice.message),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: () {
                                Navigator.pop(ctx);
                                context.push('/special-orders');
                              },
                            ),
                          ),
                        for (final alert in alerts)
                          Card(
                            color: const Color(0xFFFFF2F7),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ListTile(
                                  leading: const Icon(
                                    Icons.checkroom_outlined,
                                    color: AppColors.primary,
                                  ),
                                  title: Text(alert.title),
                                  subtitle: Text(
                                    alert.requiresHandoverPin
                                        ? 'Order ${customerDeliveryOrderReference(alert.order)} · ${customerDeliveryOrderDescription(alert.order)}\n${alert.message}'
                                        : alert.message,
                                  ),
                                  trailing: const Icon(
                                    Icons.chevron_right_rounded,
                                  ),
                                  onTap: () {
                                    Navigator.pop(ctx);
                                    context.push(
                                      alert.isTailorMessage
                                          ? '/customer-orders?tab=active'
                                          : '/customer-orders?tab=alerts',
                                    );
                                  },
                                ),
                                if (alert.requiresHandoverPin)
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      16,
                                      0,
                                      16,
                                      12,
                                    ),
                                    child: _TailoringHandoverPinNotice(
                                      orderId: alert.order.id,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _TailoringHandoverPinNotice extends StatefulWidget {
  const _TailoringHandoverPinNotice({required this.orderId});

  final String orderId;

  @override
  State<_TailoringHandoverPinNotice> createState() =>
      _TailoringHandoverPinNoticeState();
}

class _TailoringHandoverPinNoticeState
    extends State<_TailoringHandoverPinNotice> {
  late Future<String> _pinRequest;

  @override
  void initState() {
    super.initState();
    _loadPin();
  }

  void _loadPin() {
    _pinRequest = OrderLifecycleService.getCustomerDeliveryPin(widget.orderId);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String>(
      future: _pinRequest,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(_loadPin),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Retry loading handover PIN'),
            ),
          );
        }
        if (!snapshot.hasData) return const LinearProgressIndicator();
        final pin = snapshot.data!.trim();
        return Text(
          pin.isEmpty
              ? 'Handover PIN is not available yet. Refresh this notification to retry.'
              : 'Handover PIN · $pin\nShare it with your assigned Partner at handover.',
          style: AppTextStyles.bodyMedium.copyWith(
            color: AppColors.primary,
            fontWeight: FontWeight.w700,
          ),
        );
      },
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _bottomNavIndex = 0;

  final List<Widget> _pages = const [
    _HomeContent(),
    _PlaceholderPage(icon: Icons.straighten_rounded, label: 'Measurements'),
    _PlaceholderPage(icon: Icons.checkroom_rounded, label: 'Catalog'),
    _PlaceholderPage(icon: Icons.receipt_long_rounded, label: 'Orders'),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: IndexedStack(index: _bottomNavIndex, children: _pages),
      bottomNavigationBar: _buildBottomNav(),
    );
  }

  Widget _buildBottomNav() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        boxShadow: [
          BoxShadow(
            color: AppColors.cardShadow,
            blurRadius: 20,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        child: BottomNavigationBar(
          currentIndex: _bottomNavIndex,
          onTap: (i) {
            if (i == 1) {
              context.push('/measurements');
              return;
            }
            if (i == 2) {
              context.push('/catalog');
              return;
            }
            if (i == 3) {
              context.push('/customer-orders');
              return;
            }
            if (i == 4) {
              context.push('/account');
              return;
            }
            setState(() => _bottomNavIndex = i);
          },
          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.home_outlined),
              activeIcon: Icon(Icons.home_rounded),
              label: 'Home',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.straighten_outlined),
              activeIcon: Icon(Icons.straighten_rounded),
              label: 'Measure',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.checkroom_outlined),
              activeIcon: Icon(Icons.checkroom_rounded),
              label: 'Catalog',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.receipt_long_outlined),
              activeIcon: Icon(Icons.receipt_long_rounded),
              label: 'Orders',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.person_outline_rounded),
              activeIcon: Icon(Icons.person_rounded),
              label: 'Profile',
            ),
          ],
        ),
      ),
    );
  }
}

class _HomeContent extends StatefulWidget {
  const _HomeContent();

  @override
  State<_HomeContent> createState() => _HomeContentState();
}

class _HomeContentState extends State<_HomeContent> {
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _ordersSubscription;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
  _careInvoicesSubscription;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
  _careOrdersSubscription;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
  _specialOrdersSubscription;
  List<OrderDashboardAlert> _alerts = const [];
  List<_GarmentCarePaymentNotice> _carePaymentNotices = const [];
  List<_GarmentCareOrderNotice> _careOrderNotices = const [];
  List<_SpecialOrderNotice> _specialOrderNotices = const [];

  @override
  void initState() {
    super.initState();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid.isEmpty) return;
    _ordersSubscription = FirebaseFirestore.instance
        .collection('orders')
        .where('customerId', isEqualTo: uid)
        .snapshots()
        .listen(
          (snapshot) {
            if (!mounted) return;
            final documents = [...snapshot.docs]
              ..sort((a, b) => compareOrderMapsNewestFirst(a.data(), b.data()));
            final orders = documents
                .map((doc) => DressOrder.fromFirestore(doc.id, doc.data()))
                .toList();
            final alerts = <OrderDashboardAlert>[];
            for (var index = 0; index < orders.length; index++) {
              final order = orders[index];
              final orderAlert = OrderDashboardAlert.fromOrder(order);
              if (orderAlert != null) alerts.add(orderAlert);

              final orderData = documents[index].data();
              final unreadTailorNotes =
                  (orderData['pendingTailorInstructionCount'] as num?)
                      ?.toInt() ??
                  0;
              if (unreadTailorNotes > 0) {
                final rawAt = orderData['lastTailorInstructionAt'];
                alerts.add(
                  OrderDashboardAlert(
                    order: order,
                    title: 'New note from your Tailor',
                    message: unreadTailorNotes == 1
                        ? 'Your Tailor sent a new note about this order.'
                        : 'Your Tailor sent $unreadTailorNotes new notes about this order.',
                    actionLabel: 'View note',
                    notificationAtOverride: rawAt is Timestamp
                        ? rawAt.toDate()
                        : order.orderDate,
                    isTailorMessage: true,
                  ),
                );
              }
            }
            alerts.sort((a, b) => b.notificationAt.compareTo(a.notificationAt));
            setState(() {
              _alerts = alerts;
            });
          },
          onError: (_) {
            if (mounted) setState(() => _alerts = const []);
          },
        );
    _careOrdersSubscription = FirebaseFirestore.instance
        .collection('garment_care_orders')
        .where('customerUid', isEqualTo: uid)
        .snapshots()
        .listen(
          (snapshot) {
            if (!mounted) return;
            final notices = <_GarmentCareOrderNotice>[];
            for (final order in snapshot.docs) {
              final data = order.data();
              final projection = data['statusProjection']?.toString() ?? '';
              final paymentStatus = data['paymentStatus']?.toString() ?? '';
              final rawUpdatedAt = data['updatedAt'];
              final updatedAt = rawUpdatedAt is Timestamp
                  ? rawUpdatedAt.toDate()
                  : DateTime.now();
              String? title;
              String? message;
              switch (projection) {
                case 'customer_action_required':
                  title = 'Garment Care action needed';
                  message = 'Review the Partner’s treatment or price update.';
                  break;
                case 'awaiting_next_service':
                  title = paymentStatus == 'paid'
                      ? 'Garment Care payment received'
                      : 'Garment Care service in progress';
                  message = paymentStatus == 'paid'
                      ? 'Payment is complete. Another care service is in progress.'
                      : 'Another care service is in progress.';
                  break;
                case 'awaiting_delivery':
                  title = 'Garment Care is ready for delivery';
                  message = _garmentCareHandoverNotice(data);
                  break;
                case 'return_pending':
                  title = 'Garment Care return in progress';
                  message = 'Your Partner is arranging the garment handover.';
                  break;
                case 'partially_delivered':
                  title = 'Garment Care partially delivered';
                  message =
                      'Some garments were delivered; the rest are still in progress.';
                  break;
                case 'completed':
                  if (DateTime.now().difference(updatedAt).inDays < 7) {
                    title = 'Garment Care order completed';
                    message = 'Your garment care order is complete.';
                  }
                  break;
              }
              if (title == null || message == null) continue;
              notices.add(
                _GarmentCareOrderNotice(
                  orderId: order.id,
                  orderNumber:
                      data['orderNumber']?.toString().trim().isNotEmpty == true
                      ? data['orderNumber'].toString().trim()
                      : order.id,
                  title: title,
                  message: message,
                  updatedAt: updatedAt,
                ),
              );
            }
            notices.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
            setState(() => _careOrderNotices = notices);
          },
          onError: (_) {
            if (mounted) setState(() => _careOrderNotices = const []);
          },
        );
    _careInvoicesSubscription = FirebaseFirestore.instance
        .collection('garment_care_invoices')
        .where('customerUid', isEqualTo: uid)
        .snapshots()
        .listen(
          (snapshot) {
            if (!mounted) return;
            final grouped = <String, _GarmentCarePaymentNotice>{};
            for (final invoice in snapshot.docs) {
              final data = invoice.data();
              if (data['invoiceStatus'] != 'issued' ||
                  data['paymentStatus'] == 'captured' ||
                  data['paidAt'] != null) {
                continue;
              }
              final orderId = data['orderId']?.toString().trim() ?? '';
              if (orderId.isEmpty) continue;
              final orderNumber = data['orderNumber']?.toString().trim() ?? '';
              final existing = grouped[orderId];
              grouped[orderId] = _GarmentCarePaymentNotice(
                orderId: orderId,
                orderNumber: orderNumber.isEmpty
                    ? existing?.orderNumber ?? orderId
                    : orderNumber,
                amountDue:
                    (existing?.amountDue ?? 0) +
                    ((data['grandTotal'] as num?)?.toDouble() ?? 0),
              );
            }
            setState(() {
              _carePaymentNotices = grouped.values.toList(growable: false);
            });
          },
          onError: (_) {
            if (mounted) setState(() => _carePaymentNotices = const []);
          },
        );
    _specialOrdersSubscription = FirebaseFirestore.instance
        .collection('support_tickets')
        .where('customerUid', isEqualTo: uid)
        .snapshots()
        .listen(
          (snapshot) {
            if (!mounted) return;
            final notices =
                snapshot.docs
                    .map((doc) {
                      final data = doc.data();
                      final type = data['requestType']?.toString() ?? '';
                      if (!const {
                        'bulk_order',
                        'special_order',
                        'dress_rental',
                      }.contains(type)) {
                        return null;
                      }
                      final status =
                          data['status']?.toString().trim() ?? 'Open';
                      if (const {
                        'closed',
                        'resolved',
                      }.contains(status.toLowerCase())) {
                        return null;
                      }
                      final updated = data['updatedAt'];
                      final updatedAt = updated is Timestamp
                          ? updated.toDate()
                          : DateTime.fromMillisecondsSinceEpoch(0);
                      final response =
                          data['response']?.toString().trim() ?? '';
                      final requestNumber = data['requestNumber']
                          ?.toString()
                          .trim();
                      final label = type == 'dress_rental'
                          ? 'Rental request'
                          : 'Bulk order request';
                      return _SpecialOrderNotice(
                        title: response.isEmpty
                            ? '$label · $status'
                            : 'Quotation/update received',
                        message: response.isEmpty
                            ? 'Request ${requestNumber?.isNotEmpty == true ? requestNumber : doc.id} · Open Special Orders to follow up.'
                            : 'Request ${requestNumber?.isNotEmpty == true ? requestNumber : doc.id} · SuiSakhi shared an update. Open Special Orders to review it.',
                        updatedAt: updatedAt,
                      );
                    })
                    .whereType<_SpecialOrderNotice>()
                    .toList()
                  ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
            setState(() => _specialOrderNotices = notices);
          },
          onError: (_) {
            if (mounted) setState(() => _specialOrderNotices = const []);
          },
        );
  }

  @override
  void dispose() {
    _ordersSubscription?.cancel();
    _careInvoicesSubscription?.cancel();
    _careOrdersSubscription?.cancel();
    _specialOrdersSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 10),
            _buildHeader(
              context,
              _alerts,
              _carePaymentNotices,
              _careOrderNotices,
              _specialOrderNotices,
            ),
            for (final notice in _carePaymentNotices)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Card(
                  color: const Color(0xFFFFF2F7),
                  child: ListTile(
                    leading: const Icon(
                      Icons.payment_rounded,
                      color: AppColors.primary,
                    ),
                    title: const Text('Garment Care payment is due'),
                    subtitle: Text(
                      'Order ${notice.orderNumber} · ₹${notice.amountDue.toStringAsFixed(0)}',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push(
                      '/garment-care/orders/${Uri.encodeComponent(notice.orderId)}',
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 18),
            _buildQuickActions(context),
            const SizedBox(height: 20),
            const CustomerHomeGroupsSection(),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    List<OrderDashboardAlert> alerts,
    List<_GarmentCarePaymentNotice> carePaymentNotices,
    List<_GarmentCareOrderNotice> careOrderNotices,
    List<_SpecialOrderNotice> specialOrderNotices,
  ) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(
          colors: [Color(0xFFFFE5EF), Color(0xFFFFF8FA), Color(0xFFFFFFFF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFE74783).withValues(alpha: 0.10),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.asset(
                  'assets/images/suisakhi_logo.png',
                  width: 62,
                  height: 62,
                  fit: BoxFit.contain,
                ),
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'SuiSakhi',
                      style: TextStyle(
                        color: Color(0xFF711344),
                        fontSize: 22,
                        height: 1,
                        fontFamily: 'serif',
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: 5),
                    Text(
                      'Your Style. Our Care.',
                      style: TextStyle(
                        color: Color(0xFF23375D),
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              _HeaderIconButton(
                icon: Icons.notifications_none_rounded,
                notificationCount:
                    alerts.length +
                    carePaymentNotices.length +
                    careOrderNotices.length +
                    specialOrderNotices.length,
                onTap: () => _showHomeNotificationsSheet(
                  context,
                  alerts,
                  carePaymentNotices,
                  careOrderNotices,
                  specialOrderNotices,
                ),
              ),
              const SizedBox(width: 8),
              Material(
                color: const Color(0xFFFF8BBB),
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => context.push('/account'),
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Center(
                      child: ListenableBuilder(
                        listenable: AppState.instance,
                        builder: (context, _) {
                          final photoUrl = AppState.instance.profile?.photoUrl;
                          if (photoUrl != null && photoUrl.isNotEmpty) {
                            return ClipOval(
                              child: Image.network(
                                photoUrl,
                                width: 44,
                                height: 44,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => Text(
                                  AppState.instance.initials,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            );
                          }
                          return Text(
                            AppState.instance.initials,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 142,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned(
                  right: -18,
                  top: 0,
                  bottom: 0,
                  width: 176,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(22),
                    child: HomeReferenceArtwork(
                      sourceRect: const Rect.fromLTWH(374, 108, 474, 308),
                      placeholderColor: const Color(0xFFFFE5EF),
                    ),
                  ),
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Color(0xFFFFF8FA),
                        Color(0xE6FFF8FA),
                        Color(0x00FFF8FA),
                      ],
                      stops: [0, 0.53, 1],
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: SizedBox(
                    width: 226,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Look Good',
                          style: AppTextStyles.displayLarge.copyWith(
                            color: const Color(0xFF15284D),
                            height: 1.02,
                            fontFamily: 'serif',
                            fontSize: 30,
                          ),
                        ),
                        Text(
                          'Feel Special',
                          style: AppTextStyles.displayLarge.copyWith(
                            color: const Color(0xFFE60065),
                            height: 1.02,
                            fontFamily: 'serif',
                            fontSize: 30,
                          ),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          'Design, stitch, shop, care, rent and more — all in one place.',
                          style: AppTextStyles.bodyLarge.copyWith(
                            color: const Color(0xFF23375D),
                            height: 1.2,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 15),
          Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(28),
            child: InkWell(
              borderRadius: BorderRadius.circular(28),
              onTap: () => context.push('/service-guide'),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 13,
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.search_rounded,
                      color: Color(0xFFE60065),
                      size: 24,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'What would you like to do today?',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: const Color(0xFF667695),
                          fontSize: 13,
                        ),
                      ),
                    ),
                    const Icon(
                      Icons.auto_awesome_rounded,
                      color: Color(0xFFE60065),
                      size: 19,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActions(BuildContext context) {
    const actions = [
      (
        label: 'Track Orders',
        icon: Icons.local_shipping_outlined,
        route: '/customer-orders',
      ),
      (
        label: 'Saved Designs',
        icon: Icons.favorite_border_rounded,
        route: '/wishlist',
      ),
      (
        label: 'My Measurements',
        icon: Icons.straighten_rounded,
        route: '/measurements',
      ),
      (label: 'Offers & Updates', icon: Icons.sell_outlined, route: '/offers'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Quick Actions', style: AppTextStyles.headlineMedium),
        const SizedBox(height: 10),
        Row(
          children: [
            for (final action in actions)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Material(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: () => context.push(action.route),
                      child: SizedBox(
                        height: 104,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              action.icon,
                              color: const Color(0xFFE60065),
                              size: 28,
                            ),
                            const SizedBox(height: 7),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 3,
                              ),
                              child: Text(
                                action.label,
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFF23375D),
                                  fontSize: 10,
                                  height: 1.15,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _PlaceholderPage extends StatelessWidget {
  final IconData icon;
  final String label;
  const _PlaceholderPage({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 60, color: AppColors.textHint),
          const SizedBox(height: 16),
          Text(label, style: AppTextStyles.headlineMedium),
        ],
      ),
    );
  }
}

class _HeaderIconButton extends StatelessWidget {
  const _HeaderIconButton({
    required this.icon,
    required this.onTap,
    this.notificationCount = 0,
  });

  final IconData icon;
  final VoidCallback onTap;
  final int notificationCount;

  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xFFF4EAFB),
    borderRadius: BorderRadius.circular(16),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        width: 44,
        height: 44,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Center(child: Icon(icon, color: const Color(0xFF182B51))),
            if (notificationCount > 0)
              Positioned(
                top: 2,
                right: 1,
                child: Container(
                  constraints: const BoxConstraints(
                    minWidth: 18,
                    minHeight: 18,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: const BoxDecoration(
                    color: Color(0xFFE60065),
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    notificationCount > 99 ? '99+' : '$notificationCount',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
