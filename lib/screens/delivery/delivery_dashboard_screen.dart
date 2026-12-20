import '../../services/workspace_callable.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

import '../../core/app_state.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_text_styles.dart';
import '../../models/dress.dart';
import '../../models/payment_models.dart';
import '../../models/prd_catalog.dart';
import '../../services/smart_assist_service.dart';
import '../../services/order_lifecycle_service.dart';
import '../../widgets/partner/partner_availability_card.dart';
import '../../widgets/partner/partner_workflow_stage_summary.dart';
import '../../widgets/orders/delivery_pin_dialog.dart';
import '../../widgets/orders/optional_pickup_photo_dialog.dart';
import '../../widgets/orders/order_tracking_tag.dart';
import '../../widgets/orders/order_stage_progress.dart';
import '../partner/garment_care_jobs_screen.dart';

class DeliveryDashboardScreen extends StatefulWidget {
  const DeliveryDashboardScreen({
    super.key,
    this.accountId = '',
    this.profileId = '',
    this.initialServiceGroup = 0,
  });

  final String accountId;
  final String profileId;
  final int initialServiceGroup;

  @override
  State<DeliveryDashboardScreen> createState() =>
      _DeliveryDashboardScreenState();
}

class _DeliveryDashboardScreenState extends State<DeliveryDashboardScreen> {
  String _deliveryStage = 'pending';
  String _myDeliveryFilter = 'active';
  late int _serviceGroup; // 0 = Tailoring, 1 = Garment Care, 2 = Other
  List<DressOrder> _available = [];
  List<DressOrder> _mine = [];
  List<DressOrder> _inboundPickups = [];
  bool _loading = true;
  bool _subscriptionActive = true;
  String? _deliveryAccountId;
  String? _deliveryProfileId;
  bool _availabilityLoaded = false;
  bool _availabilityReady = false;
  bool _availableForOrders = false;
  bool _availabilitySaving = false;
  String? _availabilityError;
  List<AvailabilitySlot> _availabilitySlots = const [];

  @override
  void initState() {
    super.initState();
    _serviceGroup = widget.initialServiceGroup.clamp(0, 2).toInt();
    _loadData();
  }

  String? _ordersError;

  Future<void> _loadData() async {
    await _loadPartnerAvailability();
    if (!mounted) return;
    await _loadDeliveryOrders();
  }

  Future<void> _loadPartnerAvailability() async {
    _deliveryAccountId = null;
    _deliveryProfileId = null;
    try {
      var accountId = widget.accountId.trim();
      if (accountId.isEmpty) {
        final phone = FirebaseAuth.instance.currentUser?.phoneNumber?.trim();
        if (phone != null && phone.isNotEmpty) {
          accountId =
              await AppState.instance.fetchAccountIdForMobile(
                phone,
                rethrowOnError: true,
              ) ??
              '';
        }
      }
      final profiles = accountId.isEmpty
          ? <Map<String, dynamic>>[]
          : await AppState.instance.fetchActiveProfilesForAccount(
              accountId,
              rethrowOnError: true,
            );
      final requestedProfile = widget.profileId.trim();
      final matches = profiles.where((profile) {
        final id = (profile['profileId'] ?? profile['docId'] ?? profile['id'])
            ?.toString()
            .trim();
        return profile['partnerType'] == 'deliveryPartner' &&
            profile['role'] == 'partner' &&
            (requestedProfile.isEmpty || id == requestedProfile);
      });
      final profile = matches.isEmpty ? null : matches.first;
      final profileId =
          (profile?['profileId'] ?? profile?['docId'] ?? profile?['id'])
              ?.toString()
              .trim() ??
          '';
      if (!mounted) return;
      final approved =
          profile != null &&
          profile['status'] == 'active' &&
          profile['operationalStatus'] == 'active' &&
          profile['activationStatus'] == 'active' &&
          profile['approvalStatus'] == 'approved' &&
          profile['kycStatus'] == 'verified';
      setState(() {
        _deliveryAccountId = accountId.isEmpty ? null : accountId;
        _deliveryProfileId = profileId.isEmpty ? null : profileId;
        _availabilityReady = approved;
        _availableForOrders =
            approved && profile['availabilityStatus'] != 'unavailable';
        _availabilitySlots = profile == null
            ? const []
            : readPartnerAvailabilitySlots(
                profile,
                extensionKey: 'deliveryPartner',
              );
        _availabilityLoaded = true;
        _availabilityError = accountId.isEmpty
            ? 'Sign in with an active Delivery Partner account.'
            : profile == null
            ? 'An active Delivery Partner profile could not be found.'
            : null;
      });
    } catch (error, stack) {
      debugPrint('Delivery availability load failed: ${error.runtimeType}');
      debugPrintStack(stackTrace: stack, maxFrames: 4);
      if (!mounted) return;
      setState(() {
        _availabilityLoaded = true;
        _availabilityReady = false;
        _availableForOrders = false;
        _availabilityError =
            'Could not load delivery availability. Please retry.';
      });
    }
  }

