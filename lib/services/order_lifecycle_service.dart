import 'workspace_callable.dart';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/payment_models.dart';

class MeasurementPartnerWorkspaceData {
  const MeasurementPartnerWorkspaceData({
    required this.assignments,
    required this.supportRequests,
  });

  final List<Map<String, dynamic>> assignments;
  final List<Map<String, dynamic>> supportRequests;
}

class OrderLifecyclePolicy {
  const OrderLifecyclePolicy({
    this.cancellationFeePercent = 10,
    this.warrantyDays = 15,
  });

  final double cancellationFeePercent;
  final int warrantyDays;

  static OrderLifecyclePolicy fromMap(Map<String, dynamic>? data) {
    final percent = (data?['cancellationFeePercent'] as num?)?.toDouble();
    final days = (data?['warrantyDays'] as num?)?.toInt();
    return OrderLifecyclePolicy(
      cancellationFeePercent: percent == null
          ? 10
          : percent.clamp(0, 100).toDouble(),
      warrantyDays: days == null ? 15 : days.clamp(1, 365).toInt(),
    );
  }

  static Future<OrderLifecyclePolicy> fetch() async {
    final snapshot = await FirebaseFirestore.instance
        .collection('config')
        .doc('order_lifecycle')
        .get();
    return OrderLifecyclePolicy.fromMap(snapshot.data());
  }
}

class OrderLifecycleService {
  OrderLifecycleService._();

  static Future<Map<String, dynamic>> _call(
    String name,
    Map<String, dynamic> data,
  ) async {
    final result = await WorkspaceCallable.call(name, data);
    return result.data is Map
        ? Map<String, dynamic>.from(result.data as Map)
        : const <String, dynamic>{};
  }

  static Future<Map<String, dynamic>> cancelOrder(String orderId) =>
      _call('cancelCoreTailoringOrder', {'orderId': orderId});

  static Future<Map<String, dynamic>> requestQuickCareCancellation(
    String orderId,
  ) => _call('requestQuickCareCancellation', {'orderId': orderId});

  static Future<Map<String, dynamic>> cancelQuickCareOrder(String orderId) =>
      _call('cancelQuickCareOrder', {'orderId': orderId});

  static Future<Map<String, dynamic>> getCustomerOrderPartnerContacts(
    String orderId,
  ) => _call('getCustomerOrderPartnerContacts', {'orderId': orderId});

  static Future<Map<String, dynamic>> saveTailoringOrderInstruction({
    required String orderId,
    required String requestId,
    String? accountId,
    String? profileId,
    String? note,
    Uint8List? audioBytes,
    int? audioDurationSeconds,
  }) => _call('saveTailoringOrderInstruction', {
    'orderId': orderId,
    'requestId': requestId,
    if (accountId?.trim().isNotEmpty == true) 'accountId': accountId!.trim(),
    if (profileId?.trim().isNotEmpty == true) 'profileId': profileId!.trim(),
    if (note?.trim().isNotEmpty == true) 'note': note!.trim(),
    if (audioBytes != null) 'audioBase64': base64Encode(audioBytes),
    'audioDurationSeconds': ?audioDurationSeconds,
  });

  static Future<Map<String, dynamic>> saveTailorMeasurementPartnerInstruction({
    required String orderId,
    required String requestId,
    required String accountId,
    required String profileId,
    required Uint8List audioBytes,
    int? audioDurationSeconds,
  }) => _call('saveTailorMeasurementPartnerInstruction', {
    'orderId': orderId,
    'requestId': requestId,
    'accountId': accountId,
    'profileId': profileId,
    'audioBase64': base64Encode(audioBytes),
    'audioDurationSeconds': ?audioDurationSeconds,
  });

