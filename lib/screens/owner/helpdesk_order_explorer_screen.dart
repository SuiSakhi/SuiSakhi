import '../../services/workspace_callable.dart';
import 'dart:async';
import 'dart:typed_data';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/order_sorting.dart';
import '../../core/tailoring_order_stage.dart';
import '../../services/admin_order_updates.dart';
import '../../services/order_lifecycle_service.dart';
import '../../widgets/orders/order_instruction_media_links.dart';
import '../../widgets/orders/care_voice_note_link.dart';
import '../../widgets/orders/order_stage_progress.dart';
import '../../widgets/partner/partner_workflow_stage_summary.dart';

String _formatHelpdeskOrderReference(Object? value) {
  final reference = value?.toString().trim() ?? '';
  if (RegExp(r'^\d{12}$').hasMatch(reference)) {
    return '${reference.substring(0, 6)}-${reference.substring(6)}';
  }
  return reference;
}

class HelpdeskOrderExplorerScreen extends StatefulWidget {
  const HelpdeskOrderExplorerScreen({
    super.key,
    this.initialOrderType = 'all',
    this.initialStatusCategory = 'all',
    this.initialOrderId,
  });

  final String initialOrderType;
  final String initialStatusCategory;
  final String? initialOrderId;

  @override
  State<HelpdeskOrderExplorerScreen> createState() =>
      _HelpdeskOrderExplorerScreenState();
}

