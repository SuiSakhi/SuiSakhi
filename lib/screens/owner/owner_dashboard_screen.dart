import '../../services/workspace_callable.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_functions/cloud_functions.dart';

import '../../core/app_state.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_text_styles.dart';
import '../../core/order_sorting.dart';
import '../../services/admin_order_updates.dart';
import '../../models/user_profile.dart';

const bool _loginTimingEnabled =
    kDebugMode || bool.fromEnvironment('SUISAKHI_LOGIN_TIMING');

void _logOwnerDashboardTiming(String phase, Stopwatch timer) {
  if (!_loginTimingEnabled) return;
  debugPrint(
    '[LoginTiming] utc=${DateTime.now().toUtc().toIso8601String()} '
    'elapsedMs=${timer.elapsedMilliseconds} phase=$phase',
  );
}

class OwnerDashboardScreen extends StatefulWidget {
  const OwnerDashboardScreen({super.key});

  @override
  State<OwnerDashboardScreen> createState() => _OwnerDashboardScreenState();
}

class _OwnerDashboardScreenState extends State<OwnerDashboardScreen> {
  final ScrollController _activeOrdersScrollController = ScrollController();
  late final AdminOrderUpdates _updates;
  bool _ordersRequestInFlight = false;
  bool _ordersRefreshQueued = false;
  int _totalOrders = 0;
  int _activeOrderCount = 0;
  int _newOrderCount = 0;
  int _pendingOrders = 0;
  int _activePartnerCount = 0;
  int _onlinePartnerCount = 0;
  int _offlinePartnerCount = 0;
  bool _loadingOperationsOrders = true;
  String? _operationsOrdersError;
  List<Map<String, dynamic>> _operationsOrders = const [];
  Map<String, int> _orderCountsByType = const {};
  Map<String, int> _helpdeskStatusCounts = const {};
  int _closedByHelpdeskThisMonth = 0;
  int _closedByAdminThisMonth = 0;
  bool _loadingHelpdeskOverview = true;
  String? _helpdeskOverviewError;

  /// Rich enrollments (name + mobile + optional login email).
  List<Map<String, dynamic>> _tailorProfiles = [];

  /// Legacy: email in [tailorEmails] but not linked to a profile.
  List<String> _tailorOrphanEmails = [];

  /// Legacy: phone in [tailorPhones] but not linked to a profile.
  List<String> _tailorOrphanPhones = [];

  int get _tailorCount =>
      _tailorProfiles.length +
      _tailorOrphanEmails.length +
      _tailorOrphanPhones.length;

  @override
  void initState() {
    super.initState();
    final timer = Stopwatch()..start();
    _logOwnerDashboardTiming('owner_dashboard.init', timer);
    _loadOrders();
    _updates = AdminOrderUpdates(() => _loadOrders(background: true))..start();
    _loadPartnerAvailability();
    _loadTailors();
    _loadHelpdeskOverview();
  }

  @override
  void dispose() {
    _updates.dispose();
    _activeOrdersScrollController.dispose();
    super.dispose();
  }

  Future<void> _loadHelpdeskOverview() async {
    final timer = Stopwatch()..start();
    _logOwnerDashboardTiming('owner_dashboard.helpdesk_overview.start', timer);
    if (mounted) {
      setState(() {
        _loadingHelpdeskOverview = true;
        _helpdeskOverviewError = null;
      });
    }
    try {
      final response = await _callListHelpdeskOrders(<String, dynamic>{
        'limit': 1,
        'includeAdminOverview': true,
      });
      _logOwnerDashboardTiming(
        'owner_dashboard.helpdesk_overview.function_done',
        timer,
      );
      final payload = Map<String, dynamic>.from(response.data as Map);
      final overview = Map<String, dynamic>.from(
        payload['adminOverview'] as Map? ?? const {},
      );
      final statuses = Map<String, dynamic>.from(
        overview['statuses'] as Map? ?? const {},
      );
      if (!mounted) return;
      setState(() {
        _helpdeskStatusCounts = statuses.map(
          (key, value) => MapEntry(key, (value as num?)?.toInt() ?? 0),
        );
        _closedByHelpdeskThisMonth =
            (overview['closedByHelpdeskThisMonth'] as num?)?.toInt() ?? 0;
        _closedByAdminThisMonth =
            (overview['closedByAdminThisMonth'] as num?)?.toInt() ?? 0;
        _loadingHelpdeskOverview = false;
      });
      _logOwnerDashboardTiming(
        'owner_dashboard.helpdesk_overview.ready',
        timer,
      );
    } on FirebaseFunctionsException catch (error) {
      _logOwnerDashboardTiming(
        'owner_dashboard.helpdesk_overview.failed code=${error.code}',
        timer,
      );
      if (!mounted) return;
      setState(() {
        _loadingHelpdeskOverview = false;
        _helpdeskOverviewError = switch (error.code) {
          'permission-denied' =>
            'Configured Admin access is required to view Helpdesk totals.',
          'unauthenticated' =>
            'SuiSakhi could not verify your app session. Sign in again inside the app, then retry.',
          'not-found' =>
            'The staging Helpdesk function is not deployed to this Firebase project.',
          _ =>
            'Helpdesk totals are not available (${error.code}). Check staging Function access and retry.',
        };
      });
    } catch (_) {
      _logOwnerDashboardTiming(
        'owner_dashboard.helpdesk_overview.failed',
        timer,
      );
      if (!mounted) return;
      setState(() {
        _loadingHelpdeskOverview = false;
        _helpdeskOverviewError =
            'Helpdesk totals could not be loaded. Please retry.';
      });
    }
  }

