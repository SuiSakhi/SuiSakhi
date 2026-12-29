import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'core/router_keys.dart';
import 'core/theme/app_theme.dart';
import 'screens/auth/login_screen.dart';
import 'screens/profile/profile_selection_screen.dart';
import 'screens/profile/customer_account_center_screen.dart';
import 'screens/profile/customer_orders_hub_screen.dart';
import 'screens/profile/special_orders_screen.dart';
import 'screens/profile/customer_addresses_screen.dart';
import 'screens/profile/customer_profile_screen.dart';
import 'screens/profile/customer_edit_profile_screen.dart';
import 'screens/profile/customer_help_support_screen.dart';
import 'screens/profile/privacy_security_screen.dart';
import 'screens/profile/family_members_screen.dart';
import 'screens/splash/splash_screen.dart';
import 'screens/onboarding/onboarding_screen.dart';
import 'screens/onboarding/profile_setup_screen.dart';
import 'screens/home/home_screen.dart';
import 'screens/home/tailoring_dashboard_screen.dart';
import 'screens/home/customer_service_guide_screen.dart';
import 'screens/measurements/measurement_dashboard_screen.dart';
import 'screens/measurements/camera_measurement_screen.dart';
import 'screens/measurements/measurement_result_screen.dart';
import 'screens/catalog/dress_catalog_screen.dart';
import 'screens/catalog/dress_detail_screen.dart';
import 'screens/catalog/customer_wishlist_screen.dart';
import 'screens/catalog/smart_style_ideas_screen.dart';
import 'screens/designer/dress_designer_screen.dart';
import 'screens/orders/orders_screen.dart';
import 'screens/orders/garment_record_screen.dart';
import 'screens/orders/order_tag_lookup_screen.dart';
import 'screens/prd/tailor_style_hub_screen.dart';
import 'screens/prd/quick_fix_screen.dart';
import 'screens/prd/bulk_orders_screen.dart';
import 'screens/prd/dress_rental_request_screen.dart';
import 'screens/prd/shop_explore_screen.dart';
import 'screens/prd/garment_care_screen.dart';
import 'screens/partner/garment_care_jobs_screen.dart';
import 'screens/partner/quickcare_jobs_screen.dart';
import 'screens/partner/garment_care_completion_templates_screen.dart';
import 'screens/prd/fashion_store_screen.dart';
import 'screens/prd/offers_membership_screen.dart';
import 'screens/prd/customer_fabric_help_screen.dart';
import 'screens/prd/customer_rates_screen.dart';
import 'screens/owner/owner_dashboard_screen.dart';
import 'screens/owner/owner_support_inbox_screen.dart';
import 'screens/owner/owner_special_orders_screen.dart';
import 'screens/owner/owner_support_access_screen.dart';
import 'screens/owner/owner_customer_360_screen.dart';
import 'screens/owner/owner_partner_management_screen.dart';
import 'screens/owner/helpdesk_order_explorer_screen.dart';
import 'screens/owner/owner_order_routing_screen.dart';
import 'screens/owner/owner_design_templates_screen.dart';
import 'screens/owner/owner_security_templates_screen.dart';
import 'screens/owner/owner_partner_applications_screen.dart';
import 'screens/owner/owner_partner_application_review_screen.dart';
import 'screens/owner/rates_management_screen.dart';
import 'screens/owner/quick_care_pricing_screen.dart';
import 'screens/owner/owner_payout_settings_screen.dart';
import 'screens/owner/garment_care_pricing_screen.dart';
import 'screens/owner/garment_care_inspection_templates_screen.dart';
import 'screens/owner/garment_care_routing_screen.dart';
import 'screens/checkout/order_checkout_screen.dart';
import 'screens/measurements/measurement_context_screen.dart';
import 'screens/tailor/tailor_dashboard_screen.dart';
import 'screens/profile/tailor_account_center_screen.dart' as tailor_account;
import 'screens/partner/partner_opportunities_screen.dart';
import 'screens/partner/tailor_application_screen.dart';
import 'screens/partner/boutique_application_screen.dart';
import 'screens/partner/brand_application_screen.dart';
import 'screens/partner/designer_application_screen.dart';
import 'screens/partner/fabric_supplier_application_screen.dart';
import 'screens/partner/garment_care_application_screen.dart';
import 'screens/partner/rental_application_screen.dart';
import 'screens/partner/printing_application_screen.dart';
import 'screens/partner/delivery_partner_application_screen.dart';
import 'screens/partner/measurement_partner_application_screen.dart';
import 'screens/partner/quickcare_application_screen.dart';
import 'screens/delivery/delivery_dashboard_screen.dart';
import 'screens/partner/partner_profile_landing_screen.dart';
import 'screens/partner/partner_workspace_screen.dart';
import 'screens/partner/partner_profile_view_screen.dart';
import 'widgets/partner_presence_reporter.dart';
import 'screens/partner/partner_business_details_screen.dart';
import 'screens/partner/partner_addresses_view_screen.dart';
import 'screens/partner/measurement_partner_assignments_screen.dart';
import 'screens/partner/store_product_management_screen.dart';
import 'screens/owner/owner_catalogue_upload_screen.dart';
import 'screens/partner/designer_catalogue_upload_screen.dart';
import 'screens/owner/owner_catalogue_screen.dart';
import 'screens/owner/owner_catalogue_review_screen.dart';
import 'screens/owner/customer_home_configuration_screen.dart';
import 'screens/owner/catalogue_correction_screen.dart';
import 'screens/partner/designer_catalogue_screen.dart';
import 'screens/partner/designer_catalogue_details_screen.dart';
import 'screens/partner/designer_catalogue_correction_screen.dart';