class _HelpdeskOrderExplorerScreenState
    extends State<HelpdeskOrderExplorerScreen> {
  final _search = TextEditingController();
  List<Map<String, dynamic>> _orders = const [];
  bool _loading = true;
  String? _error;
  late final AdminOrderUpdates _updates;
  bool _requestInFlight = false;
  bool _refreshQueued = false;
  DateTime? _lastUpdated;
  bool _refreshFailed = false;
  late String _selectedOrderType;
  late String _selectedStatusCategory;
  String _selectedTailoringStage = 'all';
  String _selectedServiceStage = 'all';

  static const _orderTypes = [
    ('all', 'All services'),
    ('tailoring', 'Tailoring'),
    ('garment_care', 'Garment Care'),
    ('quick_care', 'Quick Care'),
    ('measurements', 'Measurements'),
    ('other', 'Other / brand'),
  ];
  static const _statusCategories = [
    ('all', 'All statuses'),
    ('active', 'Active'),
    ('pending_routing', 'Pending routing'),
    ('new_waiting', 'New / waiting'),
    ('offered', 'Offered / assigned'),
    ('awaiting_customer', 'Awaiting customer'),
    ('accepted', 'Accepted'),
    ('in_progress', 'In progress'),
    ('awaiting_delivery', 'Awaiting delivery'),
    ('needs_admin', 'Needs Admin'),
    ('completed', 'Completed'),
    ('cancelled', 'Cancelled'),
    ('other', 'Other status'),
  ];

  @override
  void initState() {
    super.initState();
    _selectedOrderType =
        _orderTypes.any((type) => type.$1 == widget.initialOrderType)
        ? widget.initialOrderType
        : 'all';
    _selectedStatusCategory =
        _statusCategories.any(
          (category) => category.$1 == widget.initialStatusCategory,
        )
        ? widget.initialStatusCategory
        : 'all';
    _loadOrders();
    _updates = AdminOrderUpdates(() => _loadOrders(background: true))..start();
  }

  @override
  void dispose() {
    _updates.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadOrders({bool background = false}) async {
    if (_requestInFlight) {
      _refreshQueued = true;
      return;
    }
    _requestInFlight = true;
    if (!background) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final result = await _callListHelpdeskOrders();
      final payload = Map<String, dynamic>.from(result.data as Map);
      final orders =
          (payload['orders'] as List<dynamic>? ?? const [])
              .whereType<Map>()
              .map((order) => Map<String, dynamic>.from(order))
              .toList()
            ..sort(compareOrderMapsNewestFirst);
      if (!mounted) return;
      setState(() {
        _orders = orders;
        _loading = false;
        _lastUpdated = DateTime.now();
        _refreshFailed = false;
      });
    } on FirebaseFunctionsException catch (error) {
      if (!mounted) return;
      if (background) {
        setState(() => _refreshFailed = true);
        return;
      }
      setState(() {
        _loading = false;
        _error = switch (error.code) {
          'permission-denied' =>
            'Configured Helpdesk access is required to view customer orders.',
          'unauthenticated' =>
            'SuiSakhi could not verify your app session. Sign in again inside the app, then retry.',
          _ => 'Could not load orders. ${error.message ?? 'Please retry.'}',
        };
      });
    } catch (_) {
      if (!mounted) return;
      if (background) {
        setState(() => _refreshFailed = true);
        return;
      }
      setState(() {
        _loading = false;
        _error = 'Could not load orders. Please retry.';
      });
    } finally {
      _requestInFlight = false;
      if (mounted && _refreshQueued) {
        _refreshQueued = false;
        _loadOrders(background: true);
      }
    }
  }

  Future<dynamic> _callListHelpdeskOrders() async {
    Future<dynamic> call() => WorkspaceCallable.call(
      'listHelpdeskOrders',
      <String, dynamic>{'limit': 500},
    );

    try {
      return await call();
    } on FirebaseFunctionsException catch (error) {
      if (error.code != 'unauthenticated') rethrow;
      final auth = FirebaseAuth.instance;
      var user = auth.currentUser;
      user ??= await auth.authStateChanges().first.timeout(
        const Duration(seconds: 5),
        onTimeout: () => null,
      );
      if (user == null) rethrow;
      await user.getIdToken(true);
      return call();
    }
  }

  List<Map<String, dynamic>> get _ordersForSelectedType =>
      _selectedOrderType == 'all'
      ? _orders
      : _orders
            .where((order) => order['orderType'] == _selectedOrderType)
            .toList(growable: false);

  bool _matchesSearch(Map<String, dynamic> order, String query) {
    if (query.isEmpty) return true;
    final normalizedQuery = query.replaceAll(RegExp(r'[^a-z0-9]'), '');
    final searchable = [
      order['orderNumber'],
      order['orderId'],
      order['customerName'],
      order['customerUid'],
      order['summary'],
      order['status'],
      order['orderType'],
      order['assignmentStatus'],
      order['workflowStatus'],
      order['orderStatus'],
      order['measurementStatus'],
      order['servicePincode'],
      order['deliveryAddress'],
    ].join(' ').toLowerCase();
    final normalizedSearchable = searchable.replaceAll(
      RegExp(r'[^a-z0-9]'),
      '',
    );
    return searchable.contains(query) ||
        (normalizedQuery.isNotEmpty &&
            normalizedSearchable.contains(normalizedQuery));
  }

  List<Map<String, dynamic>> get _searchedOrders {
    final result = _ordersForSelectedType;
    final query = _search.text.trim().toLowerCase();
    if (query.isEmpty) return result.toList(growable: false);
    return result.where((order) => _matchesSearch(order, query)).toList();
  }

  List<Map<String, dynamic>> get _filteredOrders {
    final orders = _searchedOrders;
    return orders
        .where((order) {
          final initialOrderId = widget.initialOrderId?.trim() ?? '';
          if (initialOrderId.isNotEmpty &&
              order['orderId']?.toString() != initialOrderId) {
            return false;
          }
          if (_selectedStatusCategory != 'all' &&
              !_matchesStatusCategory(order, _selectedStatusCategory)) {
            return false;
          }
          if (_selectedOrderType == 'tailoring') {
            return _selectedTailoringStage == 'all' ||
                _matchesTailoringStage(order, _selectedTailoringStage);
          }
          return _selectedServiceStage == 'all' ||
              _matchesServiceStage(
                order,
                _selectedOrderType,
                _selectedServiceStage,
              );
        })
        .toList(growable: false);
  }

  bool _matchesServiceStage(
    Map<String, dynamic> order,
    String orderType,
    String stageKey,
  ) {
    if (orderType == 'all' || order['orderType'] != orderType) return false;
    if (_orderStatusCategory(order) == 'cancelled') return false;
    final stageIndex = int.tryParse(stageKey.replaceFirst('stage_', ''));
    if (stageIndex == null) return false;
    return _progressForOrder(order).step == stageIndex;
  }

  bool _matchesTailoringStage(Map<String, dynamic> order, String stage) =>
      order['orderType'] == 'tailoring' && tailoringOrderStage(order) == stage;

  List<PartnerWorkflowStage> _tailoringStages() {
    final tailoring = _searchedOrders
        .where((order) => order['orderType'] == 'tailoring')
        .toList(growable: false);
    int count(String key) => tailoring
        .where((order) => key == 'all' || _matchesTailoringStage(order, key))
        .length;
    return [
      PartnerWorkflowStage(
        key: 'all',
        label: 'All tailoring',
        count: count('all'),
        icon: Icons.grid_view_rounded,
        color: const Color(0xFFB0005A),
      ),
      PartnerWorkflowStage(
        key: 'routing',
        label: 'Waiting for routing',
        count: count('routing'),
        icon: Icons.schedule_rounded,
        color: const Color(0xFFF5A623),
      ),
      PartnerWorkflowStage(
        key: 'offered',
        label: 'Offered to Tailor',
        count: count('offered'),
        icon: Icons.mark_email_unread_outlined,
        color: const Color(0xFFFF9800),
      ),
      PartnerWorkflowStage(
        key: 'accepted',
        label: 'Accepted · customer review',
        count: count('accepted'),
        icon: Icons.fact_check_outlined,
        color: const Color(0xFF2196F3),
      ),
      PartnerWorkflowStage(
        key: 'measurement',
        label: 'Measurement',
        count: count('measurement'),
        icon: Icons.straighten_rounded,
        color: const Color(0xFF795548),
      ),
      PartnerWorkflowStage(
        key: 'pickup',
        label: 'Pickup pending',
        count: count('pickup'),
        icon: Icons.shopping_bag_outlined,
        color: const Color(0xFF00BCD4),
      ),
      PartnerWorkflowStage(
        key: 'collected',
        label: 'Collected from customer',
        count: count('collected'),
        icon: Icons.checkroom_outlined,
        color: const Color(0xFF3F51B5),
      ),
      PartnerWorkflowStage(
        key: 'atTailor',
        label: 'At Tailor',
        count: count('atTailor'),
        icon: Icons.checkroom_outlined,
        color: const Color(0xFF3F51B5),
      ),
      PartnerWorkflowStage(
        key: 'stitching',
        label: 'Stitching',
        count: count('stitching'),
        icon: Icons.content_cut_rounded,
        color: const Color(0xFF2196F3),
      ),
      PartnerWorkflowStage(
        key: 'quality',
        label: 'Quality check',
        count: count('quality'),
        icon: Icons.fact_check_rounded,
        color: const Color(0xFFFF5722),
      ),
      PartnerWorkflowStage(
        key: 'qcPassed',
        label: 'QC passed',
        count: count('qcPassed'),
        icon: Icons.verified_outlined,
        color: const Color(0xFF4CAF50),
      ),
      PartnerWorkflowStage(
        key: 'payment',
        label: 'Payment pending',
        count: count('payment'),
        icon: Icons.payments_outlined,
        color: const Color(0xFFE91E63),
      ),
      PartnerWorkflowStage(
        key: 'ready',
        label: 'Ready for delivery',
        count: count('ready'),
        icon: Icons.inventory_2_outlined,
        color: const Color(0xFF9C27B0),
      ),
      PartnerWorkflowStage(
        key: 'deliveryAssigned',
        label: 'Delivery assigned',
        count: count('deliveryAssigned'),
        icon: Icons.assignment_ind_outlined,
        color: const Color(0xFF00BCD4),
      ),
      PartnerWorkflowStage(
        key: 'withPartner',
        label: 'Delivery in progress',
        count: count('withPartner'),
        icon: Icons.local_shipping_outlined,
        color: const Color(0xFF00BCD4),
      ),
      PartnerWorkflowStage(
        key: 'cancelled',
        label: 'Cancelled',
        count: count('cancelled'),
        icon: Icons.cancel_outlined,
        color: const Color(0xFF777286),
      ),
      PartnerWorkflowStage(
        key: 'other',
        label: 'Other status',
        count: count('other'),
        icon: Icons.help_outline_rounded,
        color: const Color(0xFF777286),
      ),
      PartnerWorkflowStage(
        key: 'delivered',
        label: 'Delivered',
        count: count('delivered'),
        icon: Icons.task_alt_rounded,
        color: const Color(0xFF4CAF50),
      ),
    ];
  }

  List<String> _serviceProgressLabels(String orderType) => switch (orderType) {
    'garment_care' => const [
      'New',
      'Pickup',
      'Care',
      'Return / delivery',
      'Complete',
    ],
    'quick_care' => const [
      'Request',
      'Accepted',
      'In service',
      'Customer / payment',
      'Delivery',
      'Closed',
    ],
    'measurements' => const ['Assigned', 'Scheduled', 'Visit', 'Submitted'],
    _ => const [
      'New',
      'Accepted',
      'In progress',
      'Awaiting delivery',
      'Complete',
    ],
  };

  List<PartnerWorkflowStage> _serviceStages(String orderType) {
    final serviceOrders = _searchedOrders
        .where((order) => order['orderType'] == orderType)
        .toList(growable: false);
    final labels = _serviceProgressLabels(orderType);
    const icons = [
      Icons.fiber_new_rounded,
      Icons.assignment_turned_in_outlined,
      Icons.work_outline_rounded,
      Icons.local_shipping_outlined,
      Icons.task_alt_rounded,
    ];
    const colors = [
      Color(0xFFB0005A),
      Color(0xFFFF9800),
      Color(0xFF2196F3),
      Color(0xFF00ACC1),
      Color(0xFF4CAF50),
    ];
    final total = serviceOrders.length;
    return [
      PartnerWorkflowStage(
        key: 'all',
        label: switch (orderType) {
          'garment_care' => 'All care orders',
          'quick_care' => 'All Quick Care',
          'measurements' => 'All measurements',
          _ => 'All other orders',
        },
        count: total,
        icon: Icons.grid_view_rounded,
        color: const Color(0xFFB0005A),
      ),
      for (var index = 0; index < labels.length; index++)
        PartnerWorkflowStage(
          key: 'stage_$index',
          label: labels[index],
          count: serviceOrders
              .where(
                (order) =>
                    _orderStatusCategory(order) != 'cancelled' &&
                    _progressForOrder(order).step == index,
              )
              .length,
          icon: icons[index % icons.length],
          color: colors[index % colors.length],
        ),
    ];
  }

  bool _matchesStatusCategory(Map<String, dynamic> order, String category) {
    if (category == 'active') {
      return !const {
        'completed',
        'cancelled',
      }.contains(_orderStatusCategory(order));
    }
    if (category == 'pending_routing') {
      if (order['needsRouting'] is bool) return order['needsRouting'] == true;
      return const {
        'new_waiting',
        'offered',
        'awaiting_delivery',
        'needs_admin',
      }.contains(_orderStatusCategory(order));
    }
    return _orderStatusCategory(order) == category;
  }

  String _orderStatusCategory(Map<String, dynamic> order) {
    String normalize(Object? value) => (value ?? '')
        .toString()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]'), '');

    final type = (order['orderType'] ?? 'other').toString();
    final assignment = normalize(order['assignmentStatus']);
    final workflow = normalize(order['workflowStatus']);
    final orderStatus = normalize(order['orderStatus']);
    final status = normalize(order['status']);
    final payment = normalize(order['paymentStatus']);
    final measurement = normalize(order['measurementStatus']);
    final submission = normalize(order['measurementSubmissionStatus']);
    final states = [
      assignment,
      workflow,
      orderStatus,
      status,
      payment,
      measurement,
      submission,
    ].where((value) => value.isNotEmpty).toSet();
    bool hasAny(Set<String> values) =>
        states.any((state) => values.any((value) => state.contains(value)));

    if (hasAny({'cancelled', 'canceled', 'rejected', 'failed'})) {
      return 'cancelled';
    }

    if (type == 'tailoring') {
      final productionAssignment = order['assignmentVersion'] == 'v1';
      final outbound = normalize(order['outboundHandoverStatus']);
      final explicitlyDelivered =
          outbound == 'delivered' || order['deliveredAt'] != null;
      if (explicitlyDelivered ||
          (!productionAssignment &&
              hasAny({
                'completed',
                'servicecompleted',
                'delivered',
                'closed',
                'resolved',
                'returned',
              }))) {
        return 'completed';
      }
      if (assignment == 'needsadminfollowup') return 'needs_admin';
      if (assignment == 'awaitingcustomerdecision' ||
          (orderStatus == 'readyforpickup' && payment != 'fullypaid')) {
        return 'awaiting_customer';
      }
      if (assignment == 'offered') return 'offered';
      if (assignment == 'searching' ||
          assignment == 'queuedfordispatch' ||
          assignment == 'reassigning') {
        return 'new_waiting';
      }
      if (assignment == 'finalized') {
        if (outbound == 'intransit' ||
            hasAny({'readyforpickup', 'awaitingdelivery', 'outfordelivery'})) {
          return 'awaiting_delivery';
        }
        if (hasAny({
          'inprogress',
          'inproduction',
          'processing',
          'institching',
          'qcpending',
          'qcpassed',
        })) {
          return 'in_progress';
        }
        return 'accepted';
      }
    }

    if (hasAny({
      'completed',
      'servicecompleted',
      'delivered',
      'closed',
      'resolved',
      'returned',
    })) {
      return 'completed';
    }

    if (type == 'garment_care') {
      if (hasAny({
        'customeractionrequired',
        'awaitingpayment',
        'awaitingconsent',
      })) {
        return 'awaiting_customer';
      }
      if (hasAny({'awaitingdelivery', 'partiallydelivered'})) {
        return 'awaiting_delivery';
      }
      if (hasAny({
        'partnerassignment',
        'awaitingnextservice',
        'returnpending',
        'open',
        'queued',
      })) {
        return 'new_waiting';
      }
    }

    if (type == 'quick_care') {
      if (hasAny({
        'awaitingcustomerapproval',
        'paymentpending',
        'customerdecision',
      })) {
        return 'awaiting_customer';
      }
      if (hasAny({'inprogress', 'paused', 'processing'})) return 'in_progress';
      if (assignment == 'accepted' || workflow == 'accepted') return 'accepted';
      if (hasAny({'partnerassigned', 'offered', 'assigned'})) return 'offered';
      if (hasAny({'requestsubmitted', 'searching', 'queued', 'new'})) {
        return 'new_waiting';
      }
    }

    if (type == 'measurements') {
      if (hasAny({
        'awaitingcustomer',
        'customeractionrequired',
        'awaitingpayment',
      })) {
        return 'awaiting_customer';
      }
      if (measurement == 'completed' || submission == 'completed') {
        return 'completed';
      }
      if (hasAny({
        'appointment_scheduled',
        'appointmentscheduled',
        'partnercompleted',
      })) {
        return 'accepted';
      }
      if (hasAny({
        'awaitingarrangement',
        'awaitingappointment',
        'notstarted',
        'searching',
        'new',
      })) {
        return 'new_waiting';
      }
    }

    if (hasAny({'needsadminfollowup', 'needsadmin'})) return 'needs_admin';
    if (hasAny({
      'awaitingcustomer',
      'customeractionrequired',
      'awaitingpayment',
      'pendingpayment',
    })) {
      return 'awaiting_customer';
    }
    if (hasAny({'awaitingdelivery', 'partiallydelivered', 'readyforpickup'})) {
      return 'awaiting_delivery';
    }
    if (hasAny({'offered', 'assigned', 'partnerassigned'})) return 'offered';
    if (hasAny({'accepted'})) return 'accepted';
    if (hasAny({'inprogress', 'processing', 'paused'})) return 'in_progress';
    if (hasAny({
      'searching',
      'queued',
      'pending',
      'open',
      'new',
      'requestsubmitted',
    })) {
      return 'new_waiting';
    }

    return 'other';
  }

  String _statusCategoryLabel(Map<String, dynamic> order) =>
      switch (_orderStatusCategory(order)) {
        'new_waiting' => 'New / waiting',
        'offered' => 'Offered / assigned',
        'awaiting_customer' => 'Awaiting customer',
        'accepted' => 'Accepted',
        'in_progress' => 'In progress',
        'awaiting_delivery' => 'Awaiting delivery',
        'needs_admin' => 'Needs Admin',
        'completed' => 'Completed',
        'cancelled' => 'Cancelled',
        _ => 'Other status',
      };

  ({List<String> stages, int step}) _progressForOrder(
    Map<String, dynamic> order,
  ) {
    final category = _orderStatusCategory(order);
    final type = order['orderType']?.toString() ?? '';
    if (type == 'tailoring') {
      final stage = tailoringOrderStage(order);
      return (
        stages: const [
          'Routing',
          'Offer',
          'Review',
          'Measure',
          'Pickup',
          'Tailor',
          'Stitch',
          'QC',
          'Return',
          'Done',
        ],
        step: switch (stage) {
          'offered' => 1,
          'accepted' || 'payment' => 2,
          'measurement' => 3,
          'pickup' => 4,
          'collected' || 'atTailor' => 5,
          'stitching' => 6,
          'quality' || 'qcPassed' => 7,
          'ready' || 'deliveryAssigned' || 'withPartner' => 8,
          'delivered' => 9,
          _ => 0,
        },
      );
    }
    if (type == 'garment_care') {
      return (
        stages: const ['New', 'Pickup', 'Care', 'Return', 'Complete'],
        step: switch (category) {
          'new_waiting' => 0,
          'offered' || 'accepted' => 1,
          'in_progress' || 'awaiting_customer' => 2,
          'awaiting_delivery' => 3,
          'completed' => 4,
          'needs_admin' => 2,
          _ => 0,
        },
      );
    }
    if (type == 'quick_care') {
      return (
        stages: const [
          'Request',
          'Accepted',
          'In service',
          'Customer / payment',
          'Delivery',
          'Closed',
        ],
        step: switch (category) {
          'new_waiting' => 0,
          'offered' || 'accepted' => 1,
          'in_progress' || 'needs_admin' => 2,
          'awaiting_customer' => 3,
          'awaiting_delivery' => 4,
          'completed' => 5,
          _ => 0,
        },
      );
    }
    if (type == 'measurements') {
      return (
        stages: const ['Assigned', 'Scheduled', 'Visit', 'Submitted'],
        step: switch (category) {
          'new_waiting' || 'offered' => 0,
          'accepted' => 1,
          'in_progress' || 'awaiting_customer' || 'needs_admin' => 2,
          'completed' => 3,
          _ => 0,
        },
      );
    }
    return (
      stages: const [
        'New',
        'Accepted',
        'In progress',
        'Awaiting delivery',
        'Complete',
      ],
      step: switch (category) {
        'new_waiting' || 'offered' => 0,
        'accepted' => 1,
        'in_progress' || 'awaiting_customer' => 2,
        'awaiting_delivery' => 3,
        'completed' => 4,
        _ => 0,
      },
    );
  }

  int _statusCategoryCount(String category) => _searchedOrders.where((order) {
    if (category == 'all') return true;
    return _matchesStatusCategory(order, category);
  }).length;

  int _orderTypeCount(String type) {
    final query = _search.text.trim().toLowerCase();
    return _orders.where((order) {
      if (type != 'all' && order['orderType'] != type) return false;
      if (!_matchesSearch(order, query)) return false;
      return _selectedStatusCategory == 'all' ||
          _matchesStatusCategory(order, _selectedStatusCategory);
    }).length;
  }

  String _ordersTitle() {
    if (_selectedOrderType == 'tailoring' && _selectedTailoringStage != 'all') {
      final stage = _tailoringStages().firstWhere(
        (item) => item.key == _selectedTailoringStage,
      );
      return 'Tailoring · ${stage.label}';
    }
    if (_selectedOrderType != 'all' &&
        _selectedOrderType != 'tailoring' &&
        _selectedServiceStage != 'all') {
      final stage = _serviceStages(
        _selectedOrderType,
      ).firstWhere((item) => item.key == _selectedServiceStage);
      return '${_typeLabel(_selectedOrderType)} · ${stage.label}';
    }
    final typeLabel = switch (_selectedOrderType) {
      'tailoring' => 'Tailoring orders',
      'garment_care' => 'Garment Care orders',
      'quick_care' => 'Quick Care orders',
      'measurements' => 'Measurement orders',
      'other' => 'Other / brand orders',
      _ => 'All customer orders',
    };
    if (_selectedStatusCategory == 'all') return typeLabel;
    final statusLabel = _statusCategories
        .firstWhere((category) => category.$1 == _selectedStatusCategory)
        .$2;
    return _selectedOrderType == 'all'
        ? '$statusLabel · all services'
        : '$typeLabel · $statusLabel';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF8F6FC),
    appBar: AppBar(
      title: Text(_ordersTitle()),
      backgroundColor: const Color(0xFFF8F6FC),
      actions: [
        IconButton(
          tooltip: 'Refresh orders',
          onPressed: _loadOrders,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    ),
    body: RefreshIndicator(
      onRefresh: _loadOrders,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Search order, customer or service',
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
          ),
          if (_lastUpdated != null)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: Text(
                  _refreshFailed
                      ? 'Live refresh failed · Last updated ${TimeOfDay.fromDateTime(_lastUpdated!).format(context)}'
                      : 'Automatic updates · Last updated ${TimeOfDay.fromDateTime(_lastUpdated!).format(context)}',
                  style: TextStyle(
                    color: _refreshFailed
                        ? Colors.orange.shade800
                        : Colors.grey.shade700,
                  ),
                ),
              ),
            ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 52,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                scrollDirection: Axis.horizontal,
                itemCount: _orderTypes.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final type = _orderTypes[index];
                  final count = _orderTypeCount(type.$1);
                  return ChoiceChip(
                    selected: _selectedOrderType == type.$1,
                    onSelected: (_) => setState(() {
                      _selectedOrderType = type.$1;
                      _selectedTailoringStage = 'all';
                      _selectedServiceStage = 'all';
                    }),
                    label: Text('${type.$2} ($count)'),
                  );
                },
              ),
            ),
          ),
          if (_selectedOrderType == 'tailoring')
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: PartnerWorkflowStageSummary(
                  title: 'Tailoring order progress',
                  stages: _tailoringStages(),
                  selectedStage: _selectedTailoringStage,
                  compact: true,
                  compactTileHeight: 74,
                  onStageSelected: (stage) => setState(() {
                    _selectedTailoringStage = stage;
                    _selectedStatusCategory = 'all';
                  }),
                ),
              ),
            ),
          if (_selectedOrderType != 'all' && _selectedOrderType != 'tailoring')
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: PartnerWorkflowStageSummary(
                  title: switch (_selectedOrderType) {
                    'garment_care' => 'Garment Care order progress',
                    'quick_care' => 'Quick Care order progress',
                    'measurements' => 'Measurement order progress',
                    _ => 'Other / brand order progress',
                  },
                  stages: _serviceStages(_selectedOrderType),
                  selectedStage: _selectedServiceStage,
                  compact: true,
                  compactTileHeight: 74,
                  onStageSelected: (stage) => setState(() {
                    _selectedServiceStage = stage;
                    _selectedTailoringStage = 'all';
                    _selectedStatusCategory = 'all';
                  }),
                ),
              ),
            ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 52,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                scrollDirection: Axis.horizontal,
                itemCount: _statusCategories.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final category = _statusCategories[index];
                  return ChoiceChip(
                    selected: _selectedStatusCategory == category.$1,
                    onSelected: (_) => setState(() {
                      _selectedStatusCategory = category.$1;
                      _selectedTailoringStage = 'all';
                      _selectedServiceStage = 'all';
                    }),
                    label: Text(
                      '${category.$2} (${_statusCategoryCount(category.$1)})',
                    ),
                  );
                },
              ),
            ),
          ),
          _buildOrders(context),
        ],
      ),
    ),
  );

  Widget _buildOrders(BuildContext context) {
    if (_loading) {
      return const SliverFillRemaining(
        hasScrollBody: false,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_error!, textAlign: TextAlign.center),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _loadOrders,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final orders = _filteredOrders;
    if (orders.isEmpty) {
      return const SliverFillRemaining(
        hasScrollBody: false,
        child: Center(child: Text('No matching orders found.')),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      sliver: SliverList(
        delegate: SliverChildBuilderDelegate((context, index) {
          final order = orders[index];
          final type = _typeLabel(order['orderType']?.toString() ?? '');
          final id = order['orderId']?.toString() ?? '';
          final paymentFollowup =
              order['orderType'] == 'quick_care' &&
              _needsQuickCarePaymentFollowup(order);
          final tailoringPaymentDue =
              order['orderType'] == 'tailoring' &&
              ((order['assignmentStatus'] == 'awaiting_customer_decision' &&
                      order['paymentStatus'] == 'pending_payment') ||
                  (order['orderStatus'] == 'readyForPickup' &&
                      order['paymentStatus'] != 'fullyPaid'));
          final expectedAt = DateTime.tryParse(
            (order['expectedCompletionAt'] ?? '').toString(),
          );
          final servicePincode = (order['servicePincode'] ?? '').toString();
          final balanceAmount = order['balanceAmount'] is num
              ? (order['balanceAmount'] as num).toDouble()
              : 0.0;
          final advanceAmount = order['advanceAmount'] is num
              ? (order['advanceAmount'] as num).toDouble()
              : 0.0;
          final paymentDueAmount =
              order['assignmentStatus'] == 'awaiting_customer_decision'
              ? advanceAmount
              : balanceAmount;
          final statusText = paymentFollowup || tailoringPaymentDue
              ? 'Payment pending${tailoringPaymentDue && paymentDueAmount > 0 ? ' · ₹${paymentDueAmount.toStringAsFixed(0)}' : ''}'
              : order['orderType'] == 'tailoring'
              ? tailoringOrderStageLabels[tailoringOrderStage(order)] ??
                    'Other status'
              : _statusCategoryLabel(order);
          final assignmentStatus = (order['assignmentStatus'] ?? '').toString();
          final routedPartnerName = (order['routedPartnerName'] ?? '')
              .toString()
              .trim();
          final measurementPartnerName = (order['measurementPartnerName'] ?? '')
              .toString()
              .trim();
          final pickupPartnerName = (order['pickupPartnerName'] ?? '')
              .toString()
              .trim();
          final deliveryPartnerName = (order['deliveryPartnerName'] ?? '')
              .toString()
              .trim();
          final routingParts = <String>[];
          if (assignmentStatus == 'offered') {
            routingParts.add(
              'Offer sent to ${routedPartnerName.isEmpty ? 'Tailor partner' : routedPartnerName}',
            );
          } else if (routedPartnerName.isNotEmpty) {
            routingParts.add('Tailor · $routedPartnerName');
          }
          if (measurementPartnerName.isNotEmpty) {
            routingParts.add('Measurement · $measurementPartnerName');
          }
          if (pickupPartnerName.isNotEmpty) {
            routingParts.add('Pickup / delivery · $pickupPartnerName');
          }
          if (deliveryPartnerName.isNotEmpty) {
            routingParts.add('Return delivery · $deliveryPartnerName');
          }
          final routingText = routingParts.join('  •  ');
          final progress = _progressForOrder(order);
          return Card(
            color: Colors.white,
            margin: const EdgeInsets.only(bottom: 6),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 3,
              ),
              leading: CircleAvatar(
                radius: 21,
                backgroundColor: const Color(0xFFEFE7FA),
                child: Icon(
                  _typeIcon(order['orderType']?.toString() ?? ''),
                  color: const Color(0xFF5B35D5),
                ),
              ),
              title: Text(
                order['summary']?.toString().trim().isNotEmpty == true
                    ? order['summary'].toString()
                    : '$type order',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$type · ${order['customerName'] ?? 'Customer'}\n'
                      '${_formatHelpdeskOrderReference(order['orderNumber'] ?? id)} · $statusText'
                      '${servicePincode.isEmpty ? '' : ' · PIN $servicePincode'}'
                      '${expectedAt == null ? '' : ' · target ${expectedAt.day}/${expectedAt.month}/${expectedAt.year}'}',
                      style: const TextStyle(
                        fontSize: 14,
                        height: 1.2,
                        color: Color(0xFF777286),
                      ),
                    ),
                    if (routingText.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          routingText,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: assignmentStatus == 'offered'
                                ? const Color(0xFFB0005A)
                                : const Color(0xFF456B4A),
                          ),
                        ),
                      ),
                    if (order['orderType'] != 'tailoring' ||
                        ![
                          'cancelled',
                          'other',
                        ].contains(tailoringOrderStage(order)))
                      OrderStageProgress(
                        stages: progress.stages,
                        currentStep: progress.step,
                      ),
                  ],
                ),
              ),
              isThreeLine: true,
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () async {
                await showHelpdeskOrderDetails(
                  context,
                  orderId: id,
                  orderType: order['orderType']?.toString() ?? '',
                );
                if (mounted) _loadOrders();
              },
            ),
          );
        }, childCount: orders.length),
      ),
    );
  }
}

