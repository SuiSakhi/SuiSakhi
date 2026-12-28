import '../../services/workspace_callable.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:go_router/go_router.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_text_styles.dart';
import '../../core/garment_measurement_catalog.dart';
import '../../core/handwritten_measurement_parser.dart';
import '../../core/order_measurement_templates.dart';
import '../../core/partner_task_visibility.dart';
import '../../services/order_lifecycle_service.dart';
import '../../services/order_pickup_photo_service.dart';
import '../../services/partner_workspace_service.dart';
import '../../widgets/orders/delivery_pin_dialog.dart';
import '../../widgets/orders/optional_pickup_photo_dialog.dart';
import '../../widgets/orders/order_stage_progress.dart';
import '../../widgets/partner/partner_availability_card.dart';
import '../../widgets/partner/partner_workflow_stage_summary.dart';
import '../../widgets/partner/measurement_partner_tailor_instructions.dart';
import 'order_measurement_template_preview_dialog.dart';

bool _measurementAppointmentIsUpcoming(Map<String, dynamic> order) {
  final appointment = DateTime.tryParse(
    (order['measurementAppointmentAt'] ?? '').toString(),
  )?.toLocal();
  if (appointment == null) return false;
  if (order['measurementMethod'] == 'video_appointment') {
    return appointment.isAfter(DateTime.now());
  }
  final window = order['measurementAppointmentWindow']?.toString();
  final endHour = switch (window) {
    'morning_9_1' => 13,
    'evening_4_7' => 19,
    _ => appointment.hour < 14 ? 13 : 19,
  };
  return DateTime(
    appointment.year,
    appointment.month,
    appointment.day,
    endHour,
  ).isAfter(DateTime.now());
}

class MeasurementPartnerAssignmentsScreen extends StatefulWidget {
  const MeasurementPartnerAssignmentsScreen({
    super.key,
    required this.accountId,
    required this.profileId,
    this.partnerName,
  });

  final String accountId;
  final String profileId;
  final String? partnerName;

  @override
  State<MeasurementPartnerAssignmentsScreen> createState() =>
      _MeasurementPartnerAssignmentsScreenState();
}