  static Future<List<Map<String, dynamic>>>
  getMeasurementPartnerTailorInstructions({
    required String orderId,
    required String accountId,
    required String profileId,
  }) async {
    final result = await _call('getMeasurementPartnerTailorInstructions', {
      'orderId': orderId,
      'accountId': accountId,
      'profileId': profileId,
    });
    final raw = result['instructions'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
  }

  static Future<Uri> getMeasurementPartnerTailorInstructionAudioUrl({
    required String orderId,
    required String instructionId,
    required String accountId,
    required String profileId,
  }) async {
    final result =
        await _call('getMeasurementPartnerTailorInstructionAudioUrl', {
          'orderId': orderId,
          'instructionId': instructionId,
          'accountId': accountId,
          'profileId': profileId,
        });
    final uri = Uri.tryParse(result['url']?.toString() ?? '');
    if (uri == null || !uri.hasScheme) {
      throw StateError('Could not open the authorized instruction recording.');
    }
    return uri;
  }

  static Future<void> markTailoringOrderInstructionSeen({
    required String orderId,
    required String updateId,
    String? accountId,
    String? profileId,
  }) async {
    await _call('acknowledgeTailoringOrderInstruction', {
      'orderId': orderId,
      'updateId': updateId,
      if (accountId?.trim().isNotEmpty == true) 'accountId': accountId!.trim(),
      if (profileId?.trim().isNotEmpty == true) 'profileId': profileId!.trim(),
    });
  }

  static Future<String> authorizeTailoringInstructionPlayback({
    required String orderId,
    required String storagePath,
    String? accountId,
    String? profileId,
  }) async {
    final result = await _call('getTailoringOrderInstructionMediaUrl', {
      'orderId': orderId,
      'storagePath': storagePath,
      'accessMode': 'storage',
      if (accountId?.isNotEmpty == true) 'accountId': accountId,
      if (profileId?.isNotEmpty == true) 'profileId': profileId,
    });
    if (result['storagePath'] != storagePath) {
      throw StateError('The recording could not be authorized.');
    }
    return storagePath;
  }

  static Future<Uri> getTailoringOrderInstructionMediaUrl({
    required String orderId,
    required String storagePath,
    required String accountId,
    required String profileId,
  }) async {
    final result = await _call('getTailoringOrderInstructionMediaUrl', {
      'orderId': orderId,
      'storagePath': storagePath,
      'accountId': accountId,
      'profileId': profileId,
    });
    final uri = Uri.tryParse(result['url']?.toString() ?? '');
    if (uri == null || !uri.hasScheme) {
      throw StateError('Could not open the authorized instruction recording.');
    }
    return uri;
  }

  static Future<Uri> getTailoringInstructionAudioUrl({
    required String orderId,
    required String updateId,
    String? accountId,
    String? profileId,
  }) async {
    final result = await _call('getTailoringInstructionAudioUrl', {
      'orderId': orderId,
      'updateId': updateId,
      if (accountId?.trim().isNotEmpty == true) 'accountId': accountId!.trim(),
      if (profileId?.trim().isNotEmpty == true) 'profileId': profileId!.trim(),
    });
    final uri = Uri.tryParse(result['url']?.toString() ?? '');
    if (uri == null || !uri.hasScheme) {
      throw StateError('Could not open the authorized instruction recording.');
    }
    return uri;
  }

  static Future<List<Map<String, dynamic>>> getTailorInboundPickupCandidates({
    required String orderId,
    required String accountId,
    required String profileId,
  }) async {
    final result = await _call('getTailorInboundPickupCandidates', {
      'orderId': orderId,
      'accountId': accountId,
      'profileId': profileId,
    });
    final rawCandidates = result['candidates'];
    if (rawCandidates is! List) return const [];
    return rawCandidates
        .whereType<Map>()
        .map((candidate) => Map<String, dynamic>.from(candidate))
        .toList(growable: false);
  }

  static Future<void> assignTailorInboundPickupPartner({
    required String orderId,
    required String tailorAccountId,
    required String tailorProfileId,
    required String accountId,
    required String profileId,
    required String partnerType,
  }) async {
    await _call('assignTailorInboundPickupPartner', {
      'orderId': orderId,
      'tailorAccountId': tailorAccountId,
      'tailorProfileId': tailorProfileId,
      'accountId': accountId,
      'profileId': profileId,
      'partnerType': partnerType,
    });
  }

  static Future<List<Map<String, dynamic>>>
  getTailorOutboundHandoverCandidates({
    required String orderId,
    required String accountId,
    required String profileId,
  }) async {
    final result = await _call('getTailorOutboundHandoverCandidates', {
      'orderId': orderId,
      'accountId': accountId,
      'profileId': profileId,
    });
    final rawCandidates = result['candidates'];
    if (rawCandidates is! List) return const [];
    return rawCandidates
        .whereType<Map>()
        .map((candidate) => Map<String, dynamic>.from(candidate))
        .toList(growable: false);
  }

  static Future<void> assignTailorOutboundHandoverPartner({
    required String orderId,
    required String tailorAccountId,
    required String tailorProfileId,
    required String accountId,
    required String profileId,
    required String partnerType,
  }) async {
    await _call('assignTailorOutboundHandoverPartner', {
      'orderId': orderId,
      'tailorAccountId': tailorAccountId,
      'tailorProfileId': tailorProfileId,
      'accountId': accountId,
      'profileId': profileId,
      'partnerType': partnerType,
    });
  }

  static Future<List<Map<String, dynamic>>> getAdminOutboundHandoverCandidates(
    String orderId,
  ) async {
    final result = await _call('getAdminOutboundHandoverCandidates', {
      'orderId': orderId,
    });
    final rawCandidates = result['candidates'];
    if (rawCandidates is! List) return const [];
    return rawCandidates
        .whereType<Map>()
        .map((candidate) => Map<String, dynamic>.from(candidate))
        .toList(growable: false);
  }

  static Future<void> assignAdminOutboundHandoverPartner({
    required String orderId,
    required String accountId,
    required String profileId,
    required String partnerType,
  }) async {
    await _call('assignAdminOutboundHandoverPartner', {
      'orderId': orderId,
      'accountId': accountId,
      'profileId': profileId,
      'partnerType': partnerType,
    });
  }

  static Future<String> getCustomerDeliveryPin(String orderId) async {
    final result = await _call('getCustomerOrderDeliveryPin', {
      'orderId': orderId,
    });
    return result['pin']?.toString() ?? '';
  }

  static Future<Map<String, dynamic>> payBalance({
    required String orderId,
    required OnlinePaymentMethod method,
  }) => _call('completeSandboxOrderBalance', {
    'orderId': orderId,
    'paymentMethod': method.name,
  });

  static Future<void> advanceTailorOrder({
    required String orderId,
    required String accountId,
    required String profileId,
    required String nextStatus,
  }) async {
    await _call('advanceProductionTailorOrderStatus', {
      'orderId': orderId,
      'accountId': accountId,
      'profileId': profileId,
      'nextStatus': nextStatus,
    });
  }

  static Future<Map<String, dynamic>> saveTailorFabricRequirementReview({
    required String orderId,
    required String accountId,
    required String profileId,
    required double actualRequiredMeters,
    required String note,
  }) => _call('saveTailorFabricRequirementReview', {
    'orderId': orderId,
    'accountId': accountId,
    'profileId': profileId,
    'actualRequiredMeters': actualRequiredMeters,
    'note': note,
  });

  static Future<void> confirmCustomerFabricShortfall(String orderId) async {
    await _call('confirmCustomerFabricShortfall', {'orderId': orderId});
  }

  static Future<void> saveTailorGarmentRecord({
    required String orderId,
    required String accountId,
    required String profileId,
    required String fiberComposition,
    required String compositionSource,
    required String careInstructions,
    required String constructionNotes,
    required String qualityCheckNotes,
  }) async {
    await _call('saveTailorGarmentRecord', {
      'orderId': orderId,
      'accountId': accountId,
      'profileId': profileId,
      'fiberComposition': fiberComposition,
      'compositionSource': compositionSource,
      'careInstructions': careInstructions,
      'constructionNotes': constructionNotes,
      'qualityCheckNotes': qualityCheckNotes,
    });
  }

  static Future<void> confirmTailorProductionTask({
    required String orderId,
    required String accountId,
    required String profileId,
    required String action,
    required String orderTrackingId,
  }) async {
    await _call('confirmTailorProductionTask', {
      'orderId': orderId,
      'accountId': accountId,
      'profileId': profileId,
      'action': action,
      'orderTrackingId': orderTrackingId,
    });
  }

  static Future<void> saveTailorMeasurementPlan({
    required String orderId,
    required String accountId,
    required String profileId,
    required String method,
    String? measurementPartnerAccountId,
    String? measurementPartnerProfileId,
    DateTime? appointmentAt,
    String? notes,
    List<String>? requiredMeasurementCriteria,
  }) async {
    await _call('saveTailorMeasurementPlan', {
      'orderId': orderId,
      'accountId': accountId,
      'profileId': profileId,
      'method': method,
      if (measurementPartnerAccountId?.trim().isNotEmpty == true)
        'measurementPartnerAccountId': measurementPartnerAccountId!.trim(),
      if (measurementPartnerProfileId?.trim().isNotEmpty == true)
        'measurementPartnerProfileId': measurementPartnerProfileId!.trim(),
      if (appointmentAt != null)
        'appointmentAt': appointmentAt.toUtc().toIso8601String(),
      if (notes?.trim().isNotEmpty == true) 'notes': notes!.trim(),
      'requiredMeasurementCriteria': ?requiredMeasurementCriteria,
    });
  }

  static Future<List<Map<String, dynamic>>> getMeasurementPartnerCandidates({
    required String orderId,
    required String accountId,
    required String profileId,
    required String method,
  }) async {
    final result = await _call('getMeasurementPartnerCandidates', {
      'orderId': orderId,
      'accountId': accountId,
      'profileId': profileId,
      'method': method,
    });
    final rawCandidates = result['candidates'];
    if (rawCandidates is! List) return const [];
    return rawCandidates
        .whereType<Map>()
        .map((candidate) => Map<String, dynamic>.from(candidate))
        .toList(growable: false);
  }

  static Future<List<Map<String, dynamic>>>
  getAdminMeasurementPartnerCandidates(String orderId) async {
    final result = await _call('getAdminMeasurementPartnerCandidates', {
      'orderId': orderId,
    });
    final rawCandidates = result['candidates'];
    if (rawCandidates is! List) return const [];
    return rawCandidates
        .whereType<Map>()
        .map((candidate) => Map<String, dynamic>.from(candidate))
        .toList(growable: false);
  }

  static Future<void> assignAdminMeasurementPartner({
    required String orderId,
    required String accountId,
    required String profileId,
  }) async {
    await _call('assignAdminMeasurementPartner', {
      'orderId': orderId,
      'accountId': accountId,
      'profileId': profileId,
    });
  }

  static Future<void> setMeasurementPartnerAppointment({
    required String orderId,
    required String accountId,
    required String profileId,
    required DateTime appointmentAt,
    required bool isVideo,
    String? appointmentWindow,
  }) async {
    final payload = {
      'orderId': orderId,
      'accountId': accountId,
      'profileId': profileId,
      'appointmentAt': appointmentAt.toUtc().toIso8601String(),
      'appointmentWindow': ?appointmentWindow,
    };
    await _call(
      isVideo
          ? 'scheduleVideoMeasurementAppointment'
          : 'setMeasurementPartnerAppointment',
      payload,
    );
  }

  static Future<Map<String, dynamic>> rejectMeasurementPartnerOrder({
    required String orderId,
    required String accountId,
    required String profileId,
    required String note,
  }) => _call('rejectMeasurementPartnerOrder', {
    'orderId': orderId,
    'accountId': accountId,
    'profileId': profileId,
    'note': note,
  });

  static Future<void> acceptMeasurementPartnerAssignment({
    required String orderId,
    required String accountId,
    required String profileId,
    required bool isVideo,
  }) async {
    await _call(
      isVideo
          ? 'scheduleVideoMeasurementAppointment'
          : 'setMeasurementPartnerAppointment',
      {
        'orderId': orderId,
        'accountId': accountId,
        'profileId': profileId,
        'acceptOnly': true,
      },
    );
  }

  static Future<void> submitMeasurementPartnerMeasurements({
    required String orderId,
    required String accountId,
    required String profileId,
    required Map<String, double> measurements,
    required String measurementUnit,
    required String note,
    String? notePhotoPath,
  }) async {
    await _call('submitMeasurementPartnerMeasurements', {
      'orderId': orderId,
      'accountId': accountId,
      'profileId': profileId,
      'measurements': measurements,
      'measurementUnit': measurementUnit,
      'note': note.trim(),
      'notePhotoPath': ?notePhotoPath,
    });
  }

  static Future<MeasurementPartnerWorkspaceData>
  getMeasurementPartnerAssignments({
    required String accountId,
    required String profileId,
  }) async {
    final result = await _call('getMeasurementPartnerAssignments', {
      'accountId': accountId,
      'profileId': profileId,
    });
    final rawAssignments = result['assignments'];
    final assignments = rawAssignments is! List
        ? const <Map<String, dynamic>>[]
        : rawAssignments
              .whereType<Map>()
              .map((assignment) => Map<String, dynamic>.from(assignment))
              .toList(growable: false);
    final rawSupportRequests = result['supportRequests'];
    final supportRequests = rawSupportRequests is! List
        ? const <Map<String, dynamic>>[]
        : rawSupportRequests
              .whereType<Map>()
              .map((request) => Map<String, dynamic>.from(request))
              .toList(growable: false);
    return MeasurementPartnerWorkspaceData(
      assignments: assignments,
      supportRequests: supportRequests,
    );
  }

  static Future<void> assignInboundPickupPartner({
    required String orderId,
    required String accountId,
    required String profileId,
    String partnerType = 'deliveryPartner',
  }) async {
    await _call('assignInboundPickupPartner', {
      'orderId': orderId,
      'accountId': accountId,
      'profileId': profileId,
      'partnerType': partnerType,
    });
  }

  static Future<void> advanceDeliveryOrder({
    required String orderId,
    required String accountId,
    required String profileId,
    required String action,
    String? orderTrackingId,
    String? deliveryPin,
    String? pickupPhotoPath,
  }) async {
    final trackingFields = orderTrackingId == null
        ? const <String, dynamic>{}
        : <String, dynamic>{'orderTrackingId': orderTrackingId};
    await _call('advanceProductionDeliveryOrder', {
      'orderId': orderId,
      'accountId': accountId,
      'profileId': profileId,
      'action': action,
      ...trackingFields,
      if (deliveryPin?.trim().isNotEmpty == true)
        'deliveryPin': deliveryPin!.trim(),
      if (pickupPhotoPath?.trim().isNotEmpty == true)
        'pickupPhotoPath': pickupPhotoPath!.trim(),
    });
  }

  static Future<void> submitFeedback({
    required String orderId,
    required int rating,
    required String feedback,
  }) async {
    await _call('submitOrderFeedback', {
      'orderId': orderId,
      'rating': rating,
      'feedback': feedback,
    });
  }

  static Future<void> reportWarrantyIssue({
    required String orderId,
    required String description,
  }) async {
    await _call('reportOrderWarrantyIssue', {
      'orderId': orderId,
      'description': description,
    });
  }

  static Future<Map<String, dynamic>> adjustCancellationFee({
    required String orderId,
    required double adjustedFeeAmount,
    required String reason,
  }) => _call('adjustOrderCancellationFee', {
    'orderId': orderId,
    'adjustedFeeAmount': adjustedFeeAmount,
    'reason': reason,
  });

  static Future<Map<String, dynamic>> waiveCancellationFee({
    required String orderId,
    required String reason,
  }) => _call('waiveOrderCancellationFee', {
    'orderId': orderId,
    'reason': reason,
  });

  static Future<void> resolveWarrantyIssue({
    required String orderId,
    required String resolution,
  }) async {
    await _call('resolveOrderWarrantyIssue', {
      'orderId': orderId,
      'resolution': resolution,
    });
  }

  static Future<void> resolveTailorWarrantyIssue({
    required String orderId,
    required String accountId,
    required String profileId,
    required String resolution,
  }) async {
    await _call('resolveTailorWarrantyIssue', {
      'orderId': orderId,
      'accountId': accountId,
      'profileId': profileId,
      'resolution': resolution,
    });
  }

  static Future<void> savePolicy(OrderLifecyclePolicy policy) async {
    await FirebaseFirestore.instance
        .collection('config')
        .doc('order_lifecycle')
        .set({
          'cancellationFeePercent': policy.cancellationFeePercent,
          'warrantyDays': policy.warrantyDays,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
  }
}