String _typeLabel(String value) => switch (value) {
  'garment_care' => 'Garment Care',
  'quick_care' => 'Quick Care',
  'tailoring' => 'Tailoring',
  'measurements' => 'Measurements',
  _ => 'Other service',
};

IconData _typeIcon(String value) => switch (value) {
  'garment_care' => Icons.local_laundry_service_outlined,
  'quick_care' => Icons.home_repair_service_outlined,
  'tailoring' => Icons.design_services_outlined,
  _ => Icons.receipt_long_outlined,
};

Future<void> showHelpdeskOrderDetails(
  BuildContext context, {
  required String orderId,
  required String orderType,
}) async {
  try {
    final result = await WorkspaceCallable.call(
      'getHelpdeskOrderDetails',
      <String, dynamic>{'orderId': orderId, 'orderType': orderType},
    );
    final data = Map<String, dynamic>.from(result.data as Map);
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => _HelpdeskOrderDetailsSheet(
        orderId: orderId,
        orderType: orderType,
        data: data,
      ),
    );
  } on FirebaseFunctionsException catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(error.message ?? 'Could not load order details.')),
    );
  } catch (_) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Could not load order details. Please retry.'),
      ),
    );
  }
}

class _HelpdeskOrderDetailsSheet extends StatefulWidget {
  const _HelpdeskOrderDetailsSheet({
    required this.orderId,
    required this.orderType,
    required this.data,
  });

  final String orderId;
  final String orderType;
  final Map<String, dynamic> data;

  @override
  State<_HelpdeskOrderDetailsSheet> createState() =>
      _HelpdeskOrderDetailsSheetState();
}