  Future<void> _loadDeliveryOrders() async {
    final accountId = _deliveryAccountId;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (!mounted) return;
    setState(() {
      _loading = true;
      _ordersError = null;
      _available = [];
      _mine = [];
      _inboundPickups = [];
    });
    if (accountId == null || _deliveryProfileId == null || uid == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final orders = FirebaseFirestore.instance.collection('orders');
      final results = await Future.wait([
        orders
            .where('outboundHandoverPartnerAccountId', isEqualTo: accountId)
            .get(),
        orders.where('deliveryPartnerAccountId', isEqualTo: accountId).get(),
        orders
            .where('inboundPickupPartnerAccountId', isEqualTo: accountId)
            .get(),
        orders.where('deliveryPartnerId', isEqualTo: uid).get(),
      ]);
      final byId = <String, DressOrder>{};
      for (final snapshot in results) {
        for (final doc in snapshot.docs) {
          byId[doc.id] = _fromDoc(doc);
        }
      }
      final all = byId.values.toList();
      if (!mounted) return;
      setState(() {
        _available = all
            .where(
              (order) =>
                  order.usesProductionAssignment &&
                  order.paymentStatus == PaymentStatus.fullyPaid &&
                  order.outboundHandoverStatus == 'assigned' &&
                  order.outboundHandoverPartnerAccountId == accountId &&
                  order.outboundHandoverPartnerType == 'deliveryPartner' &&
                  order.outboundHandoverPartnerProfileId == _deliveryProfileId,
            )
            .toList();
        _mine =
            all
                .where(
                  (order) =>
                      (order.deliveryPartnerAccountId == accountId &&
                              order.deliveryPartnerProfileId ==
                                  _deliveryProfileId ||
                          !order.usesProductionAssignment &&
                              order.deliveryPartnerId == uid) &&
                      (order.status == OrderStatus.outForDelivery ||
                          order.status == OrderStatus.delivered),
                )
                .toList()
              ..sort((a, b) => b.orderDate.compareTo(a.orderDate));
        _inboundPickups =
            all
                .where(
                  (order) =>
                      order.status != OrderStatus.cancelled &&
                      order.inboundPickupStatus == 'assigned' &&
                      order.inboundPickupPartnerAccountId == accountId &&
                      order.inboundPickupPartnerProfileId ==
                          _deliveryProfileId &&
                      order.inboundPickupPartnerType == 'deliveryPartner',
                )
                .toList()
              ..sort((a, b) => b.orderDate.compareTo(a.orderDate));
        _loading = false;
      });
    } catch (error, stack) {
      debugPrint('Delivery orders load failed: ${error.runtimeType}');
      debugPrintStack(stackTrace: stack, maxFrames: 4);
      if (!mounted) return;
      setState(() {
        _ordersError = 'Could not load assigned deliveries. Please retry.';
        _loading = false;
      });
    }
    final email = AppState.instance.profile?.email ?? '';
    if (email.isNotEmpty) {
      try {
        final sub = await FirebaseFirestore.instance
            .collection('subscriptions')
            .doc(email.toLowerCase())
            .get();
        final data = sub.data();
        if (data != null && mounted) {
          final until = (data['subscribedUntil'] as Timestamp?)?.toDate();
          setState(
            () => _subscriptionActive =
                data['active'] == true &&
                (until == null || until.isAfter(DateTime.now())),
          );
        }
      } catch (error) {
        debugPrint('Delivery subscription load failed: ${error.runtimeType}');
      }
    }
  }