  Future<void> _loadTailors() async {
    final timer = Stopwatch()..start();
    _logOwnerDashboardTiming('owner_dashboard.tailors.start', timer);
    try {
      final doc = await FirebaseFirestore.instance
          .collection('config')
          .doc('admin')
          .get();
      _logOwnerDashboardTiming('owner_dashboard.tailors.firestore_done', timer);
      final data = doc.data() ?? {};
      final profiles = <Map<String, dynamic>>[];
      for (final e in List<dynamic>.from(data['tailorProfiles'] ?? [])) {
        if (e is Map) {
          profiles.add(Map<String, dynamic>.from(e));
        }
      }
      final emails = List<String>.from(
        data['tailorEmails'] ?? [],
      ).map((e) => e.toString().toLowerCase()).toList();
      final rawPhones = List<String>.from(data['tailorPhones'] ?? []);
      final phones = rawPhones
          .map((p) => AppState.normalizePhoneE164(p) ?? p.trim())
          .where((s) => s.isNotEmpty)
          .toList();

      final profileLoginEmails = profiles
          .map((p) => (p['loginEmail'] as String?)?.toLowerCase())
          .whereType<String>()
          .toSet();
      final profileMobiles = profiles
          .map((p) => p['mobile'] as String?)
          .whereType<String>()
          .toSet();

      final orphanEmails = emails
          .where((e) => !profileLoginEmails.contains(e))
          .toList();
      final orphanPhones = phones
          .where((p) => !profileMobiles.contains(p))
          .toList();

      if (mounted) {
        setState(() {
          _tailorProfiles = profiles;
          _tailorOrphanEmails = orphanEmails;
          _tailorOrphanPhones = orphanPhones;
        });
      }
      _logOwnerDashboardTiming('owner_dashboard.tailors.ready', timer);
    } catch (error) {
      _logOwnerDashboardTiming(
        'owner_dashboard.tailors.failed type=${error.runtimeType}',
        timer,
      );
    }
  }