class _HelpdeskOrderDetailsSheetState
    extends State<_HelpdeskOrderDetailsSheet> {
  bool _cancelling = false;
  bool _assigning = false;
  bool _reviewingCancellationFee = false;
  late Map<String, dynamic> _data;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
  _orderSubscription;
  Timer? _detailDebounce;
  bool _refreshingDetails = false;
  bool _detailsQueued = false;

  @override
  void initState() {
    super.initState();
    _data = widget.data;
    if (widget.orderType == 'tailoring') {
      _orderSubscription = FirebaseFirestore.instance
          .collection('orders')
          .doc(widget.orderId)
          .snapshots(includeMetadataChanges: true)
          .listen((snapshot) {
            if (snapshot.metadata.isFromCache ||
                snapshot.metadata.hasPendingWrites) {
              return;
            }
            _detailDebounce?.cancel();
            _detailDebounce = Timer(
              const Duration(seconds: 2),
              _refreshDetails,
            );
          }, onError: (Object _) {});
    }
  }

  Future<void> _refreshDetails() async {
    if (!mounted) return;
    if (_refreshingDetails) {
      _detailsQueued = true;
      return;
    }
    _refreshingDetails = true;
    try {
      final result = await WorkspaceCallable.call(
        'getHelpdeskOrderDetails',
        <String, dynamic>{
          'orderId': widget.orderId,
          'orderType': widget.orderType,
        },
      );
      if (mounted) {
        setState(() => _data = Map<String, dynamic>.from(result.data as Map));
      }
    } catch (_) {
      // Keep the last successful history visible if a refresh fails.
    } finally {
      _refreshingDetails = false;
      if (mounted && _detailsQueued) {
        _detailsQueued = false;
        _refreshDetails();
      }
    }
  }

  @override
  void dispose() {
    _detailDebounce?.cancel();
    final subscription = _orderSubscription;
    if (subscription != null) unawaited(subscription.cancel());
    super.dispose();
  }

  Future<void> _assignQuickCarePartner() async {
    setState(() => _assigning = true);
    try {
      final result = await WorkspaceCallable.call(
        'getQuickCareAssignmentCandidates',
        <String, dynamic>{'orderId': widget.orderId},
      );
      final payload = Map<String, dynamic>.from(result.data as Map);
      final candidates = (payload['candidates'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((candidate) => Map<String, dynamic>.from(candidate))
          .toList();
      if (!mounted) return;
      setState(() => _assigning = false);
      if (candidates.isEmpty) {
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('No QuickCare Partners found'),
            content: const Text(
              'There are no active, approved QuickCare Partner profiles yet. Check that a Partner profile is approved and operational.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Close'),
              ),
            ],
          ),
        );
        return;
      }
      final selected = await showModalBottomSheet<Map<String, dynamic>>(
        context: context,
        showDragHandle: true,
        useSafeArea: true,
        builder: (sheetContext) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                'Assign QuickCare Partner',
                style: Theme.of(sheetContext).textTheme.titleLarge,
              ),
            ),
            for (final candidate in candidates)
              Card(
                color: Colors.white,
                child: ListTile(
                  leading: const CircleAvatar(
                    child: Icon(Icons.home_repair_service_outlined),
                  ),
                  title: Text(
                    candidate['name']?.toString() ?? 'QuickCare Partner',
                  ),
                  subtitle: Text(
                    '${candidate['eligible'] == true ? 'Recommended · online' : (candidate['reasons'] as List<dynamic>? ?? const []).join(' · ')}\n'
                    'PINs: ${(candidate['serviceAreaPincodes'] as List<dynamic>? ?? const []).join(', ')} · '
                    'Skills: ${(candidate['capabilities'] as List<dynamic>? ?? const []).map((value) => value.toString().replaceFirst('doorstepServices.', '')).join(', ')}',
                  ),
                  isThreeLine: true,
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.pop(sheetContext, candidate),
                ),
              ),
          ],
        ),
      );
      if (selected == null || !mounted) return;
      final allowOverride = selected['eligible'] != true;
      if (allowOverride) {
        final reasons = (selected['reasons'] as List<dynamic>? ?? const [])
            .map((reason) => reason.toString())
            .join('\n');
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Assign this Partner anyway?'),
            content: Text(
              'This Partner does not match all current request settings:\n\n$reasons\n\nContinue with a manual Helpdesk assignment?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Go back'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Assign anyway'),
              ),
            ],
          ),
        );
        if (confirmed != true || !mounted) return;
      }
      setState(() => _assigning = true);
      await WorkspaceCallable.call('assignQuickCarePartner', <String, dynamic>{
        'orderId': widget.orderId,
        'partnerAccountId': selected['accountId'],
        'partnerProfileId': selected['profileId'],
        'allowOverride': allowOverride,
      });
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${selected['name'] ?? 'Partner'} assigned to the Quick Care request.',
          ),
        ),
      );
    } on FirebaseFunctionsException catch (error) {
      if (!mounted) return;
      setState(() => _assigning = false);
      final message = error.code == 'internal'
          ? 'Could not load the QuickCare Partner list. Please retry.'
          : error.message ?? 'Could not assign a Partner.';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    } catch (_) {
      if (!mounted) return;
      setState(() => _assigning = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not assign a Partner. Please retry.'),
        ),
      );
    }
  }

  Future<void> _cancelOrder() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cancel this Quick Care booking?'),
        content: const Text(
          'This records a cancellation with no cancellation fee. Any paid amount will be flagged for Helpdesk refund review; it will not be deleted from the audit history.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep order'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Cancel booking'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _cancelling = true);
    try {
      final result = await WorkspaceCallable.call(
        'cancelHelpdeskQuickCareOrder',
        <String, dynamic>{'orderId': widget.orderId},
      );
      final resultData = Map<String, dynamic>.from(result.data as Map);
      if (!mounted) return;
      final refundDue = (resultData['refundDue'] as num?)?.toDouble() ?? 0;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            refundDue > 0
                ? 'Booking cancelled with no fee. A ₹${refundDue.toStringAsFixed(0)} refund is flagged for review.'
                : 'Booking cancelled with no fee.',
          ),
        ),
      );
    } on FirebaseFunctionsException catch (error) {
      if (!mounted) return;
      setState(() => _cancelling = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message ?? 'Could not cancel booking.')),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _cancelling = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not cancel booking. Please retry.'),
        ),
      );
    }
  }

  Future<void> _reviewCancellationFee(double currentFee) async {
    final feeController = TextEditingController(
      text: currentFee.toStringAsFixed(2),
    );
    final reasonController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Review cancellation fee'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Set the approved fee. Enter 0 to waive it. The amount cannot exceed what the customer has paid.',
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: feeController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Approved cancellation fee (₹)',
                ),
                validator: (value) {
                  final amount = double.tryParse((value ?? '').trim());
                  return amount == null || amount < 0
                      ? 'Enter zero or a positive amount.'
                      : null;
                },
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: reasonController,
                maxLength: 500,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Review reason (required)',
                  alignLabelWithHint: true,
                ),
                validator: (value) => (value ?? '').trim().length < 5
                    ? 'Enter at least 5 characters.'
                    : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (!formKey.currentState!.validate()) return;
              Navigator.pop(dialogContext, <String, dynamic>{
                'amount': double.parse(feeController.text.trim()),
                'reason': reasonController.text.trim(),
              });
            },
            child: const Text('Save review'),
          ),
        ],
      ),
    );
    feeController.dispose();
    reasonController.dispose();
    if (result == null || !mounted) return;
    setState(() => _reviewingCancellationFee = true);
    try {
      final amount = result['amount'] as double;
      await WorkspaceCallable.call(
        'adjustOrderCancellationFee',
        <String, dynamic>{
          'orderId': widget.orderId,
          'adjustedFeeAmount': amount,
          'reason': result['reason'],
        },
      );
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            amount == 0
                ? 'Fee waived with a recorded reason. Refund is pending payment review.'
                : 'Cancellation fee review saved. Refund status is updated.',
          ),
        ),
      );
    } on FirebaseFunctionsException catch (error) {
      if (!mounted) return;
      setState(() => _reviewingCancellationFee = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message ?? 'Could not update this fee.')),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _reviewingCancellationFee = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not update this fee. Please retry.'),
        ),
      );
    }
  }

  Future<Map<String, dynamic>?> _chooseProductionPartner(
    List<Map<String, dynamic>> candidates, {
    required String title,
  }) => showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    builder: (sheetContext) => ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            title,
            style: Theme.of(sheetContext).textTheme.titleLarge,
          ),
        ),
        for (final candidate in candidates)
          Card(
            color: Colors.white,
            child: ListTile(
              leading: const CircleAvatar(
                child: Icon(Icons.local_shipping_outlined),
              ),
              title: Text(candidate['displayName']?.toString() ?? 'Partner'),
              subtitle: Text(
                '${_partnerTypeLabel(candidate['partnerType']?.toString() ?? '')} · '
                'PINs: ${(candidate['serviceAreaPincodes'] as List<dynamic>? ?? const []).join(', ')}',
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.pop(sheetContext, candidate),
            ),
          ),
      ],
    ),
  );

  String _partnerTypeLabel(String value) => switch (value) {
    'measurementPartner' => 'Measurement Partner',
    'deliveryPartner' => 'Delivery Partner',
    'tailor' => 'Tailor Partner',
    _ => 'SuiSakhi Partner',
  };

  Future<void> _assignProductionPartner({required bool inbound}) async {
    setState(() => _assigning = true);
    try {
      final candidateCallable = inbound
          ? 'getAdminInboundPickupCandidates'
          : 'getAdminOutboundHandoverCandidates';
      final candidatesResult = await WorkspaceCallable.call(
        candidateCallable,
        <String, dynamic>{'orderId': widget.orderId},
      );
      final payload = Map<String, dynamic>.from(candidatesResult.data as Map);
      final candidates = (payload['candidates'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((candidate) => Map<String, dynamic>.from(candidate))
          .toList(growable: false);
      if (!mounted) return;
      setState(() => _assigning = false);
      if (candidates.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No eligible partner is available for this order PIN.',
            ),
          ),
        );
        return;
      }
      final selected = await _chooseProductionPartner(
        candidates,
        title: inbound ? 'Assign pickup partner' : 'Assign delivery partner',
      );
      if (selected == null || !mounted) return;
      setState(() => _assigning = true);
      final endpoint = inbound
          ? 'assignInboundPickupPartner'
          : 'assignAdminOutboundHandoverPartner';
      await WorkspaceCallable.call(endpoint, <String, dynamic>{
        'orderId': widget.orderId,
        'accountId': selected['accountId'],
        'profileId': selected['profileId'],
        'partnerType': selected['partnerType'],
      });
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${selected['displayName'] ?? 'Partner'} assigned for ${inbound ? 'fabric pickup' : 'return delivery'}.',
          ),
        ),
      );
    } on FirebaseFunctionsException catch (error) {
      if (!mounted) return;
      setState(() => _assigning = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message ?? 'Could not assign Partner.')),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _assigning = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not assign Partner. Please retry.'),
        ),
      );
    }
  }

  Future<void> _assignMeasurementPartner() async {
    setState(() => _assigning = true);
    try {
      final candidates =
          await OrderLifecycleService.getAdminMeasurementPartnerCandidates(
            widget.orderId,
          );
      if (!mounted) return;
      setState(() => _assigning = false);
      if (candidates.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No online Measurement Partner is eligible for this order.',
            ),
          ),
        );
        return;
      }
      final selected = await _chooseProductionPartner(
        candidates,
        title: 'Assign Measurement Partner',
      );
      if (selected == null || !mounted) return;
      setState(() => _assigning = true);
      await OrderLifecycleService.assignAdminMeasurementPartner(
        orderId: widget.orderId,
        accountId: selected['accountId']?.toString() ?? '',
        profileId: selected['profileId']?.toString() ?? '',
      );
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${selected['displayName'] ?? 'Measurement Partner'} assigned. They will schedule a new appointment.',
          ),
        ),
      );
    } on FirebaseFunctionsException catch (error) {
      if (!mounted) return;
      setState(() => _assigning = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error.message ?? 'Could not assign Measurement Partner.',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _assigning = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not assign Measurement Partner. Please retry.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final canCancel = _data['canCancel'] == true;
    final isQuickCare = widget.orderType == 'quick_care';
    final order = _data['order'] is Map
        ? Map<String, dynamic>.from(_data['order'] as Map)
        : <String, dynamic>{};
    final customer = _data['customer'] is Map
        ? Map<String, dynamic>.from(_data['customer'] as Map)
        : <String, dynamic>{};
    final unavailableSections =
        (_data['unavailableSections'] as List<dynamic>? ?? const [])
            .map((section) {
              final name = section.toString();
              return name.startsWith('service_job_events:')
                  ? 'service job history'
                  : name.replaceAll('_', ' ');
            })
            .toSet()
            .toList(growable: false);
    final isProductionTailoring =
        widget.orderType == 'tailoring' && order['assignmentVersion'] == 'v1';
    final canAssignInbound =
        isProductionTailoring &&
        ['advancePaid', 'fullyPaid'].contains(order['paymentStatus']) &&
        [
          'awaiting_assignment',
          'assigned',
        ].contains(order['inboundPickupStatus']);
    final canAssignOutbound =
        isProductionTailoring &&
        order['status'] == 'readyForPickup' &&
        order['paymentStatus'] == 'fullyPaid' &&
        [
          'awaiting_assignment',
          'assigned',
        ].contains(order['outboundHandoverStatus']) &&
        order['outboundHandoverAcceptedAt'] == null;
    final canAssignMeasurement =
        isProductionTailoring &&
        ['advancePaid', 'fullyPaid'].contains(order['paymentStatus']) &&
        order['measurementStatus'] != 'completed' &&
        order['measurementSubmissionStatus'] != 'completed' &&
        ![
          'cancelled',
          'inStitching',
          'qcPending',
          'qcPassed',
          'readyForPickup',
          'outForDelivery',
          'delivered',
        ].contains(order['status']);
    final cancellationFeeAmount =
        (order['cancellationFeeAmount'] as num?)?.toDouble() ?? 0;
    final canReviewCancellationFee =
        widget.orderType == 'tailoring' &&
        [
          'cancelled',
          'canceled',
        ].contains(order['orderStatus'] ?? order['status']) &&
        cancellationFeeAmount > 0 &&
        order['cancellationFeeReviewStatus'] != 'reviewed';
    return Padding(
      padding: EdgeInsets.fromLTRB(
        18,
        8,
        18,
        MediaQuery.viewInsetsOf(context).bottom + 22,
      ),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: .82,
        maxChildSize: .95,
        minChildSize: .45,
        builder: (context, scrollController) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${_typeLabel(widget.orderType)} order',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                if (widget.orderType == 'tailoring')
                  IconButton(
                    tooltip: 'Refresh order history',
                    onPressed: _refreshDetails,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              'Reference · ${_formatHelpdeskOrderReference(_data['orderNumber'] ?? order['orderTrackingId'] ?? widget.orderId)}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: const Color(0xFF777286)),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: ListView(
                controller: scrollController,
                children: [
                  if (unavailableSections.isNotEmpty)
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF4DF),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        'Some details could not be loaded (${unavailableSections.join(', ')}). Available order details are shown. Close and reopen this order to retry.',
                        style: const TextStyle(color: Color(0xFF72551E)),
                      ),
                    ),
                  if (isQuickCare && order.isNotEmpty)
                    _QuickCareOverview(order: order, customer: customer),
                  if (widget.orderType == 'tailoring' &&
                      order['assignmentVersion'] == 'v1')
                    _TailoringRoutingOverview(
                      routing: _data['routing'] is Map
                          ? Map<String, dynamic>.from(_data['routing'] as Map)
                          : null,
                      order: order,
                    ),
                  if (widget.orderType == 'garment_care')
                    _GarmentCareOperationsTimeline(
                      serviceJobs:
                          (_data['serviceJobs'] as List<dynamic>? ?? const [])
                              .whereType<Map>()
                              .map((item) => Map<String, dynamic>.from(item))
                              .toList(growable: false),
                      history:
                          (_data['serviceJobHistory'] as List<dynamic>? ??
                                  const [])
                              .whereType<Map>()
                              .map((item) => Map<String, dynamic>.from(item))
                              .toList(growable: false),
                      shipments:
                          (_data['shipments'] as List<dynamic>? ?? const [])
                              .whereType<Map>()
                              .map((item) => Map<String, dynamic>.from(item))
                              .toList(growable: false),
                      invoices:
                          (_data['invoices'] as List<dynamic>? ?? const [])
                              .whereType<Map>()
                              .map((item) => Map<String, dynamic>.from(item))
                              .toList(growable: false),
                      custodyEvents:
                          (_data['custodyEvents'] as List<dynamic>? ?? const [])
                              .whereType<Map>()
                              .map((item) => Map<String, dynamic>.from(item))
                              .toList(growable: false),
                    ),
                  for (final key
                      in isQuickCare
                          ? const <String>[]
                          : [
                              'order',
                              'customer',
                              'items',
                              'deliveryGroups',
                              'serviceJobs',
                              'shipments',
                              'invoices',
                              'custodyEvents',
                            ])
                    if (_data[key] != null)
                      _DetailExpansion(
                        title: _detailLabel(key),
                        fieldName: key,
                        value: _data[key],
                        initiallyExpanded: key == 'order',
                      ),
                  if (isQuickCare)
                    _QuickCareHistorySection(
                      events: (_data['events'] as List<dynamic>? ?? const [])
                          .whereType<Map>()
                          .map((event) => Map<String, dynamic>.from(event))
                          .toList(),
                    ),
                  if (!isQuickCare && _data['events'] is List)
                    _CoreOrderHistorySection(
                      events: (_data['events'] as List<dynamic>)
                          .whereType<Map>()
                          .map((event) => Map<String, dynamic>.from(event))
                          .toList(),
                    ),
                  if (widget.orderType == 'quick_care' &&
                      ((_data['order'] as Map?)?['quickCareEvidence']
                                  as List<dynamic>?)
                              ?.isNotEmpty ==
                          true)
                    _QuickCareEvidenceSection(
                      evidence:
                          ((_data['order'] as Map)['quickCareEvidence']
                                  as List<dynamic>)
                              .whereType<Map>()
                              .map((item) => Map<String, dynamic>.from(item))
                              .toList(),
                    ),
                  if (!canCancel &&
                      (_data['cancelReason']?.toString().isNotEmpty ?? false))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        _data['cancelReason'].toString(),
                        style: const TextStyle(color: Color(0xFF777286)),
                      ),
                    ),
                ],
              ),
            ),
            if (canAssignMeasurement ||
                canAssignInbound ||
                canAssignOutbound) ...[
              if (canAssignMeasurement)
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _assigning ? null : _assignMeasurementPartner,
                    icon: const Icon(Icons.straighten_rounded),
                    label: const Text('Assign / change Measurement Partner'),
                  ),
                ),
              if (canAssignInbound)
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _assigning
                        ? null
                        : () => _assignProductionPartner(inbound: true),
                    icon: const Icon(Icons.shopping_bag_outlined),
                    label: const Text('Assign / change fabric pickup partner'),
                  ),
                ),
              if (canAssignOutbound)
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _assigning
                        ? null
                        : () => _assignProductionPartner(inbound: false),
                    icon: const Icon(Icons.local_shipping_outlined),
                    label: const Text('Assign / change delivery partner'),
                  ),
                ),
            ],
            if (canCancel)
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _cancelling ? null : _cancelOrder,
                  icon: _cancelling
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.cancel_outlined),
                  label: Text(
                    _cancelling ? 'Cancelling…' : 'Cancel Quick Care booking',
                  ),
                ),
              ),
            if (canReviewCancellationFee)
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _reviewingCancellationFee
                      ? null
                      : () => _reviewCancellationFee(cancellationFeeAmount),
                  icon: _reviewingCancellationFee
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.price_change_outlined),
                  label: Text(
                    _reviewingCancellationFee
                        ? 'Saving fee review…'
                        : 'Review / adjust cancellation fee',
                  ),
                ),
              ),
            if (widget.orderType == 'quick_care' &&
                (_data['order'] as Map?)?['quickCareWorkflowStatus'] !=
                    'completed' &&
                (_data['order'] as Map?)?['quickCareWorkflowStatus'] !=
                    'cancelled') ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _assigning ? null : _assignQuickCarePartner,
                  icon: _assigning
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.person_add_alt_1_outlined),
                  label: Text(
                    _assigning
                        ? 'Loading eligible Partners…'
                        : 'Assign / Reassign QuickCare Partner',
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String _detailLabel(String key) => switch (key) {
  'order' => 'Order and customer details',
  'customer' => 'Customer contact and profile',
  'items' => 'Garments / service items',
  'deliveryGroups' => 'Service groups',
  'serviceJobs' => 'Garment Care service jobs',
  'shipments' => 'Pickups and transfers',
  'invoices' => 'Invoices and payments',
  'custodyEvents' => 'Custody trail',
  'events' => 'Order history',
  _ => key,
};

class _TailoringRoutingOverview extends StatelessWidget {
  const _TailoringRoutingOverview({required this.routing, required this.order});

  final Map<String, dynamic>? routing;
  final Map<String, dynamic> order;

  @override
  Widget build(BuildContext context) {
    final data = routing ?? const <String, dynamic>{};
    final offer = data['currentOffer'] is Map
        ? Map<String, dynamic>.from(data['currentOffer'] as Map)
        : const <String, dynamic>{};
    final candidates = data['candidates'] is List
        ? (data['candidates'] as List)
              .whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item))
              .toList(growable: false)
        : const <Map<String, dynamic>>[];
    final status = (data['assignmentStatus'] ?? order['assignmentStatus'] ?? '')
        .toString()
        .trim();
    final partnerName =
        (data['routedPartnerName'] ??
                order['assignedTailorName'] ??
                order['tailorName'] ??
                '')
            .toString()
            .trim();
    final isOffered = status.toLowerCase() == 'offered';
    final expiresAt = DateTime.tryParse((offer['expiresAt'] ?? '').toString());

    return Card(
      color: const Color(0xFFFFF7FA),
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.content_cut_rounded, color: Color(0xFFB0005A)),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Tailor routing',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                if (status.isNotEmpty)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(_humanizeHelpdeskText(status)),
                  ),
              ],
            ),
            if (routing == null) ...[
              const SizedBox(height: 4),
              const Text(
                'Partner routing details are not available from the current Helpdesk Functions. Update the Helpdesk Functions and refresh this order to see named candidates and the active offer.',
              ),
            ] else ...[
              const SizedBox(height: 6),
              Text(
                partnerName.isEmpty
                    ? (isOffered
                          ? 'An offer is active, but the Tailor name could not be resolved.'
                          : 'No Tailor is currently assigned.')
                    : '${isOffered ? 'Offer sent to' : 'Assigned to'} $partnerName',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              if (expiresAt != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Offer expires · ${_formatHelpdeskDate(expiresAt.toIso8601String())}',
                    style: const TextStyle(color: Color(0xFF777286)),
                  ),
                ),
              if (candidates.isNotEmpty) ...[
                const SizedBox(height: 10),
                const Text(
                  'Routing candidates',
                  style: TextStyle(
                    color: Color(0xFF7A3158),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                for (final candidate in candidates)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Row(
                      children: [
                        Icon(
                          candidate['status'] == 'offered'
                              ? Icons.mark_email_read_outlined
                              : Icons.person_outline_rounded,
                          size: 18,
                          color: candidate['status'] == 'offered'
                              ? const Color(0xFFB0005A)
                              : const Color(0xFF777286),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            candidate['name']?.toString().trim().isNotEmpty ==
                                    true
                                ? candidate['name'].toString()
                                : 'Partner name unavailable',
                          ),
                        ),
                        Text(
                          candidate['status'] == 'offered'
                              ? 'Offer sent'
                              : 'Candidate ${candidate['position'] ?? ''}',
                          style: const TextStyle(color: Color(0xFF777286)),
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _DetailExpansion extends StatelessWidget {
  const _DetailExpansion({
    required this.title,
    required this.fieldName,
    required this.value,
    required this.initiallyExpanded,
  });

  final String title;
  final String fieldName;
  final Object value;
  final bool initiallyExpanded;

  @override
  Widget build(BuildContext context) => Card(
    color: Colors.white,
    margin: const EdgeInsets.only(bottom: 8),
    child: ExpansionTile(
      initiallyExpanded: initiallyExpanded,
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: _ReadableHelpdeskValue(value: value, fieldName: fieldName),
        ),
      ],
    ),
  );
}

const _hiddenHelpdeskFields = <String>{
  'id',
  'orderId',
  'customerUid',
  'customerId',
  'customerAccountId',
  'customerProfileId',
  'assignedTailorAccountId',
  'assignedTailorProfileId',
  'measurementPartnerAccountId',
  'measurementPartnerProfileId',
  'measurementPartnerCompletedByAccountId',
  'measurementPartnerCompletedByProfileId',
  'inboundPickupPartnerAccountId',
  'inboundPickupPartnerProfileId',
  'outboundHandoverPartnerAccountId',
  'outboundHandoverPartnerProfileId',
  'deliveryPartnerAccountId',
  'deliveryPartnerProfileId',
  'deliveryGroupIds',
  'packageIds',
  'createdFromPricingVersionId',
  'pricingPolicyVersionId',
  'schemaVersion',
  'nextSubOrderSequence',
  'storagePath',
  'previewUrl',
  'downloadUrl',
  'byteSize',
  'contentType',
  'fileName',
  'designId',
  'designTemplateId',
  'catalogueVersionId',
  'cataloguePriceVersion',
  'sourceWishlistItemId',
  'wishlistItemId',
  'assetId',
  'personId',
  'assignmentVersion',
};

const _helpdeskFieldLabels = <String, String>{
  'createdAt': 'Created at',
  'updatedAt': 'Last updated',
  'statusProjection': 'Workflow stage',
  'estimateStatus': 'Estimate status',
  'pricingState': 'Pricing stage',
  'serviceGroupCode': 'Service group',
  'mobileE164': 'Mobile number',
  'customerMobileE164': 'Mobile number',
  'deliveryPincode': 'Delivery PIN code',
  'servicePincode': 'Service PIN code',
  'pickupPincode': 'Pickup PIN code',
  'estimatedGrandTotal': 'Estimated total',
  'grandTotal': 'Total',
  'price': 'Stitching estimate',
  'tailorBasePrice': 'Rate card estimate',
  'tailorAdditionalAmount': 'Tailor additional charge',
  'tailorAdditionalRemarks': 'Additional charge reason',
  'advanceAmount': 'Advance paid',
  'balanceAmount': 'Balance due',
  'customerNameSnapshot': 'Customer name',
  'toPartnerAccountId': 'Assigned partner account',
  'clientName': 'For',
  'personName': 'Person wearing the garment',
  'relationship': 'Relationship',
  'dressType': 'Garment / service',
  'designTemplateTitle': 'Selected design',
  'fabricChoice': 'Fabric',
  'fabricDescription': 'Fabric details',
  'fabricPurchasedMeters': 'Fabric purchased',
  'designSource': 'Design source',
  'accentColorHex': 'Accent colour',
  'catalogueCommercialType': 'Design type',
  'fit': 'Fit',
  'deliveryAddress': 'Delivery address',
  'serviceVisitAddress': 'Service address',
};

String _helpdeskFieldLabel(String key) {
  final override = _helpdeskFieldLabels[key];
  if (override != null) return override;
  final words = key
      .replaceAllMapped(
        RegExp(r'([a-z0-9])([A-Z])'),
        (match) => '${match[1]} ${match[2]}',
      )
      .replaceAll('_', ' ')
      .replaceAll('-', ' ')
      .trim()
      .split(RegExp(r'\s+'));
  return words
      .where((word) => word.isNotEmpty)
      .map((word) => word[0].toUpperCase() + word.substring(1))
      .join(' ');
}

bool _isHiddenHelpdeskField(String key) =>
    _hiddenHelpdeskFields.contains(key) || key.startsWith('_');

String _humanizeHelpdeskText(String value) {
  final words = value
      .replaceAllMapped(
        RegExp(r'([a-z0-9])([A-Z])'),
        (match) => '${match[1]} ${match[2]}',
      )
      .replaceAll('_', ' ')
      .replaceAll('-', ' ')
      .trim()
      .split(RegExp(r'\s+'));
  return words
      .where((word) => word.isNotEmpty)
      .map((word) => word[0].toUpperCase() + word.substring(1))
      .join(' ');
}

String _formatHelpdeskDate(String value) {
  final parsed = DateTime.tryParse(value);
  if (parsed == null) return value;
  final local = parsed.toLocal();
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  final meridiem = local.hour >= 12 ? 'PM' : 'AM';
  return '${local.day.toString().padLeft(2, '0')} ${_monthName(local.month)} ${local.year} · $hour:$minute $meridiem';
}

String _monthName(int month) => const [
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
][month - 1];

String _readableHelpdeskScalar(Object? value, String fieldName) {
  if (value == null) return '—';
  if (value is bool) return value ? 'Yes' : 'No';
  if (value is num) {
    final isMoney = RegExp(
      r'(price|amount|total|fee|cost|rate|charge)',
      caseSensitive: false,
    ).hasMatch(fieldName);
    if (isMoney) {
      final amount = value.toDouble();
      return '₹${amount == amount.roundToDouble() ? amount.toStringAsFixed(0) : amount.toStringAsFixed(2)}';
    }
    return value.toString();
  }
  final text = value.toString().trim();
  if (text.isEmpty) return '—';
  if (RegExp(r'^\d{4}-\d{2}-\d{2}[T ]').hasMatch(text)) {
    return _formatHelpdeskDate(text);
  }
  if (RegExp(
    r'(status|stage|state|code)$',
    caseSensitive: false,
  ).hasMatch(fieldName)) {
    return _humanizeHelpdeskText(text);
  }
  if (RegExp(
    r'(source|choice|type|fit)$',
    caseSensitive: false,
  ).hasMatch(fieldName)) {
    return _humanizeHelpdeskText(text);
  }
  return text;
}

bool _isHelpdeskImageField(String fieldName) {
  final key = fieldName.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  return key.contains('imageurl') ||
      key.contains('imagepath') ||
      key.contains('photourl') ||
      key.contains('photopath') ||
      key.contains('previewurl') ||
      key.contains('thumbnailurl') ||
      key.contains('referenceimageurl');
}

String? _helpdeskMediaKind(Map<String, dynamic> record, String fieldName) {
  final kind = (record['kind'] ?? '').toString().toLowerCase();
  final contentType = (record['contentType'] ?? record['mimeType'] ?? '')
      .toString()
      .toLowerCase();
  final source =
      (record['storagePath'] ??
              record['previewUrl'] ??
              record['downloadUrl'] ??
              record['url'] ??
              '')
          .toString()
          .trim();
  if (source.isEmpty) return null;
  if (kind == 'audio' || contentType.startsWith('audio/')) return 'audio';
  if (kind == 'video' || contentType.startsWith('video/')) return 'video';
  if (contentType.startsWith('image/') || _isHelpdeskImageField(fieldName)) {
    return 'image';
  }
  final normalized = fieldName.toLowerCase();
  if (normalized.contains('fabricphoto') ||
      normalized.contains('selectedpreview') ||
      normalized == 'previews') {
    return 'image';
  }
  return null;
}

class _CustomerFabricAssetsPreview extends StatelessWidget {
  const _CustomerFabricAssetsPreview({required this.assets});

  final Map<String, dynamic> assets;

  @override
  Widget build(BuildContext context) {
    final photo = assets['fabricPhoto'];
    final rawPreviews = assets['previews'];
    final previews = rawPreviews is Iterable
        ? rawPreviews
              .whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item))
              .toList()
        : <Map<String, dynamic>>[];
    if (previews.isEmpty && assets['selectedPreview'] is Map) {
      previews.add(Map<String, dynamic>.from(assets['selectedPreview'] as Map));
    }
    if (photo is! Map && previews.isEmpty) {
      return const _EmptyHelpdeskDetails();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (photo is Map) ...[
          _HelpdeskMediaAttachment(
            record: Map<String, dynamic>.from(photo),
            kind: 'image',
            label: 'Customer fabric photo',
          ),
          if (previews.isNotEmpty) const SizedBox(height: 12),
        ],
        if (previews.isNotEmpty) ...[
          const Text(
            'Selected design previews',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          for (var index = 0; index < previews.length; index++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _HelpdeskMediaAttachment(
                record: previews[index],
                kind: 'image',
                label: _previewLabel(previews[index], index),
              ),
            ),
        ],
      ],
    );
  }

  String _previewLabel(Map<String, dynamic> preview, int index) {
    final view = preview['viewType']?.toString().trim() ?? '';
    if (view.isNotEmpty) return '${_humanizeHelpdeskText(view)} view';
    return 'Design preview ${index + 1}';
  }
}

class _InstructionMediaDetails extends StatelessWidget {
  const _InstructionMediaDetails({required this.media});

  final List<Map<String, dynamic>> media;

  @override
  Widget build(BuildContext context) {
    if (media.isEmpty) return const _EmptyHelpdeskDetails();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var index = 0; index < media.length; index++) ...[
          if (index > 0) const SizedBox(height: 10),
          _HelpdeskMediaAttachment(
            record: media[index],
            kind: (media[index]['kind'] ?? '').toString().toLowerCase(),
            label: switch ((media[index]['kind'] ?? '')
                .toString()
                .toLowerCase()) {
              'audio' => 'Voice note',
              'video' => 'Video note',
              _ => 'Order attachment ${index + 1}',
            },
          ),
        ],
      ],
    );
  }
}