  Future<void> _loadAvailability() async {
    if (!mounted) return;
    setState(() {
      _availabilityLoaded = false;
      _availabilityError = null;
    });
    await _loadData();
  }

  Future<void> _saveAvailability(
    bool available,
    List<AvailabilitySlot> slots,
  ) async {
    final accountId = _deliveryAccountId;
    final profileId = _deliveryProfileId;
    if (_availabilitySaving ||
        !_availabilityReady ||
        accountId == null ||
        profileId == null) {
      return;
    }
    setState(() => _availabilitySaving = true);
    try {
      await WorkspaceCallable.call('setTailorAvailability', {
        'accountId': accountId,
        'profileId': profileId,
        'partnerType': 'deliveryPartner',
        'available': available,
        'availabilitySlots': slots,
      });
      if (!mounted) return;
      setState(() {
        _availableForOrders = available;
        _availabilitySlots = slots;
        _availabilitySaving = false;
        _availabilityError = null;
      });
    } on FirebaseFunctionsException catch (error) {
      if (!mounted) return;
      setState(() => _availabilitySaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.message ?? 'Could not update availability.'),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _availabilitySaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not update availability. Please retry.'),
        ),
      );
    }
  }

  Future<void> _editAvailabilityHours() async {
    final slots = await showPartnerAvailabilityHoursDialog(
      context,
      title: 'Delivery Partner working hours',
      initialSlots: _availabilitySlots,
    );
    if (slots != null) await _saveAvailability(_availableForOrders, slots);
  }

  Widget _availabilityCard() => PartnerAvailabilityCard(
    title: 'Delivery availability',
    available: _availableForOrders,
    loaded: _availabilityLoaded,
    saving: _availabilitySaving,
    enabled: _availabilityReady,
    slots: _availabilitySlots,
    error:
        _availabilityError ??
        (_availabilityLoaded && !_availabilityReady
            ? 'An approved, active Delivery Partner profile is required.'
            : null),
    onRetry: _loadAvailability,
    onAvailabilityChanged: (available) =>
        _saveAvailability(available, _availabilitySlots),
    onEditHours: _editAvailabilityHours,
  );

  List<DressOrder> _forSelectedGroup(List<DressOrder> orders) => orders
      .where((order) {
        final isTailoring =
            order.orderModuleType == OrderModuleType.coreTailoring;
        return _serviceGroup == 0 ? isTailoring : !isTailoring;
      })
      .toList(growable: false);

  List<DressOrder> get _groupAvailable => _forSelectedGroup(_available);
  List<DressOrder> get _groupMine => _forSelectedGroup(_mine);
  List<DressOrder> get _groupInboundPickups =>
      _forSelectedGroup(_inboundPickups);

  DressOrder _fromDoc(QueryDocumentSnapshot<Map<String, dynamic>> d) {
    return DressOrder.fromFirestore(d.id, d.data());
  }

  void _showDeliveryAiBrief(BuildContext context, DressOrder order) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(
              Icons.local_shipping_rounded,
              color: AppColors.primary,
              size: 22,
            ),
            const SizedBox(width: 8),
            const Expanded(child: Text('AI delivery tips')),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: FutureBuilder<SmartAssistantResult>(
            future: SmartAssistService.deliveryHandoffBrief(order),
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final r = snap.data!;
              return SingleChildScrollView(
                child: Text(
                  r.text,
                  style: AppTextStyles.bodySmall.copyWith(height: 1.45),
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadData,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(child: _buildHeader(context)),
              if (!_subscriptionActive)
                SliverToBoxAdapter(child: _buildSubscriptionBanner()),
              SliverToBoxAdapter(child: _availabilityCard()),
              SliverToBoxAdapter(child: _buildServiceGroups()),
              SliverToBoxAdapter(
                child: _loading
                    ? const Padding(
                        padding: EdgeInsets.symmetric(vertical: 48),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    : _ordersError != null && _serviceGroup != 1
                    ? Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          children: [
                            Text(_ordersError!, textAlign: TextAlign.center),
                            TextButton(
                              onPressed: _loadData,
                              child: const Text('Retry'),
                            ),
                          ],
                        ),
                      )
                    : _serviceGroup == 1
                    ? _buildGarmentCareDeliveries()
                    : _serviceGroup == 2
                    ? _buildOtherDeliveries()
                    : _buildOrderQueue(),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildServiceGroups() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _TabBtn(
            label: 'Tailoring',
            selected: _serviceGroup == 0,
            onTap: () => setState(() {
              _serviceGroup = 0;
              _deliveryStage = 'pending';
            }),
          ),
          const SizedBox(width: 8),
          _TabBtn(
            label: 'Garment Care',
            selected: _serviceGroup == 1,
            onTap: () => setState(() => _serviceGroup = 1),
          ),
          const SizedBox(width: 8),
          _TabBtn(
            label: 'Other SuiSakhi deliveries',
            selected: _serviceGroup == 2,
            onTap: () => setState(() {
              _serviceGroup = 2;
              _deliveryStage = 'pending';
            }),
          ),
        ],
      ),
    ),
  );

  Widget _buildOrderQueue() => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
        child: PartnerWorkflowStageSummary(
          title: _serviceGroup == 0
              ? 'Tailoring delivery progress'
              : 'Other delivery progress',
          selectedStage: _deliveryStage,
          stages: [
            PartnerWorkflowStage(
              key: 'pending',
              label: 'Pending / offered',
              count: _groupAvailable.length,
              icon: Icons.inbox_outlined,
              color: const Color(0xFF9C27B0),
            ),
            PartnerWorkflowStage(
              key: 'partnerPickup',
              label: 'Collect from Tailor',
              count: _groupAvailable
                  .where(
                    (order) =>
                        order.usesProductionAssignment &&
                        order.outboundHandoverStatus == 'assigned',
                  )
                  .length,
              icon: Icons.inventory_2_outlined,
              color: const Color(0xFF00BCD4),
            ),
            PartnerWorkflowStage(
              key: 'inbound',
              label: 'Collect from Customer',
              count: _groupInboundPickups.length,
              icon: Icons.shopping_bag_outlined,
              color: const Color(0xFF795548),
            ),
            PartnerWorkflowStage(
              key: 'onRoute',
              label: 'Accepted · delivering',
              count: _groupMine
                  .where((order) => order.status == OrderStatus.outForDelivery)
                  .length,
              icon: Icons.local_shipping_outlined,
              color: const Color(0xFF2196F3),
            ),
            PartnerWorkflowStage(
              key: 'delivered',
              label: 'Delivered',
              count: _groupMine
                  .where((order) => order.status == OrderStatus.delivered)
                  .length,
              icon: Icons.task_alt_rounded,
              color: AppColors.success,
            ),
          ],
          onStageSelected: _selectDeliveryStage,
        ),
      ),
      switch (_deliveryStage) {
        'inbound' => _buildInboundPickups(),
        'onRoute' => _buildMyDeliveries(),
        'delivered' => _buildMyDeliveries(),
        _ => _buildAvailableList(),
      },
    ],
  );

  void _selectDeliveryStage(String stage) {
    setState(() {
      _deliveryStage = stage;
      switch (stage) {
        case 'onRoute':
          _myDeliveryFilter = 'active';
          break;
        case 'delivered':
          _myDeliveryFilter = 'delivered';
          break;
      }
    });
  }

  Widget _buildGarmentCareDeliveries() {
    final accountId = _deliveryAccountId;
    final profileId = _deliveryProfileId;
    if (accountId == null || profileId == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'An approved Delivery Partner profile is required to view Garment Care deliveries.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Customer returns assigned to you will appear here. Accept the task, follow the handover steps and confirm delivery with the Customer PIN.',
          ),
          const SizedBox(height: 12),
          GarmentCareDeliveryWorkSection(
            accountId: accountId,
            profileId: profileId,
          ),
        ],
      ),
    );
  }

  Widget _buildOtherDeliveries() {
    if (_groupAvailable.isEmpty &&
        _groupInboundPickups.isEmpty &&
        _groupMine.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 30),
            const Icon(
              Icons.widgets_outlined,
              size: 54,
              color: AppColors.textHint,
            ),
            const SizedBox(height: 14),
            Text(
              'Other SuiSakhi deliveries',
              textAlign: TextAlign.center,
              style: AppTextStyles.headlineMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'Quick Care, brand, rental, event and marketplace delivery tasks assigned to you will appear here.',
              textAlign: TextAlign.center,
              style: AppTextStyles.bodyMedium,
            ),
          ],
        ),
      );
    }
    return _buildOrderQueue();
  }

  Widget _buildHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Delivery Portal', style: AppTextStyles.bodyMedium),
                ListenableBuilder(
                  listenable: AppState.instance,
                  builder: (_, _) => Text(
                    AppState.instance.displayName,
                    style: AppTextStyles.displayMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFF00BCD4).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: const Color(0xFF00BCD4).withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.delivery_dining_rounded,
                  color: Color(0xFF00BCD4),
                  size: 15,
                ),
                const SizedBox(width: 6),
                Text(
                  'Delivery',
                  style: AppTextStyles.labelMedium.copyWith(
                    color: const Color(0xFF00BCD4),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          GestureDetector(
            onTap: () {
              final accountId = _deliveryAccountId?.trim() ?? '';
              final profileId = _deliveryProfileId?.trim() ?? '';
              if (accountId.isNotEmpty && profileId.isNotEmpty) {
                context.push(
                  '/partner/account'
                  '?accountId=${Uri.encodeQueryComponent(accountId)}'
                  '&profileId=${Uri.encodeQueryComponent(profileId)}'
                  '&category=deliveryPartner',
                );
              } else {
                context.push('/partner/apply/delivery');
              }
            },
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.surfaceVariant,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.account_circle_outlined,
                color: AppColors.textSecondary,
                size: 22,
              ),
            ),
          ),
          const SizedBox(width: 10),
          GestureDetector(
            onTap: () {
              AppState.instance.signOut();
              context.go('/');
            },
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.surfaceVariant,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.logout_rounded,
                color: AppColors.textSecondary,
                size: 20,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSubscriptionBanner() {
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.red.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.red.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          const Icon(Icons.warning_amber_rounded, color: Colors.red, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Subscription expired. Contact the owner to renew.',
              style: AppTextStyles.bodySmall.copyWith(color: Colors.red),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAvailableList() {
    final orders = _groupAvailable
        .where(
          (order) =>
              _deliveryStage != 'partnerPickup' ||
              (order.usesProductionAssignment &&
                  order.outboundHandoverStatus == 'assigned'),
        )
        .toList(growable: false);
    if (orders.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.inbox_outlined,
              size: 64,
              color: AppColors.textHint,
            ),
            const SizedBox(height: 16),
            Text('No orders available', style: AppTextStyles.headlineMedium),
            const SizedBox(height: 8),
            Text(
              'Orders ready for delivery will appear here',
              style: AppTextStyles.bodyMedium,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          for (final order in orders)
            _DeliveryCard(
              order: order,
              actionLabel: 'Accept Delivery',
              actionColor: const Color(0xFF00BCD4),
              onAction: () => _acceptDelivery(order),
              onDecline: order.usesProductionAssignment
                  ? () => _declineAssignedTask(order, 'declineOutbound')
                  : null,
              onAiBrief: () => _showDeliveryAiBrief(context, order),
            ),
        ],
      ),
    );
  }

  Widget _buildMyDeliveries() {
    final orders = _groupMine
        .where(
          (order) => _myDeliveryFilter == 'delivered'
              ? order.status == OrderStatus.delivered
              : order.status == OrderStatus.outForDelivery,
        )
        .toList(growable: false);
    if (orders.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.delivery_dining_outlined,
              size: 64,
              color: AppColors.textHint,
            ),
            const SizedBox(height: 16),
            Text(
              _myDeliveryFilter == 'delivered'
                  ? 'No delivered orders yet'
                  : 'No accepted deliveries in progress',
              style: AppTextStyles.headlineMedium,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          for (final order in orders)
            _DeliveryCard(
              order: order,
              actionLabel: order.status == OrderStatus.outForDelivery
                  ? 'Mark Delivered'
                  : 'Delivered ✓',
              actionColor: order.status == OrderStatus.outForDelivery
                  ? const Color(0xFF4CAF50)
                  : AppColors.textHint,
              onAction: order.status == OrderStatus.outForDelivery
                  ? () => _markDelivered(order)
                  : null,
              onAiBrief: () => _showDeliveryAiBrief(context, order),
            ),
        ],
      ),
    );
  }

  Widget _buildInboundPickups() {
    final orders = _groupInboundPickups;
    if (orders.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.inventory_2_outlined,
              size: 64,
              color: AppColors.textHint,
            ),
            const SizedBox(height: 16),
            Text(
              'No inbound pickups assigned',
              style: AppTextStyles.headlineMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'New pickup tasks assigned by SuiSakhi will appear here.',
              style: AppTextStyles.bodyMedium,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          for (final order in orders)
            Builder(
              builder: (context) {
                final accountId = _deliveryAccountId?.trim() ?? '';
                final isAssignedMeasurementPartner =
                    order.usesProductionAssignment &&
                    accountId.isNotEmpty &&
                    order.measurementPartnerAccountId?.trim() == accountId;
                final measurementAccepted = const {
                  'accepted',
                  'appointment_scheduled',
                  'partner_completed',
                  'completed',
                }.contains(order.measurementStatus);
                final canConfirmPickup =
                    !isAssignedMeasurementPartner || measurementAccepted;
                return _DeliveryCard(
                  order: order,
                  actionLabel: 'Confirm pickup from customer',
                  actionColor: const Color(0xFF00BCD4),
                  onAction: canConfirmPickup
                      ? () => _confirmInboundPickup(order)
                      : null,
                  actionHint: canConfirmPickup
                      ? null
                      : 'Accept the measurement request in Measurement workspace before confirming pickup.',
                  onDecline: () =>
                      _declineAssignedTask(order, 'declineInbound'),
                  onAiBrief: () => _showDeliveryAiBrief(context, order),
                );
              },
            ),
        ],
      ),
    );
  }

  Future<void> _confirmInboundPickup(DressOrder order) async {
    try {
      final accountId = order.usesProductionAssignment
          ? order.inboundPickupPartnerAccountId
          : _deliveryAccountId;
      final profileId = order.usesProductionAssignment
          ? order.inboundPickupPartnerProfileId
          : _deliveryProfileId;
      if (accountId == null || profileId == null) {
        throw StateError(
          'An active, approved Delivery Partner profile is required.',
        );
      }
      final photoResult = await showOptionalPickupPhotoDialog(
        context: context,
        orderId: order.id,
      );
      if (photoResult.cancelled) return;
      final pickupPhotoPath = photoResult.storagePath;
      await OrderLifecycleService.advanceDeliveryOrder(
        orderId: order.id,
        accountId: accountId,
        profileId: profileId,
        action: 'collectInbound',
        pickupPhotoPath: pickupPhotoPath,
      );
      await _loadData();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              pickupPhotoPath == null
                  ? 'Pickup recorded. The Tailor will confirm receipt.'
                  : 'Pickup photo attached and pickup recorded. The Tailor will confirm receipt.',
            ),
          ),
        );
      }
    } on FirebaseFunctionsException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.message ?? 'Could not record pickup.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.toString().replaceFirst('Bad state: ', '')),
          ),
        );
      }
    }
  }

  Future<void> _declineAssignedTask(DressOrder order, String action) async {
    final inbound = action == 'declineInbound';
    final accountId = order.usesProductionAssignment
        ? inbound
              ? order.inboundPickupPartnerAccountId
              : order.outboundHandoverPartnerAccountId
        : _deliveryAccountId;
    final profileId = order.usesProductionAssignment
        ? inbound
              ? order.inboundPickupPartnerProfileId
              : order.outboundHandoverPartnerProfileId
        : _deliveryProfileId;
    if (accountId == null || profileId == null) return;
    try {
      await OrderLifecycleService.advanceDeliveryOrder(
        orderId: order.id,
        accountId: accountId,
        profileId: profileId,
        action: action,
      );
      await _loadData();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Task passed to the next eligible Partner.'),
          ),
        );
      }
    } on FirebaseFunctionsException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.message ?? 'Could not pass this task.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not pass this task. Please retry.'),
          ),
        );
      }
    }
  }

  Future<void> _acceptDelivery(DressOrder order) async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    try {
      if (order.usesProductionAssignment) {
        final accountId = order.outboundHandoverPartnerAccountId;
        final profileId = order.outboundHandoverPartnerProfileId;
        if (accountId == null || profileId == null) {
          throw StateError(
            'An active, approved Delivery Partner profile is required.',
          );
        }
        await OrderLifecycleService.advanceDeliveryOrder(
          orderId: order.id,
          accountId: accountId,
          profileId: profileId,
          action: 'accept',
        );
      } else {
        await FirebaseFirestore.instance
            .collection('orders')
            .doc(order.id)
            .update({
              'status': OrderStatus.outForDelivery.name,
              'deliveryPartnerId': uid,
            });
      }
    } on FirebaseFunctionsException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.message ?? 'Could not accept delivery.'),
          ),
        );
      }
      return;
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.toString().replaceFirst('Bad state: ', '')),
          ),
        );
      }
      return;
    }
    // Order transitions are server-owned. A second, unrelated subscription
    // write can make a successful acceptance look like it failed.
    _loadData();
  }

  Future<void> _markDelivered(DressOrder order) async {
    String? deliveryPin;
    if (order.usesProductionAssignment) {
      deliveryPin = await showDeliveryPinDialog(context);
      if (deliveryPin == null) return;
      if (!RegExp(r'^\d{4}$').hasMatch(deliveryPin)) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Enter the 4-digit customer delivery PIN.'),
            ),
          );
        }
        return;
      }
    }
    try {
      if (order.usesProductionAssignment) {
        final accountId = order.deliveryPartnerAccountId;
        final profileId = order.deliveryPartnerProfileId;
        if (accountId == null || profileId == null) {
          throw StateError(
            'An active, approved Delivery Partner profile is required.',
          );
        }
        await OrderLifecycleService.advanceDeliveryOrder(
          orderId: order.id,
          accountId: accountId,
          profileId: profileId,
          action: 'delivered',
          deliveryPin: deliveryPin,
        );
      } else {
        await FirebaseFirestore.instance
            .collection('orders')
            .doc(order.id)
            .update({'status': OrderStatus.delivered.name});
      }
    } on FirebaseFunctionsException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.message ?? 'Could not mark delivery complete.'),
          ),
        );
      }
      return;
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.toString().replaceFirst('Bad state: ', '')),
          ),
        );
      }
      return;
    }
    _loadData();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Order marked as delivered!'),
          backgroundColor: Color(0xFF4CAF50),
        ),
      );
    }
  }
}