class _MeasurementPartnerAssignmentsScreenState
    extends State<MeasurementPartnerAssignmentsScreen> {
  late Future<MeasurementPartnerWorkspaceData> _assignmentsFuture;
  late Future<String> _partnerNameFuture;
  String _pinFilter = '';
  String _orderCategory = 'active';
  bool _availabilityLoaded = false;
  bool _availabilityReady = false;
  bool _availableForOrders = false;
  bool _availabilitySaving = false;
  String? _availabilityError;
  List<AvailabilitySlot> _availabilitySlots = const [];
  bool _deliveryAvailableForOrders = false;
  bool _deliveryAvailabilitySaving = false;
  List<AvailabilitySlot> _deliveryAvailabilitySlots = const [];

  @override
  void initState() {
    super.initState();
    final suppliedPartnerName = widget.partnerName?.trim() ?? '';
    _partnerNameFuture = suppliedPartnerName.isNotEmpty
        ? Future.value(suppliedPartnerName)
        : PartnerWorkspaceService.requirePartnerProfile(
            accountId: widget.accountId,
            profileId: widget.profileId,
          ).then((profile) => profile.businessDisplayName);
    _reload();
    _loadAvailability();
  }

  Future<void> _loadAvailability() async {
    try {
      final profile = await FirebaseFirestore.instance
          .collection('accounts')
          .doc(widget.accountId)
          .collection('profiles')
          .doc(widget.profileId)
          .get();
      final data = profile.data() ?? const <String, dynamic>{};
      final activeAndApproved =
          data['role'] == 'partner' &&
          data['partnerType'] == 'measurementPartner' &&
          data['status'] == 'active' &&
          data['operationalStatus'] == 'active' &&
          data['activationStatus'] == 'active' &&
          data['approvalStatus'] == 'approved' &&
          data['kycStatus'] == 'verified';
      final partnerData = data['partnerData'] is Map
          ? Map<String, dynamic>.from(data['partnerData'] as Map)
          : const <String, dynamic>{};
      final extensions = partnerData['extensions'] is Map
          ? Map<String, dynamic>.from(partnerData['extensions'] as Map)
          : const <String, dynamic>{};
      final measurementDetails = extensions['measurementPartner'] is Map
          ? Map<String, dynamic>.from(extensions['measurementPartner'] as Map)
          : const <String, dynamic>{};
      final operational = measurementDetails['operational'] is Map
          ? Map<String, dynamic>.from(measurementDetails['operational'] as Map)
          : const <String, dynamic>{};
      if (!mounted) return;
      setState(() {
        _availabilityReady = activeAndApproved;
        _availableForOrders =
            activeAndApproved && data['availabilityStatus'] == 'available';
        _availabilitySlots = readPartnerAvailabilitySlots(
          data,
          extensionKey: 'measurementPartner',
        );
        _deliveryAvailableForOrders =
            activeAndApproved &&
            (data['measurementDeliveryAvailabilityStatus'] == 'available' ||
                operational['deliveryAvailableForOrders'] == true);
        _deliveryAvailabilitySlots = readPartnerAvailabilitySlots(
          data,
          extensionKey: 'measurementPartner',
          slotsField: 'deliveryAvailabilitySlots',
        );
        _availabilityLoaded = true;
        _availabilityError = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _availabilityLoaded = true;
        _availabilityError = 'Could not load availability. Tap to retry.';
      });
    }
  }

  Future<void> _setAvailability(bool available) =>
      _saveAvailability(available, _availabilitySlots);

  Future<void> _editAvailabilityHours() async {
    final slots = await showPartnerAvailabilityHoursDialog(
      context,
      title: 'Measurement Partner working hours',
      initialSlots: _availabilitySlots,
    );
    if (slots == null) return;
    await _saveAvailability(_availableForOrders, slots);
  }

  Future<void> _saveAvailability(
    bool available,
    List<AvailabilitySlot> slots, {
    bool forDelivery = false,
  }) async {
    if (_availabilitySaving ||
        _deliveryAvailabilitySaving ||
        (available && !_availabilityReady)) {
      return;
    }
    setState(() {
      if (forDelivery) {
        _deliveryAvailabilitySaving = true;
      } else {
        _availabilitySaving = true;
      }
      _availabilityError = null;
    });
    try {
      await WorkspaceCallable.call('setTailorAvailability', {
        'accountId': widget.accountId,
        'profileId': widget.profileId,
        'partnerType': 'measurementPartner',
        'availabilityType': forDelivery ? 'delivery' : 'measurement',
        'available': available,
        'availabilitySlots': slots,
      });
      if (!mounted) return;
      setState(() {
        if (forDelivery) {
          _deliveryAvailableForOrders = available;
          _deliveryAvailabilitySlots = slots;
          _deliveryAvailabilitySaving = false;
        } else {
          _availableForOrders = available;
          _availabilitySlots = slots;
          _availabilitySaving = false;
        }
      });
    } on FirebaseFunctionsException catch (error) {
      if (!mounted) return;
      setState(() {
        if (forDelivery) {
          _deliveryAvailabilitySaving = false;
        } else {
          _availabilitySaving = false;
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.message ?? 'Could not update availability.'),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (forDelivery) {
          _deliveryAvailabilitySaving = false;
        } else {
          _availabilitySaving = false;
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not update availability. Please retry.'),
        ),
      );
    }
  }

  Widget _availabilityControl() => PartnerAvailabilityCard(
    title: 'Measurement availability',
    compact: true,
    available: _availableForOrders,
    loaded: _availabilityLoaded,
    saving: _availabilitySaving,
    enabled: _availabilityReady,
    slots: _availabilitySlots,
    error:
        _availabilityError ??
        (_availabilityLoaded && !_availabilityReady
            ? 'An approved, active Measurement Partner profile is required.'
            : null),
    onRetry: _loadAvailability,
    onAvailabilityChanged: _setAvailability,
    onEditHours: _editAvailabilityHours,
  );

  Future<void> _editDeliveryAvailabilityHours() async {
    final slots = await showPartnerAvailabilityHoursDialog(
      context,
      title: 'Pickup and delivery working hours',
      initialSlots: _deliveryAvailabilitySlots,
    );
    if (slots == null) return;
    await _saveAvailability(
      _deliveryAvailableForOrders,
      slots,
      forDelivery: true,
    );
  }

  Widget _deliveryAvailabilityControl() => PartnerAvailabilityCard(
    title: 'Pickup and delivery availability',
    compact: true,
    available: _deliveryAvailableForOrders,
    loaded: _availabilityLoaded,
    saving: _deliveryAvailabilitySaving,
    enabled: _availabilityReady,
    slots: _deliveryAvailabilitySlots,
    error:
        _availabilityError ??
        (_availabilityLoaded && !_availabilityReady
            ? 'An approved, active Measurement Partner profile is required.'
            : null),
    onRetry: _loadAvailability,
    onAvailabilityChanged: (available) => _saveAvailability(
      available,
      _deliveryAvailabilitySlots,
      forDelivery: true,
    ),
    onEditHours: _editDeliveryAvailabilityHours,
  );

  void _reload() {
    _assignmentsFuture = OrderLifecycleService.getMeasurementPartnerAssignments(
      accountId: widget.accountId,
      profileId: widget.profileId,
    );
  }

  Future<void> _refresh() async {
    setState(_reload);
    await _assignmentsFuture;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        centerTitle: true,
        title: FutureBuilder<String>(
          future: _partnerNameFuture,
          builder: (context, snapshot) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Partner Workspace',
                style: Theme.of(context).textTheme.labelSmall,
              ),
              Text(
                snapshot.data ?? 'Measurement Partner',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ],
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Partner account',
            onPressed: () => context.push(
              '/partner/account?accountId=${Uri.encodeQueryComponent(widget.accountId)}&profileId=${Uri.encodeQueryComponent(widget.profileId)}&category=measurementPartner',
            ),
            icon: const Icon(Icons.account_circle_outlined),
          ),
        ],
      ),
      body: FutureBuilder<MeasurementPartnerWorkspaceData>(
        future: _assignmentsFuture,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: const [
                  SizedBox(height: 180),
                  Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Could not load measurement assignments. Pull down to retry.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final workspace = snapshot.data!;
          final orders = workspace.assignments;
          final supportRequests = workspace.supportRequests;
          if (orders.isEmpty) {
            return RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  _availabilityControl(),
                  const SizedBox(height: 8),
                  _deliveryAvailabilityControl(),
                  const SizedBox(height: 10),
                  PartnerWorkflowStageSummary(
                    title: 'Measurement and service progress',
                    compact: true,
                    selectedStage: _orderCategory,
                    stages: const [
                      PartnerWorkflowStage(
                        key: 'active',
                        label: 'All active work',
                        count: 0,
                        icon: Icons.dashboard_outlined,
                        color: AppColors.primary,
                      ),
                      PartnerWorkflowStage(
                        key: 'offered',
                        label: 'Offered',
                        count: 0,
                        icon: Icons.mark_email_unread_outlined,
                        color: AppColors.warning,
                      ),
                      PartnerWorkflowStage(
                        key: 'accepted',
                        label: 'Accepted · to schedule',
                        count: 0,
                        icon: Icons.check_circle_outline_rounded,
                        color: Color(0xFF2196F3),
                      ),
                      PartnerWorkflowStage(
                        key: 'scheduled',
                        label: 'Scheduled',
                        count: 0,
                        icon: Icons.calendar_month_outlined,
                        color: Color(0xFF5C6BC0),
                      ),
                      PartnerWorkflowStage(
                        key: 'visit',
                        label: 'Visit due',
                        count: 0,
                        icon: Icons.home_work_outlined,
                        color: Color(0xFFFF5722),
                      ),
                      PartnerWorkflowStage(
                        key: 'completed',
                        label: 'Completed',
                        count: 0,
                        icon: Icons.task_alt_rounded,
                        color: AppColors.success,
                      ),
                      PartnerWorkflowStage(
                        key: 'pickup',
                        label: 'Pickup / return delivery',
                        count: 0,
                        icon: Icons.local_shipping_outlined,
                        color: Color(0xFF00BCD4),
                      ),
                      PartnerWorkflowStage(
                        key: 'video',
                        label: 'Video requests',
                        count: 0,
                        icon: Icons.video_call_outlined,
                        color: Color(0xFF7B1FA2),
                      ),
                      PartnerWorkflowStage(
                        key: 'support',
                        label: 'Help requests',
                        count: 0,
                        icon: Icons.support_agent_rounded,
                        color: Color(0xFF795548),
                      ),
                    ],
                    onStageSelected: (category) =>
                        setState(() => _orderCategory = category),
                  ),
                  const SizedBox(height: 20),
                  Icon(
                    Icons.straighten_rounded,
                    size: 54,
                    color: AppColors.textHint,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'No measurement assignments yet',
                    textAlign: TextAlign.center,
                    style: AppTextStyles.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Orders assigned by a Tailor will appear here. The Tailor’s instructions will be shown with each request.',
                    textAlign: TextAlign.center,
                    style: AppTextStyles.bodySmall,
                  ),
                ],
              ),
            );
          }
          final pin = _pinFilter.replaceAll(RegExp(r'\s+'), '').toUpperCase();
          final visibleOrders = orders.where((order) {
            final orderPin = (order['deliveryPincode'] ?? '')
                .toString()
                .toUpperCase();
            return pin.isEmpty || orderPin.contains(pin);
          }).toList();
          final visibleOrderIds = visibleOrders
              .map((order) => order['orderId']?.toString() ?? '')
              .toSet();
          final visibleSupportRequests = supportRequests
              .where(
                (request) =>
                    pin.isEmpty ||
                    visibleOrderIds.contains(
                      request['linkedOrderId']?.toString() ?? '',
                    ),
              )
              .toList(growable: false);
          final completedMeasurements = visibleOrders
              .where(
                (order) =>
                    order['measurementPartnerCompletedByProfileId'] ==
                        widget.profileId &&
                    order['measurementSubmissionStatus'] == 'completed',
              )
              .toList();
          final activeOrders = visibleOrders.where((order) {
            final measurementTask = order['measurementTask'] == true;
            final inbound = order['inboundPickupTaskForPartnerAccount'] == true;
            final outbound =
                order['outboundHandoverTaskForPartnerAccount'] == true;
            return measurementTask || inbound || outbound;
          }).toList();
          final measurementTasks = activeOrders
              .where((order) => order['measurementTask'] == true)
              .toList(growable: false);
          bool measurementAccepted(Map<String, dynamic> order) =>
              (order['measurementPartnerAcceptedAt'] ?? '')
                  .toString()
                  .isNotEmpty ||
              const {
                'accepted',
                'appointment_scheduled',
              }.contains((order['measurementStatus'] ?? '').toString());
          final offeredMeasurements = measurementTasks
              .where((order) => !measurementAccepted(order))
              .toList(growable: false);
          final acceptedMeasurements = measurementTasks
              .where((order) {
                final appointmentAt = (order['measurementAppointmentAt'] ?? '')
                    .toString();
                return measurementAccepted(order) && appointmentAt.isEmpty;
              })
              .toList(growable: false);
          final scheduledMeasurements = measurementTasks
              .where((order) {
                return _measurementAppointmentIsUpcoming(order);
              })
              .toList(growable: false);
          final visitMeasurements = measurementTasks
              .where((order) {
                final hasAppointment = (order['measurementAppointmentAt'] ?? '')
                    .toString()
                    .isNotEmpty;
                return hasAppointment &&
                    !_measurementAppointmentIsUpcoming(order);
              })
              .toList(growable: false);
          final pickupAndDeliveryTasks = activeOrders
              .where(
                (order) => isMeasurementWorkspacePickupCategoryTask(
                  order,
                  widget.profileId,
                ),
              )
              .toList(growable: false);
          final videoRequests = activeOrders
              .where(
                (order) => order['measurementMethod'] == 'video_appointment',
              )
              .toList(growable: false);
          final categoryOrders = switch (_orderCategory) {
            'video' => videoRequests,
            'offered' => offeredMeasurements,
            'accepted' => acceptedMeasurements,
            'scheduled' => scheduledMeasurements,
            'visit' => visitMeasurements,
            'pickup' => pickupAndDeliveryTasks,
            'completed' => completedMeasurements,
            _ => activeOrders,
          };
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(12),
              children: [
                _availabilityControl(),
                const SizedBox(height: 8),
                _deliveryAvailabilityControl(),
                const SizedBox(height: 10),
                TextField(
                  keyboardType: TextInputType.number,
                  onChanged: (value) => setState(() => _pinFilter = value),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.location_on_outlined),
                    hintText: 'Search orders by PIN',
                    filled: true,
                    fillColor: AppColors.surface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                    suffixIcon: _pinFilter.isEmpty
                        ? null
                        : IconButton(
                            onPressed: () => setState(() => _pinFilter = ''),
                            icon: const Icon(Icons.clear_rounded),
                          ),
                  ),
                ),
                const SizedBox(height: 10),
                PartnerWorkflowStageSummary(
                  title: 'Measurement and service progress',
                  compact: true,
                  selectedStage: _orderCategory,
                  stages: [
                    PartnerWorkflowStage(
                      key: 'active',
                      label: 'All active work',
                      count: activeOrders.length,
                      icon: Icons.dashboard_outlined,
                      color: AppColors.primary,
                    ),
                    PartnerWorkflowStage(
                      key: 'offered',
                      label: 'Offered',
                      count: offeredMeasurements.length,
                      icon: Icons.mark_email_unread_outlined,
                      color: AppColors.warning,
                    ),
                    PartnerWorkflowStage(
                      key: 'accepted',
                      label: 'Accepted · to schedule',
                      count: acceptedMeasurements.length,
                      icon: Icons.check_circle_outline_rounded,
                      color: const Color(0xFF2196F3),
                    ),
                    PartnerWorkflowStage(
                      key: 'scheduled',
                      label: 'Scheduled',
                      count: scheduledMeasurements.length,
                      icon: Icons.calendar_month_outlined,
                      color: const Color(0xFF5C6BC0),
                    ),
                    PartnerWorkflowStage(
                      key: 'visit',
                      label: 'Visit due',
                      count: visitMeasurements.length,
                      icon: Icons.home_work_outlined,
                      color: const Color(0xFFFF5722),
                    ),
                    PartnerWorkflowStage(
                      key: 'completed',
                      label: 'Completed',
                      count: completedMeasurements.length,
                      icon: Icons.task_alt_rounded,
                      color: AppColors.success,
                    ),
                    PartnerWorkflowStage(
                      key: 'pickup',
                      label: 'Pickup / return delivery',
                      count: pickupAndDeliveryTasks.length,
                      icon: Icons.local_shipping_outlined,
                      color: const Color(0xFF00BCD4),
                    ),
                    PartnerWorkflowStage(
                      key: 'video',
                      label: 'Video requests',
                      count: videoRequests.length,
                      icon: Icons.video_call_outlined,
                      color: const Color(0xFF7B1FA2),
                    ),
                    PartnerWorkflowStage(
                      key: 'support',
                      label: 'Help requests',
                      count: visibleSupportRequests.length,
                      icon: Icons.support_agent_rounded,
                      color: const Color(0xFF795548),
                    ),
                  ],
                  onStageSelected: (category) =>
                      setState(() => _orderCategory = category),
                ),
                const SizedBox(height: 12),
                if (_orderCategory == 'support' &&
                    visibleSupportRequests.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 36),
                    child: Text(
                      'No open Measurement Issue requests are linked to your assigned orders.',
                      textAlign: TextAlign.center,
                    ),
                  )
                else if (_orderCategory == 'support') ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(2, 16, 2, 8),
                    child: Text(
                      'Measurement help requests',
                      style: AppTextStyles.titleMedium,
                    ),
                  ),
                  ...visibleSupportRequests.map(
                    (request) =>
                        _MeasurementSupportRequestCard(request: request),
                  ),
                ] else if (visibleOrders.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 36),
                    child: Text(
                      'No measurement orders found for this PIN.',
                      textAlign: TextAlign.center,
                      style: AppTextStyles.bodySmall,
                    ),
                  )
                else if (categoryOrders.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 36),
                    child: Text(
                      switch (_orderCategory) {
                        'video' =>
                          'No video measurement requests are assigned to you.',
                        'offered' =>
                          'No measurement offers are waiting for acceptance.',
                        'accepted' =>
                          'No accepted measurement requests are waiting to be scheduled.',
                        'scheduled' =>
                          'No future measurement appointments are scheduled.',
                        'visit' => 'No measurement visits are due now.',
                        'pickup' =>
                          'No pickup or return delivery tasks are assigned to you.',
                        'active' => 'No active or current measurement orders.',
                        _ => 'No completed measurement history yet.',
                      },
                      textAlign: TextAlign.center,
                      style: AppTextStyles.bodySmall,
                    ),
                  )
                else ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(2, 16, 2, 8),
                    child: Text(switch (_orderCategory) {
                      'video' => 'Video measurement requests',
                      'offered' => 'Offered measurement requests',
                      'accepted' => 'Accepted · ready to schedule',
                      'scheduled' => 'Scheduled measurement appointments',
                      'visit' => 'Visits due',
                      'pickup' => 'Pickup / return delivery tasks',
                      'active' => 'Active measurement / current orders',
                      _ => 'Completed / History Orders',
                    }, style: AppTextStyles.titleMedium),
                  ),
                  ...categoryOrders.map(
                    (order) => _MeasurementAssignmentCard(
                      key: ValueKey(order['orderId']),
                      orderId: (order['orderId'] ?? '').toString(),
                      data: order,
                      accountId: widget.accountId,
                      profileId: widget.profileId,
                      onSaved: _refresh,
                      showActions: _orderCategory != 'completed',
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _MeasurementSupportRequestCard extends StatelessWidget {
  const _MeasurementSupportRequestCard({required this.request});

  final Map<String, dynamic> request;

  String _text(String key, [String fallback = '']) =>
      (request[key] ?? fallback).toString().trim();

  @override
  Widget build(BuildContext context) {
    final createdAt = DateTime.tryParse(_text('createdAt'))?.toLocal();
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.support_agent_rounded,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _text('subject', 'Measurement help request'),
                    style: AppTextStyles.titleMedium,
                  ),
                ),
                Chip(label: Text(_text('status', 'Open'))),
              ],
            ),
            Text(
              'Order · ${_text('linkedOrderId')} · Customer · ${_text('customerName', 'Customer')}',
              style: AppTextStyles.bodySmall,
            ),
            if (createdAt != null)
              Text(
                'Raised · ${MaterialLocalizations.of(context).formatMediumDate(createdAt)}',
                style: AppTextStyles.bodySmall,
              ),
            if (_text('message').isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(_text('message'), style: AppTextStyles.bodyMedium),
            ],
            const SizedBox(height: 6),
            Text(
              'Helpdesk status is shown here; replies and resolution are managed by SuiSakhi Helpdesk.',
              style: AppTextStyles.bodySmall.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MeasurementAssignmentCard extends StatefulWidget {
  const _MeasurementAssignmentCard({
    super.key,
    required this.orderId,
    required this.data,
    required this.accountId,
    required this.profileId,
    required this.onSaved,
    required this.showActions,
  });

  final String orderId;
  final Map<String, dynamic> data;
  final String accountId;
  final String profileId;
  final Future<void> Function() onSaved;
  final bool showActions;

  @override
  State<_MeasurementAssignmentCard> createState() =>
      _MeasurementAssignmentCardState();
}

class _MeasurementAssignmentCardState
    extends State<_MeasurementAssignmentCard> {
  bool _handoverBusy = false;
  String get orderId => widget.orderId;
  String get accountId => widget.accountId;
  String get profileId => widget.profileId;
  Map<String, dynamic> get data => widget.data;
  bool get showActions => widget.showActions;
  Future<void> Function() get onSaved => widget.onSaved;

  String _text(String key, [String fallback = '']) =>
      (data[key] ?? fallback).toString().trim();

  DateTime? get _appointmentAt =>
      DateTime.tryParse(_text('measurementAppointmentAt'))?.toLocal();

  bool get _appointmentIsUpcoming =>
      _appointmentAt != null && _measurementAppointmentIsUpcoming(data);

  String _appointmentWindowLabel(BuildContext context, DateTime appointment) {
    if (_text('measurementMethod') == 'video_appointment') {
      return TimeOfDay.fromDateTime(appointment).format(context);
    }
    return switch (_text('measurementAppointmentWindow')) {
      'morning_9_1' => '9:00 AM–1:00 PM',
      'evening_4_7' => '4:00 PM–7:00 PM',
      _ => appointment.hour < 14 ? '9:00 AM–1:00 PM' : '4:00 PM–7:00 PM',
    };
  }

  DateTime? _date(String key) => DateTime.tryParse(_text(key))?.toLocal();

  bool get _inboundPickupTask =>
      _text('inboundPickupTaskForPartnerAccount') == 'true';

  bool get _outboundHandoverTask =>
      _text('outboundHandoverTaskForPartnerAccount') == 'true';

  bool get _measurementAccepted =>
      _date('measurementPartnerAcceptedAt') != null ||
      const {
        'accepted',
        'appointment_scheduled',
      }.contains(_text('measurementStatus'));

  bool get _measurementCompleted =>
      _text('measurementSubmissionStatus') == 'completed' &&
      _text('measurementPartnerCompletedByProfileId') == profileId;

  bool get _hasMeasurementTask {
    if (_text('measurementTask') == 'true') return true;
    return _text('measurementPartnerProfileId') == profileId &&
        _text('measurementStatus') != 'completed' &&
        _text('measurementSubmissionStatus') != 'completed';
  }

  String get _methodLabel => switch (_text('measurementMethod')) {
    'tailor_home_visit' => 'Tailor home visit (self-assigned)',
    'measurement_partner_home_visit' => 'Home visit requested by Tailor',
    'video_appointment' => 'Video measurement requested by Tailor',
    _ => 'Measurement request',
  };

  List<String> get _measurementCriteria {
    final requested = data['measurementCriteria'];
    if (requested is List) {
      final criteria = requested
          .map((value) => value.toString())
          .where(GarmentMeasurementCatalog.keys.contains)
          .toList(growable: false);
      if (criteria.isNotEmpty) return criteria;
    }
    // Older server responses do not include a Tailor-selected subset.
    return GarmentMeasurementCatalog.keys;
  }

  OrderMeasurementTemplateContext get _measurementTemplateContext =>
      OrderMeasurementTemplateContext(
        orderId: orderId,
        orderTrackingId: _text('orderTrackingId', orderId),
        dressType: _text('dressType', 'Garment'),
        designTitle: _text('designTemplateTitle', _text('designTitle')),
        designSource: _text('designSource', _text('catalogueCommercialType')),
        wearerId: _text('personId'),
        wearerName: _text('personName', _text('clientName')),
        measurementPartnerProfileId: profileId,
      );

  Future<void> _previewMeasurementTemplate(BuildContext context) async {
    if (!orderMeasurementTemplatePreviewEnabled) return;
    try {
      final catalog = await OrderMeasurementTemplateCatalog.load();
      final template = catalog.resolve(_measurementTemplateContext);
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) =>
            OrderMeasurementTemplatePreviewDialog(template: template),
      );
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not open the measurement preview.'),
        ),
      );
    }
  }

  Future<void> _acceptAssignment(BuildContext context) async {
    try {
      await OrderLifecycleService.acceptMeasurementPartnerAssignment(
        orderId: orderId,
        accountId: accountId,
        profileId: profileId,
        isVideo: _text('measurementMethod') == 'video_appointment',
      );
      await onSaved();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Measurement request accepted.')),
        );
      }
    } on FirebaseFunctionsException catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.message ?? 'Could not accept request.')),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not accept request. Please retry.'),
          ),
        );
      }
    }
  }

  Future<void> _rejectForInsufficientMaterial(BuildContext context) async {
    final controller = TextEditingController();
    String? validationMessage;
    final note = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Reject order · material insufficient'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Explain why the available fabric or material cannot support the requested garment. The order will be cancelled, the refund will be routed to Helpdesk, and the Customer will be notified.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                minLines: 3,
                maxLines: 5,
                maxLength: 800,
                onChanged: (_) =>
                    setDialogState(() => validationMessage = null),
                decoration: InputDecoration(
                  labelText: 'Note for Customer and Helpdesk',
                  errorText: validationMessage,
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Keep order'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.error),
              onPressed: () {
                final value = controller.text.trim();
                if (value.length < 8) {
                  setDialogState(
                    () => validationMessage = 'Enter at least 8 characters.',
                  );
                  return;
                }
                Navigator.pop(dialogContext, value);
              },
              child: const Text('Reject and cancel order'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (note == null || !context.mounted) return;
    try {
      final result = await OrderLifecycleService.rejectMeasurementPartnerOrder(
        orderId: orderId,
        accountId: accountId,
        profileId: profileId,
        note: note,
      );
      await onSaved();
      if (!context.mounted) return;
      final refundDue = (result['refundDue'] as num?)?.toDouble() ?? 0;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            refundDue > 0
                ? 'Order rejected. ₹${refundDue.toStringAsFixed(0)} refund and your note were sent to Helpdesk for processing.'
                : 'Order rejected and the note was sent to Helpdesk.',
          ),
        ),
      );
    } on FirebaseFunctionsException catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.message ?? 'Could not reject order.')),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not reject order. Please retry.'),
          ),
        );
      }
    }
  }

  Future<void> _schedule(BuildContext context) async {
    final isVideo = _text('measurementMethod') == 'video_appointment';
    final draft = await showDialog<_AppointmentDraft>(
      context: context,
      builder: (_) => _MeasurementAppointmentDialog(
        initialDate: _appointmentAt,
        isVideo: isVideo,
      ),
    );
    if (draft == null || !context.mounted) return;
    try {
      await OrderLifecycleService.setMeasurementPartnerAppointment(
        orderId: orderId,
        accountId: accountId,
        profileId: profileId,
        appointmentAt: draft.at,
        isVideo: isVideo,
        appointmentWindow: draft.window,
      );
      await onSaved();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isVideo
                  ? 'Google Meet appointment scheduled and shared with the Customer and Tailor.'
                  : 'Appointment scheduled and shared with the Customer and Tailor.',
            ),
          ),
        );
      }
    } on FirebaseFunctionsException catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error.message ?? 'Could not schedule this appointment.',
            ),
          ),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not schedule this appointment. Please retry.'),
          ),
        );
      }
    }
  }

  Future<void> _submitMeasurements(BuildContext context) async {
    final draft = await showDialog<_MeasurementSubmissionDraft>(
      context: context,
      builder: (_) => _MeasurementSubmissionDialog(
        orderId: orderId,
        accountId: accountId,
        profileId: profileId,
        criteria: _measurementCriteria,
        dressType: _text('dressType', 'Garment'),
        templateContext: _measurementTemplateContext,
      ),
    );
    if (draft == null || !context.mounted) return;
    try {
      await OrderLifecycleService.submitMeasurementPartnerMeasurements(
        orderId: orderId,
        accountId: accountId,
        profileId: profileId,
        measurements: draft.measurements,
        measurementUnit: draft.measurementUnit,
        note: draft.note,
        notePhotoPath: draft.notePhotoPath,
      );
      await onSaved();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Measurements sent to the Tailor for final review.'),
          ),
        );
      }
    } on FirebaseFunctionsException catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.message ?? 'Could not submit measurements.'),
          ),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not submit measurements. Please retry.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isVideo = _text('measurementMethod') == 'video_appointment';
    final appointment = _appointmentAt;
    final title = _text('dressType', 'Tailoring order');
    final customerName = _text('customerName', 'Customer');
    final design = _text('designTemplateTitle');
    final material = _text('fabricChoice', _text('fabricDescription'));
    final designImageUrl = _text('designImageUrl');
    final statusLabel = _hasMeasurementTask
        ? _measurementCompleted
              ? 'Measurement completed'
              : !_measurementAccepted
              ? 'Offered · awaiting response'
              : appointment == null
              ? 'Accepted · schedule visit'
              : _appointmentIsUpcoming
              ? 'Scheduled'
              : 'Visit due'
        : _measurementCompleted
        ? 'Measurement completed'
        : _text('inboundPickupStatus') == 'assigned'
        ? 'Pickup assigned'
        : 'Return delivery assigned';
    final measurementStep = _measurementCompleted
        ? 4
        : !_measurementAccepted
        ? 0
        : appointment == null
        ? 1
        : _appointmentIsUpcoming
        ? 2
        : 3;
    final submittedValues = data['measurementSubmittedValues'] is Map
        ? Map<String, dynamic>.from(data['measurementSubmittedValues'] as Map)
        : <String, dynamic>{};
    final completedAt = DateTime.tryParse(
      _text('measurementPartnerCompletedAt'),
    )?.toLocal();
    final orderPlacedAt = _date('orderDate');
    final history =
        <MapEntry<String, DateTime?>>[
            MapEntry('Order placed', _date('orderDate')),
            MapEntry('Measurement assigned', _date('measurementAssignedAt')),
            MapEntry(
              'Appointment scheduled',
              _date('measurementAppointmentScheduledAt'),
            ),
            MapEntry(
              'Measurement request accepted',
              _date('measurementPartnerAcceptedAt'),
            ),
            MapEntry('Pickup assigned', _date('inboundPickupAssignedAt')),
            MapEntry('Pickup collected', _date('inboundPickupCollectedAt')),
            MapEntry('Received by Tailor', _date('inboundPickupReceivedAt')),
            MapEntry(
              'Return delivery assigned',
              _date('outboundHandoverAssignedAt'),
            ),
            MapEntry(
              'Return delivery accepted',
              _date('outboundHandoverAcceptedAt'),
            ),
            MapEntry('Delivered', _date('outboundHandoverDeliveredAt')),
            MapEntry('Measurements completed', completedAt),
          ].where((entry) => entry.value != null).toList()
          ..sort((left, right) => left.value!.compareTo(right.value!));
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      color: AppColors.surface,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(title, style: AppTextStyles.titleMedium)),
                Text(
                  statusLabel,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: _measurementCompleted || !_hasMeasurementTask
                        ? AppColors.success
                        : !_measurementAccepted || appointment == null
                        ? AppColors.warning
                        : AppColors.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            OrderStageProgress(
              stages: _hasMeasurementTask
                  ? const ['Offered', 'Accepted', 'Scheduled', 'Visit', 'Done']
                  : const ['Assigned', 'Collect', 'Return', 'Done'],
              currentStep: _hasMeasurementTask
                  ? measurementStep
                  : _measurementCompleted
                  ? 3
                  : _text('outboundHandoverStatus') == 'in_transit'
                  ? 2
                  : _text('outboundHandoverStatus') == 'assigned'
                  ? 2
                  : _text('inboundPickupStatus') == 'assigned'
                  ? 1
                  : 0,
            ),
            const SizedBox(height: 8),
            Text(
              'Order · ${_text('orderTrackingId', orderId)}',
              style: AppTextStyles.bodySmall,
            ),
            if (orderPlacedAt != null)
              Text(
                'Order date · ${MaterialLocalizations.of(context).formatMediumDate(orderPlacedAt)} · ${TimeOfDay.fromDateTime(orderPlacedAt).format(context)}',
                style: AppTextStyles.bodySmall,
              ),
            if (_text('deliveryPincode').isNotEmpty)
              Text(
                'PIN · ${_text('deliveryPincode')}',
                style: AppTextStyles.bodySmall,
              ),
            Text('Customer · $customerName', style: AppTextStyles.bodySmall),
            if (_text('customerPhone').isNotEmpty)
              Text(
                'Contact · ${_text('customerPhone')}',
                style: AppTextStyles.bodySmall,
              ),
            if (_text('deliveryAddress').isNotEmpty)
              Text(
                'Visit address · ${_text('deliveryAddress')}',
                style: AppTextStyles.bodySmall,
              ),
            if (history.isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(left: 8, bottom: 8),
                title: Text('Order history (${history.length})'),
                children: history
                    .map((entry) {
                      final at = entry.value!;
                      return ListTile(
                        dense: true,
                        leading: const Icon(Icons.check_circle_outline_rounded),
                        title: Text(entry.key),
                        subtitle: Text(
                          '${MaterialLocalizations.of(context).formatMediumDate(at)} · ${TimeOfDay.fromDateTime(at).format(context)}',
                        ),
                        contentPadding: EdgeInsets.zero,
                      );
                    })
                    .toList(growable: false),
              ),
            if (_hasMeasurementTask)
              Text(_methodLabel, style: AppTextStyles.bodySmall),
            if (design.isNotEmpty)
              Text('Design · $design', style: AppTextStyles.bodySmall),
            if (material.isNotEmpty)
              Text('Material · $material', style: AppTextStyles.bodySmall),
            if (designImageUrl.isNotEmpty) ...[
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.network(
                  designImageUrl,
                  height: 150,
                  width: double.infinity,
                  fit: BoxFit.contain,
                  errorBuilder: (context, error, stackTrace) =>
                      const SizedBox.shrink(),
                ),
              ),
            ],
            if (_hasMeasurementTask &&
                _text('measurementNotes').isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Tailor’s guidance', style: AppTextStyles.labelMedium),
              Text(_text('measurementNotes'), style: AppTextStyles.bodySmall),
            ],
            if (_text('measurementPartnerAccountId') == accountId &&
                _text('measurementPartnerProfileId') == profileId) ...[
              const SizedBox(height: 4),
              MeasurementPartnerTailorInstructions(
                orderId: orderId,
                accountId: accountId,
                profileId: profileId,
              ),
            ],
            if (_hasMeasurementTask && appointment != null) ...[
              const SizedBox(height: 8),
              Text(
                'Appointment · ${MaterialLocalizations.of(context).formatMediumDate(appointment)} · ${_appointmentWindowLabel(context, appointment)}',
                style: AppTextStyles.bodySmall,
              ),
            ],
            if (_hasMeasurementTask &&
                isVideo &&
                _text('measurementAppointmentLink').isNotEmpty) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => launchUrl(
                  Uri.parse(_text('measurementAppointmentLink')),
                  mode: LaunchMode.externalApplication,
                ),
                icon: const Icon(Icons.video_call_outlined),
                label: const Text('Join video measurement'),
              ),
            ],
            if (_measurementCompleted) ...[
              const SizedBox(height: 8),
              Text(
                completedAt == null
                    ? 'Measurements completed and sent to the Tailor.'
                    : 'Measurements completed · ${MaterialLocalizations.of(context).formatMediumDate(completedAt)} · ${TimeOfDay.fromDateTime(completedAt).format(context)}',
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.success,
                ),
              ),
              if (submittedValues.isNotEmpty) ...[
                const SizedBox(height: 6),
                ..._measurementCriteria.where(submittedValues.containsKey).map((
                  criterion,
                ) {
                  final value = submittedValues[criterion];
                  final number = value is num
                      ? value.toString()
                      : value?.toString() ?? '';
                  final cleanNumber = number.endsWith('.0')
                      ? number.substring(0, number.length - 2)
                      : number;
                  return Text(
                    '$criterion · $cleanNumber ${_text('measurementSubmittedUnit', 'in')}',
                    style: AppTextStyles.bodySmall,
                  );
                }),
              ],
              if (_text('measurementPartnerCompletionNote').isNotEmpty) ...[
                const SizedBox(height: 4),
                Text('Note to Tailor', style: AppTextStyles.labelMedium),
                Text(
                  _text('measurementPartnerCompletionNote'),
                  style: AppTextStyles.bodySmall,
                ),
              ],
            ],
            if (showActions && _hasMeasurementTask) ...[
              const SizedBox(height: 12),
              if (!_measurementAccepted && !_measurementCompleted)
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => _acceptAssignment(context),
                    icon: const Icon(Icons.check_circle_outline_rounded),
                    label: const Text('Accept measurement request'),
                  ),
                ),
              if (_measurementAccepted && !_measurementCompleted) ...[
                if (appointment == null) const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _schedule(context),
                    icon: const Icon(Icons.calendar_month_outlined),
                    label: Text(
                      appointment == null
                          ? 'Set appointment slot'
                          : 'Update appointment slot',
                    ),
                  ),
                ),
                if (orderMeasurementTemplatePreviewEnabled) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => _previewMeasurementTemplate(context),
                      icon: const Icon(Icons.picture_as_pdf_outlined),
                      label: const Text('Preview / print measurement sheet'),
                    ),
                  ),
                ],
              ],
              if (appointment != null &&
                  _text('measurementSubmissionStatus') != 'completed' &&
                  _text('measurementStatus') != 'completed') ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => _submitMeasurements(context),
                    icon: const Icon(Icons.straighten_rounded),
                    label: const Text(
                      'Complete measurement and send to Tailor',
                    ),
                  ),
                ),
              ],
              if (!_measurementCompleted) ...[
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () => _rejectForInsufficientMaterial(context),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.error,
                    ),
                    icon: const Icon(Icons.report_gmailerrorred_outlined),
                    label: const Text('Reject · material insufficient'),
                  ),
                ),
              ],
            ],
            if (showActions && _inboundPickupTask) ...[
              if (_hasMeasurementTask && !_measurementAccepted) ...[
                const SizedBox(height: 8),
                Text(
                  'Accept the measurement request before confirming pickup collection.',
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.textHint,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed:
                      _handoverBusy ||
                          (_hasMeasurementTask && !_measurementAccepted)
                      ? null
                      : () => _advanceHandover(context, 'collectInbound'),
                  icon: const Icon(Icons.inventory_2_outlined),
                  label: const Text('Confirm pickup completed'),
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => _advanceHandover(context, 'declineInbound'),
                  child: const Text('Can’t take this pickup'),
                ),
              ),
            ],
            if (_text('inboundPickupStatus') == 'collectedFromCustomer' &&
                _text('inboundPickupPartnerAccountId') == accountId &&
                const {
                  'measurementPartner',
                  'deliveryPartner',
                }.contains(_text('inboundPickupPartnerType')) &&
                _text('inboundPickupCollectedAt').isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Pickup completed · ${MaterialLocalizations.of(context).formatMediumDate(DateTime.parse(_text('inboundPickupCollectedAt')).toLocal())} · ${TimeOfDay.fromDateTime(DateTime.parse(_text('inboundPickupCollectedAt')).toLocal()).format(context)}',
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.success,
                ),
              ),
            ],
            if (showActions &&
                _outboundHandoverTask &&
                _text('outboundHandoverStatus') == 'assigned' &&
                _text('orderStatus') == 'readyForPickup' &&
                _text('paymentStatus') == 'fullyPaid') ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => _advanceHandover(context, 'accept'),
                  icon: const Icon(Icons.local_shipping_outlined),
                  label: const Text('Start return delivery'),
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => _advanceHandover(context, 'declineOutbound'),
                  child: const Text('Can’t take this delivery'),
                ),
              ),
            ],
            if (showActions &&
                _outboundHandoverTask &&
                _text('outboundHandoverStatus') == 'in_transit' &&
                _text('orderStatus') == 'outForDelivery') ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => _advanceHandover(context, 'delivered'),
                  icon: const Icon(Icons.done_all_rounded),
                  label: const Text('Confirm Customer handover'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _advanceHandover(BuildContext context, String action) async {
    if (_handoverBusy) return;
    setState(() => _handoverBusy = true);
    try {
      String? deliveryPin;
      String? pickupPhotoPath;
      if (action == 'collectInbound') {
        final photoResult = await showOptionalPickupPhotoDialog(
          context: context,
          orderId: orderId,
        );
        if (photoResult.cancelled) return;
        pickupPhotoPath = photoResult.storagePath;
      }
      if (action == 'delivered') {
        if (!context.mounted) return;
        deliveryPin = await showDeliveryPinDialog(context);
        if (deliveryPin == null) return;
        if (!RegExp(r'^\d{4}$').hasMatch(deliveryPin)) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Enter the 4-digit customer delivery PIN.'),
              ),
            );
          }
          return;
        }
      }
      final inbound = action == 'collectInbound' || action == 'declineInbound';
      final assignedAccountId = _text(
        inbound
            ? 'inboundPickupPartnerAccountId'
            : 'outboundHandoverPartnerAccountId',
        accountId,
      );
      final assignedProfileId = _text(
        inbound
            ? 'inboundPickupPartnerProfileId'
            : 'outboundHandoverPartnerProfileId',
        profileId,
      );
      await OrderLifecycleService.advanceDeliveryOrder(
        orderId: orderId,
        accountId: assignedAccountId,
        profileId: assignedProfileId,
        action: action,
        deliveryPin: deliveryPin,
        pickupPhotoPath: pickupPhotoPath,
      );
      await onSaved();
      if (context.mounted) {
        final message = switch (action) {
          'collectInbound' => 'Customer pickup recorded.',
          'declineInbound' =>
            'Pickup task passed to the next eligible Partner.',
          'accept' => 'Return delivery started.',
          'declineOutbound' =>
            'Delivery task passed to the next eligible Partner.',
          _ => 'Order delivered to the Customer.',
        };
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
    } on FirebaseFunctionsException catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.message ?? 'Could not update handover.'),
          ),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not update handover. Please retry.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _handoverBusy = false);
    }
  }
}