class _HelpdeskMediaAttachment extends StatelessWidget {
  const _HelpdeskMediaAttachment({
    required this.record,
    required this.kind,
    required this.label,
  });

  final Map<String, dynamic> record;
  final String kind;
  final String label;

  @override
  Widget build(BuildContext context) {
    final note =
        (record['transcript'] ?? record['caption'] ?? record['note'] ?? '')
            .toString()
            .trim();
    final visibleNote = const {'before_work', 'after_work'}.contains(note)
        ? ''
        : note;
    final path = (record['storagePath'] ?? '').toString().trim();
    final url =
        (record['previewUrl'] ?? record['downloadUrl'] ?? record['url'] ?? '')
            .toString()
            .trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        if (visibleNote.isNotEmpty) ...[
          const SizedBox(height: 4),
          SelectableText(visibleNote),
        ],
        const SizedBox(height: 6),
        if (kind == 'image')
          _HelpdeskImagePreview(label: '', storagePath: path, source: url)
        else if (kind == 'audio' || kind == 'video')
          path.isEmpty
              ? const Text('This recording is not available to play.')
              : OrderInstructionMediaLinks(
                  media: [
                    {'kind': kind, 'storagePath': path},
                  ],
                )
        else
          const Text('Preview unavailable.'),
      ],
    );
  }
}