class _TabBtn extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _TabBtn({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : AppColors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.divider,
          ),
        ),
        child: Text(
          label,
          style: AppTextStyles.labelMedium.copyWith(
            color: selected ? Colors.white : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _DeliveryPayoutStrip extends StatelessWidget {
  final List<OrderPayoutLine> ledger;

  const _DeliveryPayoutStrip({required this.ledger});

  @override
  Widget build(BuildContext context) {
    OrderPayoutLine? line;
    for (final l in ledger) {
      if (l.role == 'delivery') {
        line = l;
        break;
      }
    }
    if (line == null) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF00BCD4).withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: const Color(0xFF00BCD4).withValues(alpha: 0.28),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Advance share (delivery)',
            style: AppTextStyles.bodySmall.copyWith(
              fontWeight: FontWeight.w600,
              color: const Color(0xFF006064),
            ),
          ),
          Text(
            '₹${line.amount.toStringAsFixed(2)}',
            style: AppTextStyles.titleMedium.copyWith(
              color: const Color(0xFF00838F),
            ),
          ),
          if (line.creditToUpi != null && line.creditToUpi!.isNotEmpty)
            Text(
              'Ledger UPI: ${line.creditToUpi}',
              style: AppTextStyles.bodySmall.copyWith(
                color: AppColors.textHint,
              ),
            ),
        ],
      ),
    );
  }
}