class _AppointmentDraft {
  const _AppointmentDraft({required this.at, this.window});

  final DateTime at;
  final String? window;
}

class _MeasurementSubmissionDraft {
  const _MeasurementSubmissionDraft({
    required this.measurements,
    required this.measurementUnit,
    required this.note,
    this.notePhotoPath,
  });

  final String? notePhotoPath;
  final Map<String, double> measurements;
  final String measurementUnit;
  final String note;
}

class _MeasurementSubmissionDialog extends StatefulWidget {
  const _MeasurementSubmissionDialog({
    required this.orderId,
    required this.accountId,
    required this.profileId,
    required this.criteria,
    required this.dressType,
    required this.templateContext,
  });

  final String orderId;
  final String accountId;
  final String profileId;
  final List<String> criteria;
  final String dressType;
  final OrderMeasurementTemplateContext templateContext;

  @override
  State<_MeasurementSubmissionDialog> createState() =>
      _MeasurementSubmissionDialogState();
}

class _MeasurementSubmissionDialogState
    extends State<_MeasurementSubmissionDialog> {
  late final Map<String, TextEditingController> _controllers;
  late final TextEditingController _noteController;
  String _measurementUnit = 'in';
  XFile? _notePhoto;
  String? _notePhotoPath;
  bool _busy = false;
  String? _photoError;
  String? _photoStatus;

  Set<int> get _recommended =>
      GarmentMeasurementCatalog.recommendedNumbers(widget.dressType);

  bool get _canSubmit => widget.criteria.every((criterion) {
    final raw = _controllers[criterion]!.text.trim();
    if (raw.isEmpty) return true;
    final value = double.tryParse(raw);
    final maxValue = _measurementUnit == 'in' ? 200 : 500;
    return value != null && value > 0 && value <= maxValue;
  });

  @override
  void initState() {
    super.initState();
    _controllers = {
      for (final criterion in widget.criteria)
        criterion: TextEditingController()..addListener(_refresh),
    };
    _noteController = TextEditingController();
    _noteController.addListener(_refresh);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.removeListener(_refresh);
      controller.dispose();
    }
    _noteController.removeListener(_refresh);
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _pickNotePhoto(ImageSource source) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _photoError = null;
      _photoStatus = null;
    });
    try {
      final photo = await ImagePicker().pickImage(
        source: source,
        imageQuality: 82,
        maxWidth: 1600,
      );
      if (mounted && photo != null) {
        setState(() {
          _notePhoto = photo;
          _notePhotoPath = null;
          _photoStatus = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _photoError = 'Could not open the photo picker. Please retry.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recognizeHandwrittenMeasurements() async {
    final photo = _notePhoto;
    if (_busy || photo == null) return;
    if (kIsWeb) {
      setState(
        () => _photoError =
            'On-device note reading is available in the Android and iOS app.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _photoError = null;
      _photoStatus = null;
    });
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final recognized = await recognizer.processImage(
        InputImage.fromFilePath(photo.path),
      );
      final suggestions = HandwrittenMeasurementParser.parse(recognized.text);
      var filled = 0;
      for (final criterion in widget.criteria) {
        final number = GarmentMeasurementCatalog.forKey(criterion)?.number;
        final value = number == null ? null : suggestions[number];
        if (value != null && _controllers[criterion]!.text.trim().isEmpty) {
          _controllers[criterion]!.text = value.toString();
          filled++;
        }
      }
      if (mounted) {
        setState(() {
          _measurementUnit = 'in';
          _photoStatus = filled == 0
              ? 'No measurement values were recognized. Enter them manually and keep the photo attached.'
              : 'Added $filled measurement suggestions in inches. Check every value against the photo before sending.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _photoError =
              'Could not read this note on the device. Enter measurements manually; the photo will still be shared with the Tailor.',
        );
      }
    } finally {
      await recognizer.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openMeasurementSheet() async {
    try {
      final catalog = await OrderMeasurementTemplateCatalog.load();
      final template = catalog.resolve(widget.templateContext);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) =>
            OrderMeasurementTemplatePreviewDialog(template: template),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open the measurement sheet.')),
      );
    }
  }

  Future<void> _submit() async {
    if (!_canSubmit || _busy) return;
    String? photoPath;
    setState(() {
      _busy = true;
      _photoError = null;
    });
    try {
      if (_notePhoto != null) {
        photoPath =
            _notePhotoPath ??
            await OrderPickupPhotoService.upload(
              orderId: widget.orderId,
              file: _notePhoto!,
              measurementNote: true,
            );
      }
    } on FirebaseException catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _photoError =
              error.code == 'unauthorized' || error.code == 'permission-denied'
              ? 'Photo upload was blocked by Storage access rules (${error.code}).'
              : 'Photo upload failed (${error.code}). Check your connection and retry.';
        });
      }
      return;
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _photoError =
              'Could not upload the note photo. Check your connection and retry, or remove it.';
        });
      }
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop(
      _MeasurementSubmissionDraft(
        measurements: {
          for (final criterion in widget.criteria)
            if (_controllers[criterion]!.text.trim().isNotEmpty)
              criterion: double.parse(_controllers[criterion]!.text.trim()),
        },
        measurementUnit: _measurementUnit,
        note: _noteController.text.trim(),
        notePhotoPath: photoPath,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final orderedCriteria = widget.criteria.toList()
      ..sort((a, b) {
        final aNumber = GarmentMeasurementCatalog.forKey(a)?.number ?? 999;
        final bNumber = GarmentMeasurementCatalog.forKey(b)?.number ?? 999;
        return aNumber.compareTo(bNumber);
      });
    return AlertDialog(
      title: const Text('Complete measurement'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Universal Women’s Measurement Chart · ${widget.dressType}\nEnter measurements in inches. Every field is optional; you can submit with measurements and a note. Keep the tape horizontal for circumferences and vertical for lengths; the Tailor confirms the final fit.',
                style: AppTextStyles.bodySmall,
              ),
              if (orderMeasurementTemplatePreviewEnabled) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _openMeasurementSheet,
                  icon: const Icon(Icons.download_for_offline_outlined),
                  label: const Text('Download or print the one-page sheet'),
                ),
                Text(
                  'Write one clear value on each numbered row, in inches. Keep the page flat when taking a photo.',
                  style: AppTextStyles.bodySmall,
                ),
              ],
              const SizedBox(height: 12),
              const Text('Measurement unit · inches'),
              const SizedBox(height: 12),
              Text(
                'Measurements 1–22 · all optional. Suggested fields for ${widget.dressType} are marked.',
                style: AppTextStyles.titleMedium,
              ),
              const SizedBox(height: 8),
              for (final criterion in orderedCriteria)
                _measurementField(criterion),
              Wrap(
                spacing: 8,
                children: [
                  TextButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _pickNotePhoto(ImageSource.camera),
                    icon: const Icon(Icons.camera_alt_outlined),
                    label: const Text('Photo of handwritten note'),
                  ),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _pickNotePhoto(ImageSource.gallery),
                    child: const Text('Choose from gallery'),
                  ),
                  if (_notePhoto != null) ...[
                    TextButton.icon(
                      onPressed: _busy
                          ? null
                          : _recognizeHandwrittenMeasurements,
                      icon: const Icon(Icons.document_scanner_outlined),
                      label: const Text('Read note on this device'),
                    ),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => setState(() {
                              _notePhoto = null;
                              _notePhotoPath = null;
                              _photoStatus = null;
                            }),
                      child: const Text('Remove photo'),
                    ),
                  ],
                ],
              ),
              if (_notePhoto != null) const Text('Note photo attached'),
              if (_photoStatus != null)
                Text(
                  _photoStatus!,
                  style: const TextStyle(color: Color(0xFF2E7D32)),
                ),
              if (_photoError != null)
                Text(
                  _photoError!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              TextField(
                controller: _noteController,
                minLines: 2,
                maxLines: 4,
                maxLength: 1200,
                decoration: const InputDecoration(
                  labelText: 'Note for the Tailor (optional)',
                  hintText:
                      'Fit observations or anything the Tailor should know',
                  alignLabelWithHint: true,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _canSubmit && !_busy ? _submit : null,
          child: Text(_busy ? 'Please wait…' : 'Send to Tailor'),
        ),
      ],
    );
  }

  Widget _measurementField(String criterion) {
    final spec = GarmentMeasurementCatalog.forKey(criterion);
    final color = spec?.color ?? Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: _controllers[criterion],
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText:
              '${criterion.replaceFirst(RegExp(r'^\d+\s*·\s*'), '')} · optional',
          helperText: spec != null && _recommended.contains(spec.number)
              ? 'Suggested for ${widget.dressType} · optional'
              : 'Optional',
          suffixText: _measurementUnit,
          prefixIcon: spec == null
              ? null
              : Padding(
                  padding: const EdgeInsets.all(10),
                  child: CircleAvatar(
                    radius: 14,
                    backgroundColor: color,
                    child: Text(
                      '${spec.number}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
          border: const OutlineInputBorder(),
          enabledBorder: OutlineInputBorder(
            borderSide: BorderSide(color: color.withValues(alpha: .35)),
          ),
        ),
      ),
    );
  }
}