class _HelpdeskImagePreview extends StatelessWidget {
  const _HelpdeskImagePreview({
    required this.label,
    this.storagePath,
    this.source = '',
  });

  final String label;
  final String? storagePath;
  final String source;

  Future<String?> _resolveSource() async {
    final path = storagePath?.trim() ?? '';
    if (path.isNotEmpty) {
      return FirebaseStorage.instance.ref(path).getDownloadURL();
    }
    final value = source.trim();
    if (value.startsWith('https://') || value.startsWith('http://')) {
      return value;
    }
    if (value.isNotEmpty) {
      return FirebaseStorage.instance.ref(value).getDownloadURL();
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
    future: _resolveSource(),
    builder: (context, snapshot) {
      final url = snapshot.data;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (label.isNotEmpty) ...[
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
          ],
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: double.infinity,
              constraints: const BoxConstraints(minHeight: 84, maxHeight: 220),
              color: const Color(0xFFFFF8FA),
              alignment: Alignment.center,
              child: snapshot.connectionState == ConnectionState.waiting
                  ? const SizedBox(
                      height: 84,
                      child: Center(
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : url == null || url.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('Image preview unavailable.'),
                    )
                  : Image.network(
                      url,
                      width: double.infinity,
                      height: 220,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('Image preview unavailable.'),
                      ),
                    ),
            ),
          ),
        ],
      );
    },
  );
}

class _ReadableHelpdeskValue extends StatelessWidget {
  const _ReadableHelpdeskValue({required this.value, this.fieldName = ''});

  final Object? value;
  final String fieldName;

  @override
  Widget build(BuildContext context) {
    final normalizedFieldName = fieldName.toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9]'),
      '',
    );
    if (normalizedFieldName == 'customerfabricassets' && value is Map) {
      return _CustomerFabricAssetsPreview(
        assets: Map<String, dynamic>.from(value as Map),
      );
    }
    if (normalizedFieldName == 'instructionmedia' && value is List) {
      final media = (value as List)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList(growable: false);
      return _InstructionMediaDetails(media: media);
    }
    if (value is String && _isHelpdeskImageField(fieldName)) {
      return _HelpdeskImagePreview(
        label: _helpdeskFieldLabel(fieldName),
        source: value.toString(),
      );
    }
    if (value is Map) {
      final rawRecord = Map<String, dynamic>.from(value as Map);
      final mediaKind = _helpdeskMediaKind(rawRecord, fieldName);
      if (mediaKind != null) {
        return _HelpdeskMediaAttachment(
          record: rawRecord,
          kind: mediaKind,
          label: _helpdeskFieldLabel(fieldName),
        );
      }
      final record = rawRecord
        ..removeWhere(
          (key, value) => _isHiddenHelpdeskField(key) || _isEmpty(value),
        );
      if (record.isEmpty) return const _EmptyHelpdeskDetails();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final entry in record.entries)
            _ReadableHelpdeskField(name: entry.key, value: entry.value),
        ],
      );
    }
    if (value is List) {
      final items = (value as List).where((item) => !_isEmpty(item)).toList();
      if (items.isEmpty) return const _EmptyHelpdeskDetails();
      if (items.every((item) => item is! Map && item is! List)) {
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: items
              .map(
                (item) =>
                    Chip(label: Text(_readableHelpdeskScalar(item, fieldName))),
              )
              .toList(),
        );
      }
      return Column(
        children: [
          for (var index = 0; index < items.length; index++)
            Builder(
              builder: (context) {
                final item = items[index];
                final itemMedia = item is Map
                    ? _helpdeskMediaKind(
                        Map<String, dynamic>.from(item),
                        fieldName,
                      )
                    : null;
                if (itemMedia != null && item is Map) {
                  return Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: _HelpdeskMediaAttachment(
                      record: Map<String, dynamic>.from(item),
                      kind: itemMedia,
                      label: _helpdeskRecordTitle(item, index),
                    ),
                  );
                }
                return Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF8FA),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFF1DCE5)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _helpdeskRecordTitle(item, index),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      _ReadableHelpdeskValue(value: item, fieldName: fieldName),
                    ],
                  ),
                );
              },
            ),
        ],
      );
    }
    return Text(_readableHelpdeskScalar(value, fieldName));
  }
}

class _ReadableHelpdeskField extends StatelessWidget {
  const _ReadableHelpdeskField({required this.name, required this.value});

  final String name;
  final Object? value;