class _DeliveryCard extends StatelessWidget {
  final DressOrder order;
  final String actionLabel;
  final Color actionColor;
  final VoidCallback? onAction;
  final String? actionHint;
  final VoidCallback? onDecline;
  final VoidCallback onAiBrief;

  const _DeliveryCard({
    required this.order,
    required this.actionLabel,
    required this.actionColor,
    this.onAction,
    this.actionHint,
    this.onDecline,
    required this.onAiBrief,
  });

  Widget _locationRow(String label, String address) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(
          Icons.location_on_rounded,
          size: 16,
          color: AppColors.textHint,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text('$label · $address', style: AppTextStyles.bodySmall),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final orderDate = order.orderDate.toLocal();
    final acceptedAt = order.outboundHandoverAcceptedAt?.toLocal();
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: AppColors.cardShadow,
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: const Color(0xFF00BCD4).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.checkroom_rounded,
                  color: Color(0xFF00BCD4),
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(order.dressType, style: AppTextStyles.titleMedium),
                    if (order.orderTrackingId?.isNotEmpty == true)
                      Text(
                        'Order ID · ${order.orderTrackingId}',
                        style: AppTextStyles.bodySmall.copyWith(
                          color: AppColors.textHint,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    Text(
                      'Order date · ${MaterialLocalizations.of(context).formatMediumDate(orderDate)}',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.textHint,
                      ),
                    ),
                    if (acceptedAt != null)
                      Text(
                        'Accepted · ${MaterialLocalizations.of(context).formatMediumDate(acceptedAt)} · ${TimeOfDay.fromDateTime(acceptedAt).format(context)}',
                        style: AppTextStyles.bodySmall.copyWith(
                          color: AppColors.textHint,
                        ),
                      ),
                    OrderTrackingTag.button(context, order.orderTrackingId),
                    Text(
                      '₹${order.price.toInt()}',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: order.status.color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  order.status.label,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: order.status.color,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          OrderStageProgress(
            stages: const ['Ready', 'Accepted', 'On route', 'Delivered'],
            currentStep: order.status == OrderStatus.delivered
                ? 3
                : order.status == OrderStatus.outForDelivery
                ? 2
                : order.outboundHandoverAcceptedAt != null
                ? 1
                : 0,
          ),
          if (order.usesProductionAssignment &&
              [
                'assigned',
                'in_transit',
              ].contains(order.outboundHandoverStatus)) ...[
            const SizedBox(height: 10),
            _locationRow(
              'Pickup from ${order.outboundPickupPartnerName ?? order.assignedTailorName ?? 'Tailor'}',
              order.outboundPickupAddress?.isNotEmpty == true
                  ? order.outboundPickupAddress!
                  : 'Workshop address unavailable',
            ),
          ],
          if (order.deliveryAddress != null &&
              order.deliveryAddress!.isNotEmpty) ...[
            const SizedBox(height: 8),
            _locationRow(
              order.inboundPickupStatus == 'assigned'
                  ? 'Collect from Customer'
                  : order.usesProductionAssignment
                  ? 'Deliver to Customer'
                  : 'Customer address',
              order.deliveryAddress!,
            ),
          ],
          if (order.usesProductionAssignment &&
              order.inboundPickupStatus != null) ...[
            const SizedBox(height: 8),
            Text(
              'Inbound pickup · ${order.inboundPickupStatus!.replaceAll('_', ' ')}',
              style: AppTextStyles.bodySmall.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (order.payoutLedger != null) ...[
            const SizedBox(height: 10),
            _DeliveryPayoutStrip(ledger: order.payoutLedger!),
          ],
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: onAiBrief,
              icon: const Icon(Icons.auto_awesome_outlined, size: 18),
              label: const Text('AI pickup / drop tips'),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: onAction,
              style: ElevatedButton.styleFrom(
                backgroundColor: onAction != null
                    ? actionColor
                    : AppColors.divider,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                padding: const EdgeInsets.symmetric(vertical: 10),
              ),
              child: Text(
                actionLabel,
                style: AppTextStyles.labelMedium.copyWith(color: Colors.white),
              ),
            ),
          ),
          if (actionHint != null) ...[
            const SizedBox(height: 6),
            Text(
              actionHint!,
              style: AppTextStyles.bodySmall.copyWith(
                color: AppColors.textHint,
              ),
              textAlign: TextAlign.center,
            ),
          ],
          if (onDecline != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: onDecline,
                child: const Text('Can’t take this task'),
              ),
            ),
        ],
      ),
    );
  }
}