class _MeasurementAppointmentDialog extends StatefulWidget {
  const _MeasurementAppointmentDialog({
    required this.initialDate,
    required this.isVideo,
  });

  final DateTime? initialDate;
  final bool isVideo;

  @override
  State<_MeasurementAppointmentDialog> createState() =>
      _MeasurementAppointmentDialogState();
}

class _MeasurementAppointmentDialogState
    extends State<_MeasurementAppointmentDialog> {
  DateTime? _appointmentAt;
  String _appointmentWindow = 'morning_9_1';

  bool get _canSave =>
      _appointmentAt != null && _appointmentAt!.isAfter(DateTime.now());

  @override
  void initState() {
    super.initState();
    _appointmentAt = widget.initialDate?.toLocal();
    if (!widget.isVideo && _appointmentAt != null) {
      final initial = _appointmentAt!;
      _appointmentWindow = initial.hour >= 14 ? 'evening_4_7' : 'morning_9_1';
      _setHomeVisitStart(DateTime(initial.year, initial.month, initial.day));
    }
  }

  void _setHomeVisitStart(DateTime date) {
    _appointmentAt = DateTime(
      date.year,
      date.month,
      date.day,
      _appointmentWindow == 'morning_9_1' ? 9 : 16,
    );
  }

  Future<void> _chooseAppointment() async {
    final now = DateTime.now();
    final current = _appointmentAt ?? now.add(const Duration(days: 1));
    final date = await showDatePicker(
      context: context,
      initialDate: current.isBefore(now) ? now : current,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 180)),
    );
    if (!mounted || date == null) return;
    if (widget.isVideo) {
      final time = await showTimePicker(
        context: context,
        initialTime: _appointmentAt == null
            ? const TimeOfDay(hour: 10, minute: 0)
            : TimeOfDay.fromDateTime(_appointmentAt!),
      );
      if (!mounted || time == null) return;
      setState(() {
        _appointmentAt = DateTime(
          date.year,
          date.month,
          date.day,
          time.hour,
          time.minute,
        );
      });
      return;
    }
    if (!mounted) return;
    setState(() {
      _setHomeVisitStart(date);
    });
  }

  void _selectWindow(String window) {
    setState(() {
      _appointmentWindow = window;
      final current = _appointmentAt;
      if (current != null) _setHomeVisitStart(current);
    });
  }

  @override
  Widget build(BuildContext context) {
    final at = _appointmentAt;
    final dateText = at == null
        ? widget.isVideo
              ? 'Choose date and time'
              : 'Choose date'
        : widget.isVideo
        ? '${MaterialLocalizations.of(context).formatMediumDate(at)} · ${TimeOfDay.fromDateTime(at).format(context)}'
        : MaterialLocalizations.of(context).formatMediumDate(at);
    return AlertDialog(
      title: Text(
        widget.isVideo ? 'Schedule video measurement' : 'Schedule home visit',
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.isVideo
                ? 'Choose a time. SuiSakhi will create a Google Meet link and share it with the Customer and Tailor.'
                : 'Choose a date and an arrival window. The Partner may arrive any time during the window; no exact arrival time is promised.',
            style: AppTextStyles.bodySmall,
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _chooseAppointment,
            icon: const Icon(Icons.calendar_month_outlined),
            label: Text(dateText),
          ),
          if (!widget.isVideo) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  label: const Text('Morning · 9:00 AM–1:00 PM'),
                  selected: _appointmentWindow == 'morning_9_1',
                  onSelected: (_) => _selectWindow('morning_9_1'),
                ),
                ChoiceChip(
                  label: const Text('Evening · 4:00 PM–7:00 PM'),
                  selected: _appointmentWindow == 'evening_4_7',
                  onSelected: (_) => _selectWindow('evening_4_7'),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Fabric pickup is tracked separately with this visit.',
              style: AppTextStyles.bodySmall,
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _canSave
              ? () => Navigator.of(context).pop(
                  _AppointmentDraft(
                    at: _appointmentAt!,
                    window: widget.isVideo ? null : _appointmentWindow,
                  ),
                )
              : null,
          child: const Text('Share appointment'),
        ),
      ],
    );
  }
}
