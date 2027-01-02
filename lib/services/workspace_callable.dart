import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

/// Routes environment-specific operations through App Check protected gateways.
class WorkspaceCallable {
  WorkspaceCallable._();

  static const _operations = <String>{
    'acceptGarmentCarePickup',
    'acceptQuickCareJob',
    'acknowledgeTailoringOrderInstruction',
    'adjustOrderCancellationFee',
    'advanceGarmentCareServiceJob',
    'advanceProductionDeliveryOrder',
    'advanceProductionTailorOrderStatus',
    'assignAdminMeasurementPartner',
    'assignAdminOutboundHandoverPartner',
    'assignGarmentCarePickup',
    'assignGarmentCareReturnPartner',
    'assignGarmentCareServiceJob',
    'assignInboundPickupPartner',
    'assignQuickCarePartner',
    'assignTailorInboundPickupPartner',
    'assignTailorOutboundHandoverPartner',
    'attachQuickCareEvidence',
    'cancelCoreTailoringOrder',
    'cancelHelpdeskQuickCareOrder',
    'cancelQuickCareOrder',
    'completeSandboxGarmentCarePayment',
    'completeSandboxGarmentCarePaymentBatch',
    'completeSandboxOrderAdvance',
    'completeSandboxOrderBalance',
    'completeSandboxQuickCarePayment',
    'confirmCustomerFabricShortfall',
    'confirmGarmentCareCustomerDelivery',
    'confirmTailorProductionTask',
    'createCustomerSupportTicket',
    'createBulkOrderRequest',
    'createGarmentCareOrder',
    'declineAcceptedTailorOrder',
    'deletePartnerGarmentCareCompletionTemplate',
    'ensureCustomerOrderTrackingId',
    'ensureGarmentCareSubOrderNumbers',
    'getAdminGarmentCarePricing',
    'getAdminInboundPickupCandidates',
    'getAdminMeasurementPartnerCandidates',
    'getAdminOrderRoutingCandidates',
    'getAdminOrderRoutingQueue',
    'getAdminOutboundHandoverCandidates',
    'getCustomerGarmentCarePricing',
    'getCustomerOrderDeliveryPin',
    'getCustomerOrderPartnerContacts',
    'getGarmentCareCompletionTemplates',
    'getGarmentCareDeliveryCandidates',
    'getGarmentCareDeliveryPaymentDetails',
    'getGarmentCareInspectionContext',
    'getGarmentCareInspectionTemplates',
    'getGarmentCareOrderCustomerDetails',
    'getGarmentCarePartnerCandidates',
    'getGarmentCarePartnerServiceJobDetails',
    'getGarmentCarePickupPartnerDetails',
    'getGarmentCarePickupWorkDetails',
    'getGarmentCareServicePartnerDetails',
    'getGarmentRecordShareLink',
    'getHelpdeskOrderDetails',
    'getMeasurementPartnerAssignments',
    'getMeasurementPartnerTailorInstructions',
    'getMeasurementPartnerTailorInstructionAudioUrl',
    'getMeasurementPartnerCandidates',
    'getMyHelpdeskAccess',
    'getQuickCareAssignmentCandidates',
    'getQuickCarePartnerJobs',
    'getTailorInboundPickupCandidates',
    'getTailorOutboundHandoverCandidates',
    'getTailoringInstructionAudioUrl',
    'getTailoringOrderInstructionMediaUrl',
    'listHelpdeskOrders',
    'lookupGarmentCareOrderTag',
    'lookupTailoringOrderTag',
    'manageBulkQuotation',
    'publishGarmentCareCompletionTemplates',
    'publishGarmentCareInspectionTemplates',
    'publishGarmentCarePricingVersion',
    'recordGarmentCareHandover',
    'recordGarmentCarePaymentAtDelivery',
    'rejectMeasurementPartnerOrder',
    'reportGarmentCareWarrantyIssue',
    'reportOrderWarrantyIssue',
    'requestGarmentCareJobReassignment',
    'requestQuickCareCancellation',
    'resolveOrderWarrantyIssue',
    'resolveTailorWarrantyIssue',
    'respondQuickCareExtraCharge',
    'respondToBulkQuotation',
    'respondToGarmentCareConsent',
    'respondToGarmentCareDeliveryAssignment',
    'respondToGarmentCareItemRevision',
    'respondToTailorOrderOffer',
    'savePartnerGarmentCareCompletionTemplate',
    'saveTailorFabricRequirementReview',
    'saveTailorGarmentRecord',
    'saveTailorMeasurementPlan',
    'saveTailoringOrderInstruction',
    'saveTailorMeasurementPartnerInstruction',
    'scheduleVideoMeasurementAppointment',
    'sendAdminTailorOrderOffer',
    'sendGarmentCarePartnerOrderNote',
    'setMeasurementPartnerAppointment',
    'setQuickCarePartnerAvailability',
    'setTailorAvailability',
    'startQuickCareJob',
    'submitGarmentCareFeedback',
    'submitGarmentCareInspectionQuote',
    'submitMeasurementPartnerMeasurements',
    'submitOrderFeedback',
    'submitQuickCareRating',
    'updateCustomerServiceRequest',
    'updateSpecialOrderLinks',
    'uploadSpecialQuotationPhoto',
    'getSpecialQuotationPhoto',
    'updateGarmentCareDeliveryPartnerAvailability',
    'updateGarmentCarePartnerPreferences',
    'updateGarmentCarePartnerPriority',
    'updateQuickCareJob',
    'updateTailorRoutingPriority',
    'waiveOrderCancellationFee',
  };

  static const _productionWorkspaceOperations = <String>{
    'getMeasurementPartnerAssignments',
    'listHelpdeskOrders',
    'setQuickCarePartnerAvailability',
    'setTailorAvailability',
    'updateGarmentCareDeliveryPartnerAvailability',
  };

  static Future<HttpsCallableResult<dynamic>> call(
    String name, [
    dynamic data,
  ]) {
    final functions = FirebaseFunctions.instance;
    if (Firebase.app().options.projectId == 'suisakhi-uat' &&
        _operations.contains(name)) {
      final callable = functions.httpsCallable(
        'workspaceOperationsV2',
        options: HttpsCallableOptions(timeout: const Duration(seconds: 180)),
      );
      final payload = <String, dynamic>{
        'operation': name,
        'payload': data ?? <String, dynamic>{},
      };
      return _callWithOneCredentialRefresh(callable, payload);
    }
    if (Firebase.app().options.projectId == 'suisakhi-prod' &&
        _productionWorkspaceOperations.contains(name)) {
      final callable = functions.httpsCallable(
        'partnerAvailabilityV2',
        options: HttpsCallableOptions(timeout: const Duration(seconds: 60)),
      );
      final payload = <String, dynamic>{
        'operation': name,
        'payload': data ?? <String, dynamic>{},
      };
      return _callWithOneCredentialRefresh(callable, payload);
    }
    return functions.httpsCallable(name).call<dynamic>(data);
  }

  static Future<HttpsCallableResult<dynamic>> _callWithOneCredentialRefresh(
    HttpsCallable callable,
    Map<String, dynamic> payload,
  ) async {
    try {
      return await callable.call<dynamic>(payload);
    } on FirebaseFunctionsException catch (error) {
      if (error.code != 'unauthenticated') rethrow;
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) rethrow;

      await user.getIdToken(true);
      final appCheckToken = await FirebaseAppCheck.instance.getToken(true);
      if (appCheckToken == null || appCheckToken.isEmpty) rethrow;
      return callable.call<dynamic>(payload);
    }
  }
}