  @override
  Widget build(BuildContext context) {
    final isNested = value is Map || value is List;
    if (isNested) {
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _helpdeskFieldLabel(name),
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: Color(0xFF6E3150),
              ),
            ),
            const SizedBox(height: 4),
            _ReadableHelpdeskValue(value: value, fieldName: name),
          ],
        ),
      );
    }
    if (_isHelpdeskImageField(name) && value is String) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: _HelpdeskImagePreview(
          label: _helpdeskFieldLabel(name),
          source: value.toString(),
        ),
      );
    }
    if (_isHiddenHelpdeskField(name)) return const SizedBox.shrink();
    final displayValue = _readableHelpdeskScalar(value, name);
    final isLongText = displayValue.length > 42 || displayValue.contains('\n');
    if (isLongText) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _helpdeskFieldLabel(name),
              style: const TextStyle(color: Color(0xFF777286), fontSize: 13),
            ),
            const SizedBox(height: 3),
            SelectableText(
              displayValue,
              style: const TextStyle(fontSize: 14, height: 1.35),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 4,
            child: Text(
              _helpdeskFieldLabel(name),
              style: const TextStyle(color: Color(0xFF777286), fontSize: 13),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 6,
            child: SelectableText(
              displayValue,
              textAlign: TextAlign.start,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyHelpdeskDetails extends StatelessWidget {
  const _EmptyHelpdeskDetails();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: 8),
    child: Text(
      'No records available yet.',
      style: TextStyle(color: Color(0xFF777286)),
    ),
  );
}

bool _isEmpty(Object? value) {
  if (value == null) return true;
  if (value is String) return value.trim().isEmpty;
  if (value is List) return value.isEmpty || value.every(_isEmpty);
  if (value is Map) {
    final record = Map<String, dynamic>.from(value);
    if (_helpdeskMediaKind(record, '') != null) return false;
    return value.isEmpty ||
        value.entries.every(
          (entry) => _isHiddenHelpdeskField(entry.key) || _isEmpty(entry.value),
        );
  }
  return false;
}

String _helpdeskRecordTitle(Object? value, int index) {
  if (value is Map) {
    for (final key in const [
      'name',
      'title',
      'serviceName',
      'orderNumber',
      'orderTrackingId',
      'dressType',
      'status',
      'jobType',
    ]) {
      final text = value[key]?.toString().trim() ?? '';
      if (text.isNotEmpty) return _humanizeHelpdeskText(text);
    }
  }
  return 'Record ${index + 1}';
}

class _QuickCareOverview extends StatelessWidget {
  const _QuickCareOverview({required this.order, required this.customer});

  final Map<String, dynamic> order;
  final Map<String, dynamic> customer;

  static const _serviceNames = <String, String>{
    'pico_fall': 'Saree Pico / Fall',
    'rafu': 'Rafu (Tear Repair)',
    'zip': 'Zip repair',
    'button': 'Button fixing',
    'minor_alt': 'Minor alterations',
    'express_stitch': 'Express stitching',
    'wardrobe': 'Wardrobe management',
    'saree_draping': 'Saree draping',
    'other_quote': 'Other service',
  };

  String _text(Iterable<Object?> values) {
    for (final value in values) {
      final text = value?.toString().trim() ?? '';
      if (text.isNotEmpty && text != 'null') return text;
    }
    return '';
  }

  String _date(Object? value) {
    final raw = value?.toString() ?? '';
    final parsed = DateTime.tryParse(raw)?.toLocal();
    if (parsed == null) return raw;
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
    final hour = parsed.hour % 12 == 0 ? 12 : parsed.hour % 12;
    final minute = parsed.minute.toString().padLeft(2, '0');
    final meridiem = parsed.hour >= 12 ? 'PM' : 'AM';
    return '${parsed.day} ${months[parsed.month - 1]} ${parsed.year} · $hour:$minute $meridiem';
  }

  @override
  Widget build(BuildContext context) {
    final profile = customer['profile'] is Map
        ? Map<String, dynamic>.from(customer['profile'] as Map)
        : const <String, dynamic>{};
    final account = customer['account'] is Map
        ? Map<String, dynamic>.from(customer['account'] as Map)
        : const <String, dynamic>{};
    final services = (order['quickFixServiceIds'] as List<dynamic>? ?? const [])
        .map((id) => _serviceNames[id.toString()] ?? id.toString())
        .join(' · ');
    final title = _text([
      order['quickCareTitle'],
      order['title'],
      order['serviceName'],
      order['dressType'],
    ]);
    final customerName = _text([
      order['customerName'],
      order['customerDisplayName'],
      profile['displayName'],
      profile['name'],
      account['displayName'],
    ]);
    final phone = _text([
      account['mobileE164'],
      profile['mobileE164'],
      order['customerPhone'],
    ]);
    final address = _text([
      order['deliveryAddress'],
      order['serviceVisitAddress'],
      order['serviceAddress'],
    ]);
    final appointment = _date(
      order['quickCareScheduledAt'] ?? order['orderDate'] ?? order['createdAt'],
    );
    final workflow = _statusLabel(
      _text([order['quickCareWorkflowStatus'], order['status']]),
    );
    final assignment = _assignmentLabel(
      _text([order['quickCareAssignmentStatus']]),
    );
    final price = (order['estimatedPrice'] ?? order['price'] ?? 0).toString();
    final pincode = _text([
      order['deliveryPincode'],
      order['servicePincode'],
      order['pincode'],
    ]);
    final servicePincode = pincode.isNotEmpty
        ? pincode
        : (RegExp(r'\b\d{6}\b').firstMatch(address)?.group(0) ?? '');
    final fullAddress = [
      address,
      if ((order['serviceVisitLandmark']?.toString() ?? '').trim().isNotEmpty)
        'Landmark: ${order['serviceVisitLandmark']}',
      if (servicePincode.isNotEmpty && !address.contains(servicePincode))
        servicePincode,
    ].where((value) => value.isNotEmpty).join('\n');

    return Card(
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Quick Care booking',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            if (title.isNotEmpty) _overviewRow('Request', title),
            if (services.isNotEmpty) _overviewRow('Services', services),
            if (customerName.isNotEmpty) _overviewRow('Customer', customerName),
            if (phone.isNotEmpty) _overviewRow('Phone', phone),
            if (appointment.isNotEmpty)
              _overviewRow('Appointment', appointment),
            if (fullAddress.isNotEmpty)
              _overviewRow('Service address', fullAddress),
            _overviewRow('Estimate', '₹$price'),
            if (workflow.isNotEmpty) _overviewRow('Service status', workflow),
            if (assignment.isNotEmpty)
              _overviewRow('Partner assignment', assignment),
            if ((order['paymentStatus']?.toString() ?? '').isNotEmpty)
              _overviewRow(
                'Payment',
                _quickCarePaymentLabel(order['paymentStatus'].toString()),
              ),
            if (_needsQuickCarePaymentFollowup(order))
              _overviewRow(
                'Payment follow-up',
                'Customer payment pending · ₹${order['quickCareFinalAmount'] ?? order['price'] ?? 0}',
              ),
            if ((order['notes']?.toString() ?? '').trim().isNotEmpty)
              _overviewRow('Customer notes', order['notes'].toString()),
          ],
        ),
      ),
    );
  }
}

Widget _overviewRow(String label, String value) => Padding(
  padding: const EdgeInsets.only(top: 10),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: 108,
        child: Text(label, style: const TextStyle(color: Color(0xFF777286))),
      ),
      Expanded(child: Text(value)),
    ],
  ),
);

String _statusLabel(String status) => switch (status.toLowerCase()) {
  'requestsubmitted' => 'Request submitted',
  'partnerassigned' => 'Partner assigned',
  'accepted' => 'Accepted',
  'inprogress' => 'In progress',
  'paused' => 'Paused',
  'awaitingcustomerapproval' => 'Awaiting customer quote approval',
  'paymentpending' => 'Payment pending',
  'completed' => 'Completed',
  'cancelled' => 'Cancelled',
  _ => status,
};

String _assignmentLabel(String status) => switch (status.toLowerCase()) {
  '' ||
  'searching' ||
  'available' ||
  'unassigned' ||
  'reassigning' => 'Needs partner',
  'assigned' => 'Awaiting partner acceptance',
  'accepted' => 'Partner accepted',
  'completed' => 'Completed',
  'cancelled' => 'Cancelled',
  _ => status,
};

String _quickCarePaymentLabel(String status) => switch (status.toLowerCase()) {
  'fullypaid' || 'paid' => 'Fully paid',
  'unpaid' => 'Unpaid',
  'pending_payment' || 'pending' => 'Payment pending',
  _ => status,
};

bool _needsQuickCarePaymentFollowup(Map<String, dynamic> order) {
  final workflow =
      (order['quickCareWorkflowStatus'] ??
              order['workflowStatus'] ??
              order['status'] ??
              '')
          .toString()
          .replaceAllMapped(
            RegExp(r'([a-z])([A-Z])'),
            (match) => '${match.group(1)}_${match.group(2)}',
          )
          .toLowerCase()
          .replaceAll('_', '');
  final payment = (order['paymentStatus'] ?? '').toString().toLowerCase();
  return const {'paymentpending', 'completed'}.contains(workflow) &&
      !const {'fullypaid', 'paid'}.contains(payment);
}

class _GarmentCareOperationsTimeline extends StatelessWidget {
  const _GarmentCareOperationsTimeline({
    required this.serviceJobs,
    required this.history,
    required this.shipments,
    required this.invoices,
    required this.custodyEvents,
  });

  final List<Map<String, dynamic>> serviceJobs;
  final List<Map<String, dynamic>> history;
  final List<Map<String, dynamic>> shipments;
  final List<Map<String, dynamic>> invoices;
  final List<Map<String, dynamic>> custodyEvents;

  DateTime _date(Object? value) => value is DateTime
      ? value
      : DateTime.tryParse(value?.toString() ?? '') ?? DateTime(1970);

  String _formattedDate(Object? value) {
    final date = _date(value).toLocal();
    if (date.year == 1970) return 'Time unavailable';
    final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
    return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year} · $hour:${date.minute.toString().padLeft(2, '0')} ${date.hour >= 12 ? 'PM' : 'AM'}';
  }

  String _humanize(Object? value) => (value ?? 'update')
      .toString()
      .replaceAllMapped(
        RegExp(r'([a-z])([A-Z])'),
        (match) => '${match[1]} ${match[2]}',
      )
      .replaceAll('_', ' ')
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .map((word) => '${word[0].toUpperCase()}${word.substring(1)}')
      .join(' ');

  List<({String title, String subtitle, Object? at})> get _rows {
    final rows = <({String title, String subtitle, Object? at})>[];
    for (final job in serviceJobs) {
      final status = (job['status'] ?? 'unknown').toString();
      final partner = (job['assignedPartnerName'] ?? '').toString().trim();
      rows.add((
        title:
            '${job['serviceName'] ?? job['serviceId'] ?? 'Care service'} · ${_humanize(status)}',
        subtitle: [
          (job['displayName'] ?? job['itemTypeCode'] ?? '').toString(),
          if (partner.isNotEmpty) 'Partner · $partner',
          'Current stage',
        ].where((part) => part.isNotEmpty).join(' · '),
        at: job['updatedAt'] ?? job['createdAt'],
      ));
    }
    for (final event in history) {
      final type = (event['type'] ?? '').toString();
      final from = (event['fromStatus'] ?? '').toString();
      final to = (event['toStatus'] ?? '').toString();
      final transition = from.isNotEmpty || to.isNotEmpty
          ? '${_humanize(from.isEmpty ? 'start' : from)} → ${_humanize(to.isEmpty ? type : to)}'
          : _humanize(type);
      final note = (event['note'] ?? '').toString().trim();
      rows.add((
        title: '${event['serviceName'] ?? 'Care service'} · $transition',
        subtitle: [
          (event['displayName'] ?? '').toString(),
          if (event['partnerAccountId'] != null) 'Partner action',
          if (note.isNotEmpty) note,
        ].where((part) => part.isNotEmpty).join(' · '),
        at: event['at'] ?? event['createdAt'],
      ));
    }
    for (final shipment in shipments) {
      rows.add((
        title:
            '${_humanize(shipment['shipmentType'])} · ${_humanize(shipment['status'])}',
        subtitle: [
          if ((shipment['deliveryPartnerName'] ?? '')
              .toString()
              .trim()
              .isNotEmpty)
            'Partner · ${shipment['deliveryPartnerName']}',
          (shipment['pickupSlot'] ?? '').toString(),
        ].where((part) => part.isNotEmpty).join(' · '),
        at: shipment['updatedAt'] ?? shipment['createdAt'],
      ));
    }
    for (final invoice in invoices) {
      rows.add((
        title: 'Invoice · ${_humanize(invoice['invoiceStatus'])}',
        subtitle: '₹${(invoice['grandTotal'] ?? 0).toString()}',
        at: invoice['paidAt'] ?? invoice['createdAt'],
      ));
    }
    for (final event in custodyEvents) {
      rows.add((
        title:
            'Garment custody · ${_humanize(event['eventType'] ?? event['type'])}',
        subtitle: [
          (event['fromLocationLabel'] ?? event['fromPartnerName'] ?? '')
              .toString(),
          (event['toLocationLabel'] ?? event['toPartnerName'] ?? '').toString(),
        ].where((part) => part.isNotEmpty).join(' → '),
        at: event['occurredAt'] ?? event['at'] ?? event['createdAt'],
      ));
    }
    rows.sort((a, b) => _date(b.at).compareTo(_date(a.at)));
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    final seenNotes = <String>{};
    final notes = serviceJobs
        .where((job) {
          final path = job['careAudioStoragePath']?.toString().trim() ?? '';
          return path.isNotEmpty &&
              (job['id']?.toString().isNotEmpty ?? false) &&
              seenNotes.add(path);
        })
        .toList(growable: false);
    return Card(
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 8),
      child: ExpansionTile(
        initiallyExpanded: true,
        leading: const Icon(Icons.route_rounded, color: Color(0xFFB70D5C)),
        title: const Text(
          'Garment Care progress',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text('${rows.length} stages and handoffs recorded'),
        children: rows.isEmpty
            ? const [
                Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Text('No care stages have been recorded yet.'),
                ),
              ]
            : [
                for (final job in notes)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                    child: CareVoiceNoteLink(
                      jobId: job['id'].toString(),
                      storagePath: job['careAudioStoragePath'].toString(),
                    ),
                  ),
                for (final row in rows)
                  ListTile(
                    dense: true,
                    leading: const Icon(
                      Icons.circle,
                      size: 10,
                      color: Color(0xFFB70D5C),
                    ),
                    title: Text(row.title),
                    subtitle: Text(
                      [
                        _formattedDate(row.at),
                        row.subtitle,
                      ].where((part) => part.isNotEmpty).join(' · '),
                    ),
                  ),
              ],
      ),
    );
  }
}

class _CoreOrderHistorySection extends StatelessWidget {
  const _CoreOrderHistorySection({required this.events});

  final List<Map<String, dynamic>> events;