  Future<void> _loadOrders({bool background = false}) async {
    if (_ordersRequestInFlight) {
      _ordersRefreshQueued = true;
      return;
    }
    _ordersRequestInFlight = true;
    final timer = Stopwatch()..start();
    _logOwnerDashboardTiming('owner_dashboard.orders.start', timer);
    if (mounted && !background) {
      setState(() {
        _loadingOperationsOrders = true;
        _operationsOrdersError = null;
      });
    }
    try {
      final response = await _callListHelpdeskOrders(<String, dynamic>{
        'limit': 500,
      });
      _logOwnerDashboardTiming('owner_dashboard.orders.function_done', timer);
      final payload = Map<String, dynamic>.from(response.data as Map);
      final rows = (payload['orders'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
      final active = rows.where((order) => !_isClosedOrder(order)).toList()
        ..sort(_compareOperationsOrders);
      final newOrderCutoff = DateTime.now()
          .subtract(const Duration(hours: 24))
          .millisecondsSinceEpoch;
      final newOrders = active
          .where((order) => _dateMillis(order['createdAt']) >= newOrderCutoff)
          .length;
      final counts = <String, int>{};
      for (final order in rows) {
        final type = (order['orderType'] ?? 'other').toString();
        counts[type] = (counts[type] ?? 0) + 1;
      }
      final pending = rows.where(_needsRouting).length;
      if (mounted) {
        setState(() {
          _totalOrders = rows.length;
          _activeOrderCount = active.length;
          _newOrderCount = newOrders;
          _pendingOrders = pending;
          _operationsOrders = active;
          _orderCountsByType = counts;
          _loadingOperationsOrders = false;
        });
      }
      _logOwnerDashboardTiming('owner_dashboard.orders.ready', timer);
    } on FirebaseFunctionsException catch (error) {
      _logOwnerDashboardTiming(
        'owner_dashboard.orders.failed code=${error.code}',
        timer,
      );
      if (!mounted || background) return;
      setState(() {
        _loadingOperationsOrders = false;
        _operationsOrdersError = switch (error.code) {
          'permission-denied' =>
            'Configured Admin access is required to view service orders.',
          'unauthenticated' =>
            'SuiSakhi could not verify your app session. Sign in again inside the app, then retry.',
          _ => 'All-service order totals are not available. Please retry.',
        };
      });
    } catch (error) {
      _logOwnerDashboardTiming(
        'owner_dashboard.orders.failed type=${error.runtimeType}',
        timer,
      );
      if (!mounted || background) return;
      setState(() {
        _loadingOperationsOrders = false;
        _operationsOrdersError =
            'All-service order totals could not be loaded. Please retry.';
      });
    } finally {
      _ordersRequestInFlight = false;
      if (mounted && _ordersRefreshQueued) {
        _ordersRefreshQueued = false;
        _loadOrders(background: true);
      }
    }
  }

  Future<dynamic> _callListHelpdeskOrders(Map<String, dynamic> payload) async {
    Future<dynamic> call() =>
        WorkspaceCallable.call('listHelpdeskOrders', payload);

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

  Future<void> _loadPartnerAvailability() async {
    try {
      final response = await WorkspaceCallable.call(
        'listHelpdeskOrders',
        <String, dynamic>{'action': 'getAdminPartnerManagement'},
      );
      final payload = Map<String, dynamic>.from(response.data as Map);
      final partners = (payload['partners'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((partner) => Map<String, dynamic>.from(partner));
      var active = 0;
      var online = 0;
      var offline = 0;
      for (final partner in partners) {
        if (partner['isActive'] != true) continue;
        active++;
        if (partner['availabilityTracked'] != true) continue;
        if (partner['isAvailable'] == true) {
          online++;
        } else {
          offline++;
        }
      }
      if (!mounted) return;
      setState(() {
        _activePartnerCount = active;
        _onlinePartnerCount = online;
        _offlinePartnerCount = offline;
      });
    } catch (_) {
      // Keep the rest of the dashboard useful if partner totals are unavailable.
    }
  }

  static bool _isClosedOrder(Map<String, dynamic> order) {
    final status =
        [order['status'], order['workflowStatus'], order['orderStage']]
            .whereType<Object>()
            .join(' ')
            .toLowerCase()
            .replaceAll(RegExp(r'[^a-z]'), '');
    return const [
      'completed',
      'servicecompleted',
      'delivered',
      'cancelled',
      'canceled',
      'closed',
      'resolved',
      'returned',
      'failed',
    ].any(status.contains);
  }

  static bool _needsRouting(Map<String, dynamic> order) {
    if (order['needsRouting'] is bool) return order['needsRouting'] == true;
    final assignment = (order['assignmentStatus'] ?? '')
        .toString()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z]'), '');
    if (const [
      'searching',
      'queuedfordispatch',
      'offered',
      'needsadminfollowup',
      'reassigning',
    ].contains(assignment)) {
      return true;
    }
    final stage =
        [order['status'], order['workflowStatus'], order['orderStage']]
            .whereType<Object>()
            .join(' ')
            .toLowerCase()
            .replaceAll(RegExp(r'[^a-z]'), '');
    return const [
      'awaitingpartner',
      'needsadminfollowup',
      'queued',
      'searching',
      'unassigned',
      'partnerassignment',
      'awaitingnextservice',
      'awaitingdelivery',
      'returnpending',
      'open',
      'new',
    ].any(stage.contains);
  }

  static int _compareOperationsOrders(
    Map<String, dynamic> left,
    Map<String, dynamic> right,
  ) => compareOrderMapsNewestFirst(left, right);

  static int _dateMillis(dynamic value) {
    if (value is num) return value.toInt();
    if (value is DateTime) return value.millisecondsSinceEpoch;
    return DateTime.tryParse(value?.toString() ?? '')?.millisecondsSinceEpoch ??
        0;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildTopBar(context),
              const SizedBox(height: 20),
              _buildHeader(context),
              const SizedBox(height: 28),
              Text('Admin Dashboard', style: AppTextStyles.headlineLarge),
              const SizedBox(height: 4),
              Text(
                'Orders, Partners, customer support and pricing',
                style: AppTextStyles.bodyMedium,
              ),
              const SizedBox(height: 24),
              _buildStatRow(),
              const SizedBox(height: 12),
              _buildPartnerAvailabilityStrip(context),
              const SizedBox(height: 18),
              _buildOrderFollowUp(context),
              const SizedBox(height: 18),
              _buildHelpdeskOverview(context),
              const SizedBox(height: 26),
              Text('Admin workspace', style: AppTextStyles.headlineMedium),
              const SizedBox(height: 16),
              _buildActionGroups(context),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPartnerAvailabilityStrip(BuildContext context) => InkWell(
    onTap: () => context.push('/owner/partner-management'),
    borderRadius: BorderRadius.circular(14),
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.divider),
      ),
      child: Wrap(
        spacing: 14,
        runSpacing: 7,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'Partner availability',
            style: AppTextStyles.titleMedium.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          _availabilityCount(
            Icons.circle,
            '$_onlinePartnerCount online',
            AppColors.success,
          ),
          _availabilityCount(
            Icons.circle,
            '$_offlinePartnerCount offline',
            AppColors.error,
          ),
          Text(
            '$_activePartnerCount active partners',
            style: AppTextStyles.bodySmall,
          ),
        ],
      ),
    ),
  );

  Widget _availabilityCount(IconData icon, String label, Color color) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 10, color: color),
      const SizedBox(width: 5),
      Text(label, style: AppTextStyles.bodySmall.copyWith(color: color)),
    ],
  );

  Widget _buildOrderFollowUp(BuildContext context) {
    final visibleOrders = _operationsOrders.take(6).toList();
    final orderListHeight = (visibleOrders.length * 128.0)
        .clamp(128.0, 320.0)
        .toDouble();
    final serviceSummary = [
      ('Tailoring', _orderCountsByType['tailoring'] ?? 0),
      ('Garment Care', _orderCountsByType['garment_care'] ?? 0),
      ('Quick Care', _orderCountsByType['quick_care'] ?? 0),
      ('Measurements', _orderCountsByType['measurements'] ?? 0),
      ('Other', _orderCountsByType['other'] ?? 0),
    ].where((entry) => entry.$2 > 0).map((entry) => '${entry.$1} ${entry.$2}');
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.event_note_rounded, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Active orders · all services',
                  style: AppTextStyles.titleLarge,
                ),
              ),
              IconButton(
                tooltip: 'Refresh service orders',
                onPressed: _loadingOperationsOrders ? null : _loadOrders,
                icon: const Icon(Icons.refresh_rounded),
              ),
              TextButton(
                onPressed: () => context.push('/support/orders?status=active'),
                child: const Text('View all'),
              ),
            ],
          ),
          Text(
            '$_activeOrderCount active of $_totalOrders recent orders'
            ' · $_newOrderCount new in the last 24 hours'
            '${serviceSummary.isEmpty ? '' : ' · ${serviceSummary.join(' · ')}'}',
            style: AppTextStyles.bodySmall.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          if (_loadingOperationsOrders)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_operationsOrdersError != null)
            Row(
              children: [
                Expanded(
                  child: Text(
                    _operationsOrdersError!,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.error,
                    ),
                  ),
                ),
                TextButton(onPressed: _loadOrders, child: const Text('Retry')),
              ],
            )
          else if (visibleOrders.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Text('No active service orders need follow-up.'),
            )
          else
            SizedBox(
              height: orderListHeight,
              child: Scrollbar(
                controller: _activeOrdersScrollController,
                thumbVisibility: true,
                thickness: 4,
                radius: const Radius.circular(8),
                child: ListView.separated(
                  controller: _activeOrdersScrollController,
                  primary: false,
                  padding: const EdgeInsets.only(right: 8, bottom: 2),
                  itemCount: visibleOrders.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 2),
                  itemBuilder: (context, index) =>
                      _activeOrderTile(context, visibleOrders[index]),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _activeOrderTile(BuildContext context, Map<String, dynamic> order) {
    final dueDate = DateTime.tryParse(
      (order['expectedCompletionAt'] ?? '').toString(),
    );
    final dueLabel = dueDate == null
        ? 'Delivery / completion date not set — follow up'
        : 'Target: ${_shortDate(dueDate)}';
    final service = switch ((order['orderType'] ?? 'other').toString()) {
      'tailoring' => 'Tailoring',
      'garment_care' => 'Garment Care',
      'quick_care' => 'Quick Care',
      'measurements' => 'Measurements',
      _ => 'Other / brand',
    };
    final orderNumber = (order['orderNumber'] ?? order['orderId'] ?? '')
        .toString();
    final shortOrderNumber = orderNumber.length > 20
        ? orderNumber.substring(0, 20)
        : orderNumber;
    final pincode = (order['servicePincode'] ?? '').toString().trim();
    final assigned = (order['assignedPartnerName'] ?? '').toString().trim();
    final createdAt = DateTime.tryParse((order['createdAt'] ?? '').toString());
    return InkWell(
      onTap: () {
        final orderId = (order['orderId'] ?? '').toString().trim();
        final orderType = (order['orderType'] ?? 'all').toString();
        if (orderType == 'tailoring' && orderId.isNotEmpty) {
          context.push(
            '/owner/order-routing?orderId=${Uri.encodeQueryComponent(orderId)}',
          );
          return;
        }
        context.push(
          '/support/orders?type=${Uri.encodeQueryComponent(orderType)}'
          '&status=active'
          '${orderId.isEmpty ? '' : '&orderId=${Uri.encodeQueryComponent(orderId)}'}',
        );
      },
      borderRadius: BorderRadius.circular(12),
      child: Container(
        margin: const EdgeInsets.only(top: 7),
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF8FA),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '$service · $shortOrderNumber',
                    style: AppTextStyles.titleMedium.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(
                  (order['status'] ?? 'Status unavailable').toString(),
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              [
                (order['customerName'] ?? 'Customer').toString(),
                if (pincode.isNotEmpty) 'PIN $pincode',
                if (assigned.isNotEmpty) 'Partner: $assigned',
              ].join(' · '),
              style: AppTextStyles.bodySmall,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              dueLabel,
              style: AppTextStyles.bodySmall.copyWith(
                color: dueDate == null
                    ? AppColors.error
                    : AppColors.textSecondary,
                fontWeight: dueDate == null ? FontWeight.w600 : null,
              ),
            ),
            if (createdAt != null)
              Text(
                'Placed: ${_shortDate(createdAt)}',
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
          ],
        ),
      ),
    );
  }

  static String _shortDate(DateTime value) {
    final date = value.toLocal();
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  Widget _buildHelpdeskOverview(BuildContext context) {
    const metrics = <(String, String, Color)>[
      ('Open', 'Open', Color(0xFFE58A19)),
      ('In progress', 'In Progress', Color(0xFF2878C8)),
      ('Waiting customer', 'Waiting Customer', Color(0xFF7956A8)),
      ('Escalated', 'Escalated', Color(0xFFD64A4A)),
      ('Resolved', 'Resolved', Color(0xFF44946A)),
      ('Closed', 'Closed', Color(0xFF697386)),
    ];
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.support_agent_rounded, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Helpdesk overview',
                  style: AppTextStyles.titleLarge,
                ),
              ),
              IconButton(
                tooltip: 'Refresh Helpdesk totals',
                onPressed: _loadingHelpdeskOverview
                    ? null
                    : _loadHelpdeskOverview,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          if (_loadingHelpdeskOverview)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 18),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_helpdeskOverviewError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                _helpdeskOverviewError!,
                style: AppTextStyles.bodySmall.copyWith(color: AppColors.error),
              ),
            )
          else ...[
            LayoutBuilder(
              builder: (context, constraints) {
                final width = (constraints.maxWidth - 10) / 2;
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: metrics.map((metric) {
                    return InkWell(
                      onTap: () => context.push('/owner/support-requests'),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        width: width,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: metric.$3.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Text(
                              '${_helpdeskStatusCounts[metric.$2] ?? 0}',
                              style: TextStyle(
                                color: metric.$3,
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                metric.$1,
                                style: AppTextStyles.bodySmall,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                );
              },
            ),
            const SizedBox(height: 10),
            Text(
              'Resolved / closed this month · Helpdesk: $_closedByHelpdeskThisMonth  |  Admin: $_closedByAdminThisMonth',
              style: AppTextStyles.bodySmall.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Role attribution starts with this rollout; earlier case closures are not included.',
              style: AppTextStyles.bodySmall.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 10),
          ],
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => context.push('/owner/support-requests'),
                icon: const Icon(Icons.inbox_outlined),
                label: const Text('Open Helpdesk'),
              ),
              FilledButton.tonalIcon(
                onPressed: () => context.push('/owner/customer-360'),
                icon: const Icon(Icons.person_search_outlined),
                label: const Text('Customer 360°'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar(BuildContext context) {
    return Row(
      children: [
        IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/home');
            }
          },
        ),

        const SizedBox(width: 8),

        Expanded(
          child: Center(
            child: Text(
              'SuiSakhi',
              style: AppTextStyles.headlineMedium.copyWith(
                color: AppColors.primary,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),

        const SizedBox(width: 48),
      ],
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Welcome, SuiSakhi Admin', style: AppTextStyles.bodyMedium),
              ListenableBuilder(
                listenable: AppState.instance,
                builder: (context2, child) => Text(
                  AppState.instance.displayName,
                  style: AppTextStyles.displayMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
        GestureDetector(
          onTap: () => _showOwnerDetailsDialog(context),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFFF5A623).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: const Color(0xFFF5A623).withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.store_rounded,
                  color: Color(0xFFF5A623),
                  size: 16,
                ),
                const SizedBox(width: 6),
                Text(
                  'SuiSakhi Admin',
                  style: AppTextStyles.labelMedium.copyWith(
                    color: const Color(0xFFF5A623),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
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
    );
  }

  void _showOwnerDetailsDialog(BuildContext context) {
    final p = AppState.instance.profile;
    final nameCtrl = TextEditingController(text: p?.name ?? '');
    final emailCtrl = TextEditingController(
      text: p?.email ?? FirebaseAuth.instance.currentUser?.email ?? '',
    );
    final upiCtrl = TextEditingController(text: p?.payoutUpiId ?? '');
    var notifyWa = p?.notifyWhatsApp ?? true;
    final formKey = GlobalKey<FormState>();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Owner details'),
          content: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    controller: nameCtrl,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Full name',
                      border: OutlineInputBorder(),
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                    ),
                    validator: (v) =>
                        v == null || v.trim().isEmpty ? 'Required' : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Email',
                      border: OutlineInputBorder(),
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: upiCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Payout UPI ID (optional)',
                      border: OutlineInputBorder(),
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Order updates via WhatsApp'),
                    value: notifyWa,
                    onChanged: (v) => setDialogState(() => notifyWa = v),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                if (!formKey.currentState!.validate()) return;
                final existing = AppState.instance.profile;
                AppState.instance.setProfile(
                  UserProfile(
                    name: nameCtrl.text.trim(),
                    gender: existing?.gender ?? Gender.female,
                    age: existing?.age ?? 0,
                    role: existing?.role ?? UserRole.owner,
                    avatarPath: existing?.avatarPath,
                    email: emailCtrl.text.trim().isEmpty
                        ? null
                        : emailCtrl.text.trim(),
                    photoUrl: existing?.photoUrl,
                    notifyWhatsApp: notifyWa,
                    payoutUpiId: upiCtrl.text.trim().isEmpty
                        ? null
                        : upiCtrl.text.trim(),
                    deliveryAddress: existing?.deliveryAddress,
                  ),
                );
                await AppState.instance.saveUserProfile();
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                if (!context.mounted) return;
                setState(() {});
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Owner details saved'),
                    backgroundColor: AppColors.success,
                  ),
                );
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    ).then((_) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        nameCtrl.dispose();
        emailCtrl.dispose();
        upiCtrl.dispose();
      });
    });
  }

  Widget _buildStatRow() {
    final stats = [
      (
        'Active Orders',
        '$_activeOrderCount',
        Icons.receipt_long_rounded,
        AppColors.primary,
        () => context.push('/support/orders?status=active'),
      ),
      (
        'Partners Online',
        '$_onlinePartnerCount',
        Icons.content_cut_rounded,
        const Color(0xFF4CAF50),
        () => context.push('/owner/partner-management'),
      ),
      (
        'Pending Routing',
        '$_pendingOrders',
        Icons.access_time_rounded,
        const Color(0xFFF5A623),
        () => context.push('/support/orders?status=pending_routing'),
      ),
    ];
    return Row(
      children: stats.map((s) {
        final card = Container(
          margin: EdgeInsets.only(right: s == stats.last ? 0 : 10),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: AppColors.cardShadow,
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(s.$3, color: s.$4, size: 22),
              const SizedBox(height: 8),
              Text(
                s.$2,
                style: AppTextStyles.displayMedium.copyWith(
                  color: s.$4,
                  fontSize: 22,
                ),
              ),
              Text(
                s.$1,
                style: AppTextStyles.bodySmall,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                'tap to view',
                style: AppTextStyles.bodySmall.copyWith(
                  color: s.$4,
                  fontSize: 10,
                ),
              ),
            ],
          ),
        );
        return Expanded(
          child: GestureDetector(
            onTap: s.$5,
            behavior: HitTestBehavior.opaque,
            child: card,
          ),
        );
      }).toList(),
    );
  }

  void _showTailorsSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.divider,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  const Icon(
                    Icons.content_cut_rounded,
                    color: Color(0xFF4CAF50),
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Enrolled Tailors',
                      style: AppTextStyles.headlineMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    '$_tailorCount total',
                    style: AppTextStyles.bodySmall,
                    maxLines: 1,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (_tailorCount == 0)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Center(
                    child: Text(
                      'No tailors enrolled yet.',
                      style: AppTextStyles.bodyMedium,
                    ),
                  ),
                )
              else
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _tailorCount,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final pc = _tailorProfiles.length;
                    final po = _tailorOrphanPhones.length;
                    if (i < pc) {
                      final p = _tailorProfiles[i];
                      final fn = (p['firstName'] as String? ?? '').trim();
                      final ln = (p['lastName'] as String? ?? '').trim();
                      final displayName = '$fn $ln'.trim();
                      final mob = p['mobile'] as String? ?? '';
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(
                          backgroundColor: const Color(
                            0xFF4CAF50,
                          ).withValues(alpha: 0.15),
                          child: const Icon(
                            Icons.person_rounded,
                            color: Color(0xFF4CAF50),
                            size: 20,
                          ),
                        ),
                        title: Text(
                          displayName.isEmpty ? 'Tailor' : displayName,
                          style: AppTextStyles.titleMedium,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          mob,
                          style: AppTextStyles.bodySmall.copyWith(fontSize: 12),
                        ),
                        trailing: IconButton(
                          icon: const Icon(
                            Icons.remove_circle_outline_rounded,
                            color: Colors.red,
                            size: 22,
                          ),
                          tooltip: 'Remove tailor',
                          onPressed: () async {
                            final messenger = ScaffoldMessenger.of(context);

                            await AppState.instance.removeTailorPhone(mob);
                            await _loadTailors();

                            if (!mounted) return;

                            setSheetState(() {});
                            setState(() {});

                            messenger.showSnackBar(
                              const SnackBar(
                                content: Text('Tailor removed'),
                                backgroundColor: Colors.red,
                              ),
                            );
                          },
                        ),
                      );
                    }
                    if (i < pc + po) {
                      final phone = _tailorOrphanPhones[i - pc];
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(
                          backgroundColor: const Color(
                            0xFF4CAF50,
                          ).withValues(alpha: 0.15),
                          child: const Icon(
                            Icons.phone_rounded,
                            color: Color(0xFF4CAF50),
                            size: 20,
                          ),
                        ),
                        title: Text('Tailor', style: AppTextStyles.titleMedium),
                        subtitle: Text(
                          phone,
                          style: AppTextStyles.bodySmall.copyWith(fontSize: 12),
                        ),
                        trailing: IconButton(
                          icon: const Icon(
                            Icons.remove_circle_outline_rounded,
                            color: Colors.red,
                            size: 22,
                          ),
                          tooltip: 'Remove tailor',
                          onPressed: () async {
                            final messenger = ScaffoldMessenger.of(context);

                            await AppState.instance.removeTailorPhone(phone);
                            await _loadTailors();

                            if (!mounted) return;

                            setSheetState(() {});
                            setState(() {});

                            messenger.showSnackBar(
                              const SnackBar(
                                content: Text('Tailor removed'),
                                backgroundColor: Colors.red,
                              ),
                            );
                          },
                        ),
                      );
                    }
                    final email = _tailorOrphanEmails[i - pc - po];
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        backgroundColor: const Color(
                          0xFF4CAF50,
                        ).withValues(alpha: 0.15),
                        child: const Icon(
                          Icons.history_rounded,
                          color: Color(0xFF4CAF50),
                          size: 20,
                        ),
                      ),
                      title: Text(
                        'Tailor (legacy)',
                        style: AppTextStyles.titleMedium,
                      ),
                      subtitle: Text(
                        'Re-enroll with name & mobile',
                        style: AppTextStyles.bodySmall.copyWith(fontSize: 11),
                      ),
                      trailing: IconButton(
                        icon: const Icon(
                          Icons.remove_circle_outline_rounded,
                          color: Colors.red,
                          size: 22,
                        ),
                        tooltip: 'Remove tailor',
                        onPressed: () async {
                          final messenger = ScaffoldMessenger.of(context);

                          await AppState.instance.removeTailor(email);
                          await _loadTailors();

                          if (!mounted) return;

                          setSheetState(() {});
                          setState(() {});

                          messenger.showSnackBar(
                            const SnackBar(
                              content: Text('Tailor removed'),
                              backgroundColor: Colors.red,
                            ),
                          );
                        },
                      ),
                    );
                  },
                ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  icon: const Icon(Icons.person_add_rounded),
                  label: const Text('Enroll New Tailor'),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _showEnrollTailorDialog(context);
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActionGroups(BuildContext context) {
    final groups =
        <
          ({
            String title,
            String summary,
            IconData icon,
            Color color,
            List<(String, IconData, Color, VoidCallback)> actions,
          })
        >[
          (
            title: 'Customers & Helpdesk',
            summary: 'Customer 360°, support cases and staff access',
            icon: Icons.support_agent_rounded,
            color: const Color(0xFFAB47BC),
            actions: [
              (
                'Customer 360°',
                Icons.person_search_outlined,
                const Color(0xFFAB47BC),
                () => context.push('/owner/customer-360'),
              ),
              (
                'Support Requests',
                Icons.inbox_outlined,
                const Color(0xFFAB47BC),
                () => context.push('/owner/support-requests'),
              ),
              (
                'Helpdesk Access',
                Icons.manage_accounts_outlined,
                const Color(0xFFAB47BC),
                () => context.push('/owner/support-access'),
              ),
            ],
          ),
          (
            title: 'Partner Applications & Access',
            summary: 'Review onboarding, partner activity and current work',
            icon: Icons.assignment_outlined,
            color: const Color(0xFFFF9800),
            actions: [
              (
                'Partner Management',
                Icons.groups_2_outlined,
                const Color(0xFF00897B),
                () => context.push('/owner/partner-management'),
              ),
              (
                'Partner Applications',
                Icons.assignment_outlined,
                const Color(0xFFFF9800),
                () => context.push('/owner/partner-applications'),
              ),
              (
                'Partner Catalogue Review',
                Icons.rate_review_outlined,
                const Color(0xFF673AB7),
                () => context.push('/owner/catalogue'),
              ),
              (
                'Legacy Tailor Access',
                Icons.content_cut_rounded,
                const Color(0xFF4CAF50),
                () => _showTailorsSheet(context),
              ),
              (
                'Delivery Partners',
                Icons.delivery_dining_rounded,
                const Color(0xFF00BCD4),
                () => _showDeliveryPartnersSheet(context),
              ),
            ],
          ),
          (
            title: 'Rates & Payments',
            summary: 'Service pricing, rates and partner payouts',
            icon: Icons.payments_rounded,
            color: AppColors.primary,
            actions: [
              (
                'Stitching Rates Pricing',
                Icons.payments_rounded,
                AppColors.primary,
                () => context.push('/owner/rates'),
              ),
              (
                'Garment Care Pricing',
                Icons.price_change_outlined,
                const Color(0xFF8E44AD),
                () => context.push('/owner/garment-care/pricing'),
              ),
              (
                'Quick Care & Home Services',
                Icons.home_repair_service_outlined,
                const Color(0xFF009688),
                () => context.push('/owner/quick-care/pricing'),
              ),
              (
                'Payments & payouts',
                Icons.account_balance_wallet_outlined,
                const Color(0xFF795548),
                () => context.push('/owner/payouts'),
              ),
            ],
          ),
          (
            title: 'Orders & Routing',
            summary: 'PIN-based assignment, service and delivery routing',
            icon: Icons.route_outlined,
            color: const Color(0xFF4CAF50),
            actions: [
              (
                'Special Order Management',
                Icons.event_note_outlined,
                const Color(0xFF795548),
                () => context.push('/owner/special-orders'),
              ),
              (
                'Tailor Order Routing',
                Icons.receipt_long_rounded,
                const Color(0xFF4CAF50),
                () => context.push('/owner/order-routing'),
              ),
              (
                'Garment Care Order Routing',
                Icons.local_laundry_service_outlined,
                const Color(0xFF8E44AD),
                () => context.push('/owner/garment-care/routing'),
              ),
              (
                'Quick Care Orders & Status',
                Icons.home_repair_service_outlined,
                const Color(0xFF009688),
                () => context.push('/support/orders?type=quick_care'),
              ),
              (
                'Other / Brand Orders & Status',
                Icons.storefront_outlined,
                const Color(0xFF795548),
                () => context.push('/support/orders?type=other'),
              ),
              (
                'Delivery Settings',
                Icons.tune_rounded,
                const Color(0xFF9C27B0),
                () => _showDeliverySettingsDialog(context),
              ),
            ],
          ),
          (
            title: 'Catalogue, Templates & Home',
            summary: 'Designs, service templates and customer home groups',
            icon: Icons.dashboard_customize_outlined,
            color: const Color(0xFF009688),
            actions: [
              (
                'Dress designs',
                Icons.checkroom_outlined,
                const Color(0xFFE91E63),
                () => context.push('/owner/designs'),
              ),
              (
                'Garment Care Templates',
                Icons.note_alt_outlined,
                const Color(0xFF8E44AD),
                () => context.push('/owner/garment-care/completion-templates'),
              ),
              (
                'Customer Home Groups',
                Icons.dashboard_customize_outlined,
                const Color(0xFF009688),
                () => context.push('/owner/customer-home'),
              ),
              (
                'Privacy & Legal Templates',
                Icons.policy_outlined,
                const Color(0xFFB20B68),
                () => context.push('/owner/security-templates'),
              ),
            ],
          ),
        ];

    return Column(
      children: [
        for (final group in groups)
          Card(
            color: AppColors.surface,
            margin: const EdgeInsets.only(bottom: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: AppColors.divider),
            ),
            child: ExpansionTile(
              leading: CircleAvatar(
                backgroundColor: group.color.withValues(alpha: 0.1),
                child: Icon(group.icon, color: group.color),
              ),
              title: Text(
                group.title,
                style: AppTextStyles.titleMedium.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(group.summary, style: AppTextStyles.bodySmall),
              childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              children: [
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    childAspectRatio: 1.55,
                  ),
                  itemCount: group.actions.length,
                  itemBuilder: (context, index) =>
                      _buildActionTile(group.actions[index]),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildActionTile((String, IconData, Color, VoidCallback) action) =>
      InkWell(
        onTap: action.$4,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: action.$3.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: action.$3.withValues(alpha: 0.25)),
          ),
          child: Row(
            children: [
              Icon(action.$2, color: action.$3, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  action.$1,
                  style: AppTextStyles.titleMedium.copyWith(
                    color: action.$3,
                    fontSize: 12,
                    height: 1.2,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      );

  void _showEnrollTailorDialog(BuildContext context) {
    final firstCtrl = TextEditingController();
    final lastCtrl = TextEditingController();
    final mobileCtrl = TextEditingController();
    final loginEmailCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Enroll Tailor'),
        content: SingleChildScrollView(
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'First name, last name and mobile are required. '
                  'Optional Google sign-in email is stored for access only — it is not shown in the tailor list.',
                  style: TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: firstCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'First name',
                    border: OutlineInputBorder(),
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                  ),
                  validator: (v) =>
                      v == null || v.trim().isEmpty ? 'Required' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: lastCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Last name',
                    border: OutlineInputBorder(),
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                  ),
                  validator: (v) =>
                      v == null || v.trim().isEmpty ? 'Required' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: mobileCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Mobile number',
                    hintText: '+91… or local digits',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.phone_rounded),
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                  ),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) return 'Required';
                    if (AppState.normalizePhoneE164(v.trim()) == null) {
                      return 'Enter a valid number with country code if needed';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: loginEmailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Google sign-in email (optional)',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.email_outlined),
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                  ),
                  validator: (v) {
                    final t = v?.trim() ?? '';
                    if (t.isEmpty) return null;
                    if (!t.contains('@')) return 'Invalid email';
                    return null;
                  },
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              if (!formKey.currentState!.validate()) return;
              final login = loginEmailCtrl.text.trim();
              await AppState.instance.enrollTailorWithProfile(
                firstName: firstCtrl.text,
                lastName: lastCtrl.text,
                phoneRaw: mobileCtrl.text.trim(),
                loginEmail: login.isEmpty ? null : login,
              );
              if (!ctx.mounted) return;
              Navigator.pop(ctx);
              await _loadTailors();
              if (!context.mounted) return;
              setState(() {});
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Tailor enrolled'),
                  backgroundColor: AppColors.success,
                ),
              );
            },
            child: const Text('Enroll'),
          ),
        ],
      ),
    ).then((_) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        firstCtrl.dispose();
        lastCtrl.dispose();
        mobileCtrl.dispose();
        loginEmailCtrl.dispose();
      });
    });
  }

  // ── Delivery Partners Sheet ──────────────────────────────────────────────
  List<String> _deliveryEmails = [];

  Future<void> _loadDeliveryPartners() async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('config')
          .doc('admin')
          .get();
      final emails = List<String>.from(doc.data()?['deliveryEmails'] ?? []);
      if (mounted) setState(() => _deliveryEmails = emails);
    } catch (_) {}
  }

  void _showDeliveryPartnersSheet(BuildContext context) {
    _loadDeliveryPartners().then((_) {
      if (!mounted || !context.mounted) return;

      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setSheetState) => Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.divider,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Icon(
                      Icons.delivery_dining_rounded,
                      color: Color(0xFF00BCD4),
                      size: 22,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Delivery Partners',
                      style: AppTextStyles.headlineMedium,
                    ),
                    const Spacer(),
                    Text(
                      '${_deliveryEmails.length} enrolled',
                      style: AppTextStyles.bodySmall,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (_deliveryEmails.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: Text(
                        'No delivery partners enrolled yet.',
                        style: AppTextStyles.bodyMedium,
                      ),
                    ),
                  )
                else
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _deliveryEmails.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final email = _deliveryEmails[i];
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(
                          backgroundColor: const Color(
                            0xFF00BCD4,
                          ).withValues(alpha: 0.15),
                          child: const Icon(
                            Icons.delivery_dining_rounded,
                            color: Color(0xFF00BCD4),
                            size: 20,
                          ),
                        ),
                        title: Text(email, style: AppTextStyles.titleMedium),
                        trailing: IconButton(
                          icon: const Icon(
                            Icons.remove_circle_outline_rounded,
                            color: Colors.red,
                            size: 22,
                          ),
                          onPressed: () async {
                            final messenger = ScaffoldMessenger.of(context);

                            await AppState.instance.removeDeliveryPartner(
                              email,
                            );

                            if (!mounted) return;

                            setSheetState(() => _deliveryEmails.remove(email));
                            setState(() {});

                            messenger.showSnackBar(
                              SnackBar(
                                content: Text('$email removed'),
                                backgroundColor: Colors.red,
                              ),
                            );
                          },
                        ),
                      );
                    },
                  ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.person_add_rounded),
                    label: const Text('Enroll Delivery Partner'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF00BCD4),
                    ),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _showEnrollDeliveryDialog(context);
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    });
  }

  void _showEnrollDeliveryDialog(BuildContext context) {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Enroll Delivery Partner'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Enter the delivery partner\'s email (must match the email on their account / profile if they use email-based routing).\nThey get Delivery access when this email is in config.\nA 30-day subscription will be activated.',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: controller,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'Partner\'s Email',
                hintText: 'partner@gmail.com',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.email_outlined),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              final email = controller.text.trim();
              if (email.isEmpty || !email.contains('@')) return;

              final messenger = ScaffoldMessenger.of(context);

              Navigator.pop(ctx);

              await AppState.instance.enrollDeliveryPartner(email);
              await _loadDeliveryPartners();

              if (!mounted) return;

              messenger.showSnackBar(
                SnackBar(
                  content: Text('$email enrolled as Delivery Partner'),
                  backgroundColor: const Color(0xFF00BCD4),
                ),
              );
            },
            child: const Text('Enroll'),
          ),
        ],
      ),
    ).then(
      (_) => WidgetsBinding.instance.addPostFrameCallback(
        (_) => controller.dispose(),
      ),
    );
  }

  // ── Delivery Settings Dialog ─────────────────────────────────────────────
  void _showDeliverySettingsDialog(BuildContext context) async {
    final settings = await AppState.instance.getDeliverySettings();
    if (!mounted || !context.mounted) return;
    final feeCtrl = TextEditingController(
      text: settings['feePerOrder']!.toStringAsFixed(0),
    );
    final subCtrl = TextEditingController(
      text: settings['subscriptionFee']!.toStringAsFixed(0),
    );
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delivery Settings'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Fee paid to delivery partner per order:',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: feeCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Per delivery fee',
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                  prefixText: '₹ ',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Monthly subscription fee charged to partner:',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: subCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Monthly subscription',
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                  prefixText: '₹ ',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              final fee = double.tryParse(feeCtrl.text.trim()) ?? 50;
              final sub = double.tryParse(subCtrl.text.trim()) ?? 500;
              Navigator.pop(ctx);
              await AppState.instance.saveDeliverySettings(
                feePerOrder: fee,
                subscriptionFee: sub,
              );
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Delivery settings saved'),
                  backgroundColor: AppColors.success,
                ),
              );
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      feeCtrl.dispose();
      subCtrl.dispose();
    });
  }
}