class SuiSakhiApp extends StatelessWidget {
  const SuiSakhiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'SuiSakhi',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      routerConfig: _router,
    );
  }
}

final _router = GoRouter(
  navigatorKey: suiSakhiRootNavigatorKey,
  initialLocation: '/',
  // Firebase Phone reCAPTCHA returns a custom iOS URL scheme. Redirect it to
  // LoginScreen so the shared phone/OTP flow can rebuild with its current state.
  redirect: (BuildContext context, GoRouterState state) {
    final scheme = state.uri.scheme.toLowerCase();
    if (scheme.isEmpty) return null;
    if (scheme == 'suisakhi' && state.uri.host == 'garment-record') {
      final segments = state.uri.pathSegments;
      if (segments.length == 1 && segments.single.isNotEmpty) {
        return '/garment-record/${Uri.encodeComponent(segments.single)}';
      }
      return '/orders';
    }
    if (scheme == 'suisakhi' && state.uri.host == 'order-tag') {
      final segments = state.uri.pathSegments;
      if (segments.length == 1 && segments.single.isNotEmpty) {
        return '/order-tag/${Uri.encodeComponent(segments.single)}';
      }
      return '/orders';
    }
    if (scheme == 'http' || scheme == 'https' || scheme == 'file') {
      return null;
    }
    return '/login';
  },
  errorBuilder: (context, state) => Scaffold(
    appBar: AppBar(title: const Text('Page unavailable')),
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.route_outlined, size: 56),
            const SizedBox(height: 16),
            const Text(
              'This page is not available.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(state.uri.toString(), textAlign: TextAlign.center),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () =>
                  context.canPop() ? context.pop() : context.go('/login'),
              icon: const Icon(Icons.arrow_back_rounded),
              label: const Text('Go Back'),
            ),
          ],
        ),
      ),
    ),
  ),
  routes: [
    GoRoute(
      path: '/',
      builder: (ctx, state) {
        // Reset the retained OTP only after the current frame so route changes
        // don't notify the outgoing login page while it is being rebuilt.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          resetPhoneAuthFlowForWelcome();
        });
        return const SplashScreen();
      },
    ),
    GoRoute(
      path: '/login',
      builder: (ctx, state) {
        final intent = state.uri.queryParameters['intent'];
        return LoginScreen(
          partnerEntry: intent == 'partner'
              ? true
              : intent == 'customer'
              ? false
              : null,
          resetPinAfterOtp: state.uri.queryParameters['resetPin'] == '1',
          resumeSession: state.uri.queryParameters['resume'] == '1',
        );
      },
    ),
    GoRoute(
      path: '/profile-selection',
      builder: (ctx, state) => ProfileSelectionScreen(
        profiles: const [
          {
            'role': 'customer',
            'displayName': 'Sudhir',
            'isDefaultProfile': true,
          },
          {
            'role': 'owner',
            'displayName': 'Sudhir',
            'shopName': 'Sudhir Boutique',
          },
          {
            'role': 'tailor',
            'displayName': 'Ramesh',
            'shopName': 'Perfect Tailors',
          },
          {'role': 'delivery_partner', 'displayName': 'Sunil'},
          {
            'role': 'supplier',
            'displayName': 'Anand',
            'shopName': 'Mahalaxmi Fabrics',
          },
        ],
      ),
    ),
    GoRoute(
      path: '/onboarding',
      builder: (ctx, state) => const OnboardingScreen(),
    ),
    GoRoute(
      path: '/account',
      builder: (ctx, state) => const CustomerAccountCenterScreen(),
    ),
    GoRoute(
      path: '/privacy-security',
      builder: (ctx, state) => PrivacySecurityScreen(
        audience: state.uri.queryParameters['audience'] == 'partner'
            ? 'partner'
            : 'customer',
      ),
    ),
    GoRoute(
      path: '/customer-orders',
      builder: (ctx, state) =>
          CustomerOrdersHubScreen(initialTab: state.uri.queryParameters['tab']),
    ),
    GoRoute(
      path: '/special-orders',
      builder: (ctx, state) => const SpecialOrdersScreen(),
    ),
    GoRoute(
      path: '/tailoring-dashboard',
      builder: (ctx, state) => const TailoringDashboardScreen(),
    ),
    GoRoute(
      path: '/service-guide',
      builder: (ctx, state) => const CustomerServiceGuideScreen(),
    ),
    GoRoute(
      path: '/customer-rates',
      builder: (ctx, state) => const CustomerRatesScreen(),
    ),
    GoRoute(
      path: '/partner/landing',
      builder: (context, state) => PartnerProfileLandingScreen(
        accountId: state.uri.queryParameters['accountId'],
        partnerProfileId: state.uri.queryParameters['profileId'],
        partnerCategoryCode: state.uri.queryParameters['category'],
      ),
    ),
    GoRoute(
      path: '/partner/workspace',
      builder: (context, state) => _withPartnerPresence(
        state,
        PartnerWorkspaceScreen(
          accountId: state.uri.queryParameters['accountId'] ?? '',
          partnerProfileId: state.uri.queryParameters['profileId'] ?? '',
          partnerCategoryCode: state.uri.queryParameters['category'],
        ),
      ),
    ),
    GoRoute(
      path: '/partner/account',
      builder: (context, state) => _withPartnerPresence(
        state,
        PartnerWorkspaceScreen(
          accountId: state.uri.queryParameters['accountId'] ?? '',
          partnerProfileId: state.uri.queryParameters['profileId'] ?? '',
          partnerCategoryCode: state.uri.queryParameters['category'],
          showAccountCenter: true,
        ),
      ),
    ),
    GoRoute(
      path: '/partner/profile',
      builder: (context, state) => PartnerProfileViewScreen(
        accountId: state.uri.queryParameters['accountId'] ?? '',
        profileId: state.uri.queryParameters['profileId'] ?? '',
      ),
    ),
    GoRoute(
      path: '/partner/garment-care',
      builder: (ctx, state) => _withPartnerPresence(
        state,
        GarmentCareJobsScreen(
          accountId: state.uri.queryParameters['accountId'] ?? '',
          profileId: state.uri.queryParameters['profileId'] ?? '',
          partnerName: 'Garment Care Partner',
        ),
      ),
    ),
    GoRoute(
      path: '/partner/quick-care',
      builder: (ctx, state) => _withPartnerPresence(
        state,
        QuickCareJobsScreen(
          accountId: state.uri.queryParameters['accountId'] ?? '',
          profileId: state.uri.queryParameters['profileId'] ?? '',
          partnerName: 'QuickCare Partner',
        ),
      ),
    ),
    GoRoute(
      path: '/partner/garment-care/completion-templates',
      builder: (ctx, state) => GarmentCareCompletionTemplatesScreen(
        isAdmin: false,
        accountId: state.uri.queryParameters['accountId'] ?? '',
        profileId: state.uri.queryParameters['profileId'] ?? '',
      ),
    ),
    GoRoute(
      path: '/partner/garment-care/custody',
      builder: (ctx, state) => GarmentCareCustodyScreen(
        accountId: state.uri.queryParameters['accountId'] ?? '',
        profileId: state.uri.queryParameters['profileId'] ?? '',
        pickupOnly: state.uri.queryParameters['filter'] == 'pickup',
        customerDeliveryOnly:
            state.uri.queryParameters['filter'] == 'customer_delivery',
        readyDeliveryOnly:
            state.uri.queryParameters['filter'] == 'ready_delivery',
        paymentPendingOnly:
            state.uri.queryParameters['filter'] == 'payment_pending',
        focusOrderId: state.uri.queryParameters['orderId'] ?? '',
        focusOrderNumber: state.uri.queryParameters['orderNumber'] ?? '',
        focusDeliveryGroupId:
            state.uri.queryParameters['deliveryGroupId'] ?? '',
        focusSubOrderNumber: state.uri.queryParameters['subOrderNumber'] ?? '',
        focusShipmentId: state.uri.queryParameters['shipmentId'] ?? '',
      ),
    ),
    GoRoute(
      path: '/delivery/garment-care-returns',
      builder: (ctx, state) => _withPartnerPresence(
        state,
        DeliveryDashboardScreen(
          accountId: state.uri.queryParameters['accountId'] ?? '',
          profileId: state.uri.queryParameters['profileId'] ?? '',
          initialServiceGroup: 1,
        ),
      ),
    ),
    GoRoute(
      path: '/partner/measurement/assignments',
      builder: (context, state) => _withPartnerPresence(
        state,
        MeasurementPartnerAssignmentsScreen(
          accountId: state.uri.queryParameters['accountId'] ?? '',
          profileId: state.uri.queryParameters['profileId'] ?? '',
        ),
      ),
    ),
    GoRoute(
      path: '/partner/store',
      builder: (context, state) => StoreProductManagementScreen(
        accountId: state.uri.queryParameters['accountId'] ?? '',
        profileId: state.uri.queryParameters['profileId'] ?? '',
        partnerType: state.uri.queryParameters['partnerType'] ?? '',
        sellerName: state.uri.queryParameters['sellerName'] ?? '',
      ),
    ),
    GoRoute(
      path: '/partner/business-details',
      builder: (context, state) => PartnerBusinessDetailsScreen(
        accountId: state.uri.queryParameters['accountId'] ?? '',
        profileId: state.uri.queryParameters['profileId'] ?? '',
      ),
    ),
    GoRoute(
      path: '/partner/addresses',
      builder: (context, state) => PartnerAddressesViewScreen(
        accountId: state.uri.queryParameters['accountId'] ?? '',
        profileId: state.uri.queryParameters['profileId'] ?? '',
      ),
    ),
    GoRoute(
      path: '/partner/opportunities',
      builder: (ctx, state) => const PartnerOpportunitiesScreen(),
    ),
    GoRoute(
      path: '/partner/apply/tailor',
      builder: (ctx, state) => const TailorApplicationScreen(),
    ),
    GoRoute(
      path: '/partner/apply/measurement',
      builder: (ctx, state) => const MeasurementPartnerApplicationScreen(),
    ),
    GoRoute(
      path: '/partner/apply/designer',
      builder: (ctx, state) => const DesignerApplicationScreen(),
    ),
    GoRoute(
      path: '/partner/apply/boutique',
      builder: (ctx, state) => const BoutiqueApplicationScreen(),
    ),
    GoRoute(
      path: '/partner/apply/brand',
      builder: (ctx, state) => const BrandApplicationScreen(),
    ),
    GoRoute(
      path: '/partner/apply/garment-care',
      builder: (ctx, state) => const GarmentCareApplicationScreen(),
    ),
    GoRoute(
      path: '/partner/apply/quickcare',
      builder: (ctx, state) => const QuickCareApplicationScreen(),
    ),
    GoRoute(
      path: '/partner/apply/fabric-supplier',
      builder: (context, state) => const FabricSupplierApplicationScreen(),
    ),
    GoRoute(
      path: '/partner/apply/rental',
      builder: (context, state) => const RentalApplicationScreen(),
    ),
    GoRoute(
      path: '/partner/apply/printing',
      builder: (context, state) => const PrintingApplicationScreen(),
    ),
    GoRoute(
      path: '/partner/apply/delivery',
      builder: (context, state) => const DeliveryApplicationScreen(),
    ),

    GoRoute(
      path: '/customer-profile',
      builder: (ctx, state) => const CustomerProfileScreen(),
    ),
    GoRoute(
      path: '/customer-edit-profile',
      builder: (ctx, state) => const CustomerEditProfileScreen(),
    ),
    GoRoute(
      path: '/family-members',
      builder: (ctx, state) => const FamilyMembersScreen(),
    ),
    GoRoute(
      path: '/customer-addresses',
      builder: (ctx, state) => const CustomerAddressesScreen(),
    ),
    GoRoute(
      path: '/customer-help-support',
      builder: (ctx, state) => const CustomerHelpSupportScreen(),
    ),
    GoRoute(
      path: '/profile-setup',
      builder: (ctx, state) => const ProfileSetupScreen(),
    ),
    GoRoute(path: '/home', builder: (ctx, state) => const HomeScreen()),
    // ── Owner routes ──────────────────────────────────────────────────────
    GoRoute(
      path: '/owner',
      builder: (ctx, state) => const OwnerDashboardScreen(),
    ),
    GoRoute(
      path: '/owner/garment-care/pricing',
      builder: (ctx, state) => const GarmentCarePricingScreen(),
    ),
    GoRoute(
      path: '/owner/quick-care/pricing',
      builder: (ctx, state) => const QuickCarePricingScreen(),
    ),
    GoRoute(
      path: '/owner/garment-care/inspection-templates',
      builder: (ctx, state) => const GarmentCareInspectionTemplatesScreen(),
    ),
    GoRoute(
      path: '/owner/garment-care/completion-templates',
      builder: (ctx, state) =>
          const GarmentCareCompletionTemplatesScreen(isAdmin: true),
    ),
    GoRoute(
      path: '/owner/garment-care',
      builder: (ctx, state) => const GarmentCareRoutingScreen(),
    ),
    GoRoute(
      path: '/owner/garment-care/pickups',
      builder: (ctx, state) => const GarmentCareRoutingScreen(),
    ),
    GoRoute(
      path: '/owner/garment-care/routing',
      builder: (ctx, state) => const GarmentCareRoutingScreen(),
    ),
    GoRoute(
      path: '/owner/special-orders',
      builder: (ctx, state) => const OwnerSpecialOrdersScreen(),
    ),
    GoRoute(
      path: '/owner/support-requests',
      builder: (ctx, state) => const OwnerSupportInboxScreen(),
    ),
    GoRoute(
      path: '/owner/support-access',
      builder: (ctx, state) => const OwnerSupportAccessScreen(),
    ),
    GoRoute(
      path: '/owner/customer-360',
      builder: (ctx, state) => const OwnerCustomer360Screen(),
    ),
    GoRoute(
      path: '/support',
      builder: (ctx, state) => const OwnerSupportInboxScreen(),
    ),
    GoRoute(
      path: '/support/orders',
      builder: (ctx, state) => HelpdeskOrderExplorerScreen(
        initialOrderType: state.uri.queryParameters['type'] ?? 'all',
        initialStatusCategory: state.uri.queryParameters['status'] ?? 'all',
        initialOrderId: state.uri.queryParameters['orderId'],
      ),
    ),
    GoRoute(
      path: '/owner/order-routing',
      builder: (ctx, state) => OwnerOrderRoutingScreen(
        initialOrderId: state.uri.queryParameters['orderId'],
      ),
    ),
    GoRoute(
      path: '/owner/customer-home',
      builder: (ctx, state) => const CustomerHomeConfigurationScreen(),
    ),
    GoRoute(
      path: '/owner/rates',
      builder: (ctx, state) => const RatesManagementScreen(),
    ),
    GoRoute(
      path: '/owner/designs',
      builder: (ctx, state) => const OwnerDesignTemplatesScreen(),
    ),
    GoRoute(
      path: '/owner/security-templates',
      builder: (ctx, state) => const OwnerSecurityTemplatesScreen(),
    ),
    GoRoute(
      path: '/owner/payouts',
      builder: (ctx, state) => const OwnerPayoutSettingsScreen(),
    ),
    GoRoute(
      path: '/owner/partner-applications',
      builder: (ctx, state) => const OwnerPartnerApplicationsScreen(),
    ),
    GoRoute(
      path: '/owner/partner-management',
      builder: (ctx, state) => const OwnerPartnerManagementScreen(),
    ),
    GoRoute(
      path: '/owner/partner-applications/:applicationId',
      builder: (ctx, state) => OwnerPartnerApplicationReviewScreen(
        applicationId: state.pathParameters['applicationId']!,
      ),
    ),
    GoRoute(
      path: '/checkout/:orderId',
      builder: (ctx, state) =>
          OrderCheckoutScreen(orderId: state.pathParameters['orderId']!),
    ),
    // ── Tailor routes ─────────────────────────────────────────────────────
    GoRoute(
      path: '/tailor',
      builder: (context, state) => _withPartnerPresence(
        state,
        TailorDashboardScreen(
          accountId: state.uri.queryParameters['accountId'],
          tailorProfileId: state.uri.queryParameters['profileId'],
        ),
      ),
    ),
    GoRoute(
      path: '/tailor-account',
      builder: (ctx, state) => const tailor_account.TailorAccountCenterScreen(),
    ),
    // ── Delivery routes ───────────────────────────────────────────────────
    GoRoute(
      path: '/delivery/services',
      builder: (ctx, state) => _withPartnerPresence(
        state,
        DeliveryDashboardScreen(
          accountId: state.uri.queryParameters['accountId'] ?? '',
          profileId: state.uri.queryParameters['profileId'] ?? '',
        ),
      ),
    ),
    GoRoute(
      path: '/delivery',
      builder: (ctx, state) => DeliveryDashboardScreen(
        accountId: state.uri.queryParameters['accountId'] ?? '',
        profileId: state.uri.queryParameters['profileId'] ?? '',
      ),
    ),
    // ── Customer routes ───────────────────────────────────────────────────
    GoRoute(
      path: '/measurements',
      builder: (ctx, state) => const MeasurementDashboardScreen(),
    ),
    GoRoute(
      path: '/fabric-estimation',
      builder: (ctx, state) => DressDesignerScreen(
        estimateOnly: true,
        initialOccasionId: state.uri.queryParameters['occasion'],
        initialDressType: state.uri.queryParameters['dressType'],
        initialFit: state.uri.queryParameters['fit'],
        initialCatalogueDesignId: state.uri.queryParameters['designId'],
        initialFabricChoice: state.uri.queryParameters['fabric'],
        initialCustomFabric: state.uri.queryParameters['customFabric'],
        initialClientName: state.uri.queryParameters['clientName'],
        initialPersonId: state.uri.queryParameters['personId'],
        initialRelationship: state.uri.queryParameters['relationship'],
        returnToOrder: state.uri.queryParameters['returnToOrder'] == '1',
      ),
    ),
    GoRoute(
      path: '/measurement-context',
      builder: (ctx, state) => const MeasurementContextScreen(),
    ),
    GoRoute(
      path: '/camera',
      builder: (ctx, state) => const CameraMeasurementScreen(),
    ),
    GoRoute(
      path: '/measurement-result',
      builder: (ctx, state) => const MeasurementResultScreen(),
    ),
    GoRoute(
      path: '/owner/catalogue/upload',
      builder: (context, state) => const OwnerCatalogueUploadScreen(),
    ),
    GoRoute(
      path: '/partner/designer/catalogue',
      builder: (context, state) => _withPartnerPresence(
        state,
        DesignerCatalogueScreen(
          accountId: state.uri.queryParameters['accountId'] ?? '',
          designerProfileId: state.uri.queryParameters['profileId'] ?? '',
        ),
      ),
    ),
    GoRoute(
      path: '/partner/designer/catalogue/upload',
      builder: (context, state) => DesignerCatalogueUploadScreen(
        accountId: state.uri.queryParameters['accountId'] ?? '',
        designerProfileId: state.uri.queryParameters['profileId'] ?? '',
      ),
    ),
    GoRoute(
      path: '/partner/designer/catalogue/:designId/correct',
      builder: (context, state) => DesignerCatalogueCorrectionScreen(
        accountId: state.uri.queryParameters['accountId'] ?? '',
        designerProfileId: state.uri.queryParameters['profileId'] ?? '',
        designId: state.pathParameters['designId'] ?? '',
      ),
    ),
    GoRoute(
      path: '/partner/designer/catalogue/:designId',
      builder: (context, state) => DesignerCatalogueDetailsScreen(
        accountId: state.uri.queryParameters['accountId'] ?? '',
        designerProfileId: state.uri.queryParameters['profileId'] ?? '',
        designId: state.pathParameters['designId'] ?? '',
      ),
    ),
    GoRoute(
      path: '/owner/catalogue',
      builder: (context, state) => const OwnerCatalogueScreen(),
    ),
    GoRoute(
      path: '/owner/catalogue/:designId/review',
      builder: (context, state) => OwnerCatalogueReviewScreen(
        designId: state.pathParameters['designId'] ?? '',
      ),
    ),
    GoRoute(
      path: '/owner/catalogue/:designId/correct',
      builder: (context, state) => CatalogueCorrectionScreen(
        designId: state.pathParameters['designId'] ?? '',
      ),
    ),
    GoRoute(
      path: '/catalog',
      builder: (ctx, state) => const DressCatalogScreen(),
    ),
    GoRoute(
      path: '/catalog/:id',
      builder: (ctx, state) =>
          DressDetailScreen(dressId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/wishlist',
      builder: (ctx, state) => const CustomerWishlistScreen(),
    ),
    GoRoute(
      path: '/smart-style-ideas',
      builder: (ctx, state) => const SmartStyleIdeasScreen(),
    ),
    GoRoute(
      path: '/designer',
      builder: (ctx, state) {
        if (state.uri.queryParameters['entry'] == 'ideas') {
          return const SmartStyleIdeasScreen();
        }
        final occasion = state.uri.queryParameters['occasion'];
        final kids = state.uri.queryParameters['kids'] == '1';

        final clientName = state.uri.queryParameters['clientName'];
        final personId = state.uri.queryParameters['personId'];
        final relationship = state.uri.queryParameters['relationship'];
        final draftId = state.uri.queryParameters['draftId'];
        final orderDraftId = state.uri.queryParameters['orderDraftId'];

        return DressDesignerScreen(
          initialOccasionId: occasion,
          isKidsFlow: kids,
          estimateOnly: state.uri.queryParameters['entry'] == 'fabric-estimate',
          initialDressType: state.uri.queryParameters['dressType'],
          initialFit: state.uri.queryParameters['fit'],
          initialCatalogueDesignId: state.uri.queryParameters['designId'],
          initialFabricChoice: state.uri.queryParameters['fabric'],
          initialCustomFabric: state.uri.queryParameters['customFabric'],
          returnToOrder: state.uri.queryParameters['returnToOrder'] == '1',
          startInBrowseMode: state.uri.queryParameters['entry'] == 'ideas',
          initialClientName: clientName,
          initialPersonId: personId,
          initialRelationship: relationship,
          initialMeasurementDraftId: draftId,
          initialOrderDraftId: orderDraftId,
        );
      },
    ),
    GoRoute(
      path: '/tailor-style',
      builder: (ctx, state) => const TailorStyleHubScreen(),
    ),
    GoRoute(
      path: '/quick-fix',
      builder: (ctx, state) => const QuickFixScreen(),
    ),
    GoRoute(
      path: '/bulk-orders',
      builder: (ctx, state) => const BulkOrdersScreen(),
    ),
    GoRoute(
      path: '/dress-rental-request',
      builder: (ctx, state) => const DressRentalRequestScreen(),
    ),
    GoRoute(
      path: '/shop-explore',
      builder: (ctx, state) {
        final category = state.uri.queryParameters['category'];
        if (category == 'garment_care') return const GarmentCareScreen();
        const storeCategories = {
          'ready_to_wear',
          'fabric',
          'accessories',
          'kids_fashion',
        };
        if (category == null || storeCategories.contains(category)) {
          return FashionStoreScreen(
            initialCategoryCode: category,
            initialSearchQuery: state.uri.queryParameters['q'],
          );
        }
        return ShopExploreScreen(initialCategoryId: category);
      },
    ),
    GoRoute(
      path: '/garment-care',
      builder: (ctx, state) => const GarmentCareScreen(),
    ),
    GoRoute(
      path: '/garment-care/orders',
      builder: (ctx, state) => GarmentCareOrdersScreen(
        activeOnly: state.uri.queryParameters['filter'] == 'active',
      ),
    ),
    GoRoute(
      path: '/garment-care/dna',
      builder: (ctx, state) => const GarmentCareDnaScreen(),
    ),
    GoRoute(
      path: '/garment-care/orders/:orderId',
      builder: (ctx, state) =>
          GarmentCareOrdersScreen(orderId: state.pathParameters['orderId']),
    ),
    GoRoute(
      path: '/offers',
      builder: (ctx, state) => const OffersMembershipScreen(),
    ),
    GoRoute(
      path: '/fabric-help',
      builder: (ctx, state) => CustomerFabricHelpScreen(
        orderId: state.uri.queryParameters['orderId'],
        initialTopic: state.uri.queryParameters['topic'],
        initialQuestion: state.uri.queryParameters['question'],
      ),
    ),
    GoRoute(
      path: '/orders',
      builder: (ctx, state) => OrdersScreen(
        initialFilter: state.uri.queryParameters['filter'],
        initialModuleType: state.uri.queryParameters['module'],
        initialOrderId: state.uri.queryParameters['orderId'],
      ),
    ),
    GoRoute(
      path: '/garment-record/:orderId',
      builder: (context, state) =>
          GarmentRecordScreen(orderId: state.pathParameters['orderId'] ?? ''),
    ),
    GoRoute(
      path: '/order-tag/:trackingId',
      builder: (context, state) => OrderTagLookupScreen(
        trackingId: state.pathParameters['trackingId'] ?? '',
      ),
    ),
  ],
);

Widget _withPartnerPresence(GoRouterState state, Widget child) {
  final query = state.uri.queryParameters;
  return PartnerPresenceReporter(
    accountId: query['accountId'] ?? '',
    profileId: query['profileId'] ?? '',
    child: child,
  );
}