  String _title(Map<String, dynamic> event) {
    final type = (event['type'] ?? '').toString();
    const labels = <String, String>{
      'tailor_offer_sent': 'Order offered to Tailor',
      'tailor_accepted_customer_decision_opened':
          'Tailor accepted · waiting for Customer',
      'tailor_offer_declined': 'Tailor declined the offer',
      'tailor_offer_timed_out': 'Tailor offer expired',
      'customer_declined_before_finalization': 'Customer declined the offer',
      'customer_advance_paid_order_finalized': 'Advance paid · order confirmed',
      'customer_balance_paid': 'Balance payment received',
      'inbound_pickup_assigned': 'Garment pickup assigned',
      'inbound_pickup_collected_from_customer':
          'Garment collected from Customer',
      'inbound_pickup_received_at_tailor': 'Garment received by Tailor',
      'inbound_pickup_declined': 'Pickup assignment declined',
      'tailor_measurement_plan_saved': 'Measurement plan shared',
      'measurement_partner_assignment_accepted':
          'Measurement Partner accepted assignment',
      'measurement_partner_appointment_scheduled':
          'Measurement appointment scheduled',
      'measurement_partner_measurements_submitted': 'Measurements submitted',
      'order_ready_for_stitching': 'Order ready for stitching',
      'production_measurement_confirmed_by_tailor':
          'Measurements confirmed by Tailor',
      'production_measurement_reopened_by_tailor':
          'Measurements reopened by Tailor',
      'tailor_order_status_updated': 'Order stage updated',
      'outbound_handover_assigned': 'Return delivery assigned',
      'outbound_handover_started': 'Return delivery started',
      'outbound_handover_confirmed_by_tailor':
          'Tailor handed garment to delivery Partner',
      'outbound_handover_declined': 'Return delivery assignment declined',
      'order_delivered_and_closed': 'Order delivered and closed',
      'customer_cancelled_order': 'Customer cancelled the order',
      'customer_decision_window_expired': 'Customer decision window expired',
    };
    final known = labels[type];
    if (known != null) return known;
    final words = type.replaceAll('_', ' ').trim().split(RegExp(r'\s+'));
    return words
        .where((word) => word.isNotEmpty)
        .map((word) => '${word[0].toUpperCase()}${word.substring(1)}')
        .join(' ');
  }

  String _time(Object? value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    if (parsed == null) return 'Time unavailable';
    final date =
        '${parsed.day.toString().padLeft(2, '0')}/'
        '${parsed.month.toString().padLeft(2, '0')}/${parsed.year}';
    final hour = parsed.hour % 12 == 0 ? 12 : parsed.hour % 12;
    final minute = parsed.minute.toString().padLeft(2, '0');
    return '$date · $hour:$minute ${parsed.hour >= 12 ? 'PM' : 'AM'}';
  }

  String _actor(Object? value) => switch ((value ?? '').toString()) {
    'customer' => 'Customer',
    'tailor' => 'Tailor',
    'measurementPartner' => 'Measurement Partner',
    'deliveryPartner' => 'Delivery Partner',
    'admin' || 'helpdesk' => 'Admin / Helpdesk',
    'system' => 'System',
    _ => 'SuiSakhi',
  };

  String _details(Map<String, dynamic> event) {
    final details = event['details'] is Map
        ? Map<String, dynamic>.from(event['details'] as Map)
        : event;
    final parts = <String>[];
    final from = (details['fromStatus'] ?? '').toString();
    final to = (details['toStatus'] ?? '').toString();
    if (from.isNotEmpty || to.isNotEmpty) {
      parts.add('${from.isEmpty ? '—' : from} → ${to.isEmpty ? '—' : to}');
    }
    final partnerType = (details['partnerType'] ?? '').toString();
    if (partnerType.isNotEmpty) {
      parts.add(switch (partnerType) {
        'measurementPartner' => 'Measurement Partner',
        'deliveryPartner' => 'Delivery Partner',
        _ => 'Tailor',
      });
    }
    final reason = (details['reason'] ?? details['note'] ?? '')
        .toString()
        .trim();
    if (reason.isNotEmpty) parts.add(reason);
    final amount = details['amount'];
    if (amount is num && amount > 0) parts.add('₹${amount.toStringAsFixed(0)}');
    final extra = details['tailorAdditionalAmount'];
    if (extra is num && extra > 0) {
      parts.add('Additional charge · ₹${extra.toStringAsFixed(0)}');
    }
    final extraRemarks = (details['tailorAdditionalRemarks'] ?? '')
        .toString()
        .trim();
    if (extraRemarks.isNotEmpty) parts.add(extraRemarks);
    final method = (details['method'] ?? '').toString().replaceAll('_', ' ');
    if (method.isNotEmpty) parts.add(method);
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) => Card(
    color: Colors.white,
    margin: const EdgeInsets.only(bottom: 8),
    child: ExpansionTile(
      initiallyExpanded: true,
      title: const Text(
        'Order history',
        style: TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: Text('${events.length} recorded order steps'),
      children: events.isEmpty
          ? const [
              Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Text('No order history has been recorded yet.'),
              ),
            ]
          : [
              for (final event in events)
                ListTile(
                  dense: true,
                  leading: const Icon(
                    Icons.history_rounded,
                    color: Color(0xFFB70D5C),
                  ),
                  title: Text(_title(event)),
                  subtitle: Text(
                    [
                      _actor(event['actor']),
                      _time(event['occurredAt'] ?? event['createdAt']),
                      _details(event),
                    ].where((part) => part.isNotEmpty).join(' · '),
                  ),
                ),
            ],
    ),
  );
}

class _QuickCareHistorySection extends StatelessWidget {
  const _QuickCareHistorySection({required this.events});

  final List<Map<String, dynamic>> events;

  String _eventTitle(Map<String, dynamic> event) {
    final type = (event['type'] ?? '').toString();
    final note = (event['note'] ?? '').toString();
    return switch (type) {
      'quick_care_partner_assigned' => 'Quick Care Partner assigned',
      'quick_care_partner_accepted' => 'Partner accepted the job',
      'quick_care_work_started' => 'Work started',
      'quick_care_pause' => 'Work paused',
      'quick_care_resume' => 'Work resumed',
      'quick_care_complete' => 'Service marked complete',
      'quick_care_extra_charge_approved' => 'Additional work approved',
      'quick_care_extra_charge_declined' => 'Additional work declined',
      'quick_care_customer_rated' => 'Customer submitted a rating',
      'quick_care_payment_completed' => 'Customer payment verified',
      'quick_care_photo_evidence_added' =>
        note == 'after_work'
            ? 'After-work photo attached'
            : 'Before-work photo attached',
      'quick_care_audio_evidence_added' => 'Voice note attached',
      'customer_requested_quick_care_cancellation' =>
        'Customer requested cancellation',
      'helpdesk_cancelled_quick_care_order' => 'Helpdesk cancelled service',
      _ => _humanizeQuickCareEvent(type),
    };
  }

  String _eventTime(Object? value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    if (parsed == null) return '';
    final hour = parsed.hour % 12 == 0 ? 12 : parsed.hour % 12;
    final minute = parsed.minute.toString().padLeft(2, '0');
    final meridiem = parsed.hour >= 12 ? 'PM' : 'AM';
    return '${parsed.day.toString().padLeft(2, '0')}/${parsed.month.toString().padLeft(2, '0')}/${parsed.year} · $hour:$minute $meridiem';
  }

  String _actor(Map<String, dynamic> event) =>
      switch ((event['actorType'] ?? '').toString().toLowerCase()) {
        'partner' => 'Partner',
        'customer' => 'Customer',
        'admin' || 'support' || 'helpdesk' => 'Helpdesk',
        'payment_gateway' => 'Payment gateway',
        _ => 'System',
      };

  String _description(Map<String, dynamic> event) {
    final parts = <String>[];
    final reason = (event['reason'] ?? '').toString().trim();
    final note = (event['note'] ?? '').toString().trim();
    final amount = event['amount'];
    final rating = event['rating'];
    if (reason.isNotEmpty) parts.add(reason);
    if (note.isNotEmpty && note != 'before_work' && note != 'after_work') {
      parts.add(note);
    }
    if (amount is num && amount > 0) parts.add('₹${amount.toStringAsFixed(0)}');
    if (rating is num) parts.add('Rating · ${rating.toStringAsFixed(0)}/5');
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) => Card(
    color: Colors.white,
    margin: const EdgeInsets.only(bottom: 8),
    child: ExpansionTile(
      title: const Text(
        'Order history',
        style: TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        '${events.length} service update${events.length == 1 ? '' : 's'}',
      ),
      children: events.isEmpty
          ? const [
              Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Text('No service updates recorded yet.'),
              ),
            ]
          : [
              for (final event in events)
                ListTile(
                  dense: true,
                  leading: const Icon(
                    Icons.history_rounded,
                    color: Color(0xFFB70D5C),
                  ),
                  title: Text(_eventTitle(event)),
                  subtitle: Text(
                    [
                      _actor(event),
                      _eventTime(event['occurredAt']),
                      _description(event),
                    ].where((part) => part.isNotEmpty).join(' · '),
                  ),
                ),
            ],
    ),
  );
}

String _humanizeQuickCareEvent(String type) {
  final normalized = type
      .replaceFirst(RegExp(r'^quick_care_'), '')
      .replaceAll('_', ' ')
      .trim();
  if (normalized.isEmpty) return 'Service update';
  return '${normalized[0].toUpperCase()}${normalized.substring(1)}';
}

class _QuickCareEvidenceSection extends StatelessWidget {
  const _QuickCareEvidenceSection({required this.evidence});

  final List<Map<String, dynamic>> evidence;

  @override
  Widget build(BuildContext context) => Card(
    color: Colors.white,
    margin: const EdgeInsets.only(bottom: 8),
    child: ExpansionTile(
      title: const Text(
        'Quick Care photos and voice notes',
        style: TextStyle(fontWeight: FontWeight.w700),
      ),
      children: [
        for (final item in evidence)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${item['kind'] == 'audio' ? 'Voice note' : 'Photo'} · ${item['note'] ?? ''}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                if (item['expired'] == true)
                  Text(
                    'Media removed after the 7-day retention period · ${item['expiredAt'] ?? ''}',
                  )
                else if (item['kind'] == 'photo' || item['kind'] == 'audio')
                  _QuickCareEvidenceMedia(item: item)
                else
                  const Text(
                    'Evidence preview unavailable. Refresh the order details to retry.',
                  ),
                if (item['expired'] != true) ...[
                  const SizedBox(height: 4),
                  Text(
                    item['keepPermanently'] == true ||
                            item['retentionLabel'] == 'permanent'
                        ? 'Wardrobe Management evidence is retained for the service record.'
                        : 'Evidence is retained for 7 days after service closure.',
                    style: const TextStyle(color: Color(0xFF777286)),
                  ),
                ],
              ],
            ),
          ),
      ],
    ),
  );
}

class _QuickCareEvidenceMedia extends StatelessWidget {
  const _QuickCareEvidenceMedia({required this.item});

  final Map<String, dynamic> item;

  Future<String> _downloadUrl() async {
    final path = item['storagePath']?.toString().trim() ?? '';
    if (path.isNotEmpty) {
      try {
        return await FirebaseStorage.instance.ref(path).getDownloadURL();
      } catch (_) {
        // The Helpdesk signed URL remains a fallback for existing uploads.
      }
    }
    return item['previewUrl']?.toString() ?? '';
  }

  Future<Uint8List?> _photoBytes() async {
    final path = item['storagePath']?.toString().trim() ?? '';
    if (path.isEmpty) return null;
    try {
      return await FirebaseStorage.instance.ref(path).getData(15 * 1024 * 1024);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (item['kind'] == 'audio') {
      return FutureBuilder<String>(
        future: _downloadUrl(),
        builder: (context, snapshot) {
          final url = snapshot.data?.trim() ?? '';
          if (url.isEmpty) {
            return const Text(
              'Evidence preview unavailable. Refresh the order details to retry.',
            );
          }
          return Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () => launchUrl(
                Uri.parse(url),
                mode: LaunchMode.externalApplication,
              ),
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Play voice note'),
            ),
          );
        },
      );
    }
    return FutureBuilder<Uint8List?>(
      future: _photoBytes(),
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        final fallbackUrl = item['previewUrl']?.toString() ?? '';
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: SizedBox.square(
                dimension: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        if (bytes == null && fallbackUrl.isEmpty) {
          return const Text(
            'Evidence preview unavailable. Refresh the order details to retry.',
          );
        }
        return ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: bytes != null
              ? Image.memory(
                  bytes,
                  height: 190,
                  width: double.infinity,
                  fit: BoxFit.cover,
                )
              : Image.network(
                  fallbackUrl,
                  height: 190,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      const Text('Photo preview unavailable.'),
                ),
        );
      },
    );
  }
}
