import 'dart:async';

import 'package:pinput/pinput.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_functions/cloud_functions.dart';
import '../../core/app_state.dart';
import 'app_pin.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_text_styles.dart';
import '../../core/router_keys.dart';
import '../../models/user_profile.dart';
import '../../services/workspace_profile_destination.dart';
import '../../services/workspace_profiles.dart';
import '../profile/profile_selection_screen.dart';

const bool _loginTimingEnabled =
    kDebugMode || bool.fromEnvironment('SUISAKHI_LOGIN_TIMING');

void _logLoginTiming(String phase, Stopwatch timer) {
  if (!_loginTimingEnabled) return;
  debugPrint(
    '[LoginTiming] utc=${DateTime.now().toUtc().toIso8601String()} '
    'elapsedMs=${timer.elapsedMilliseconds} phase=$phase',
  );
}

// The MSG91 functions are deployed for UAT only. Other projects retain
// their existing Firebase Phone Auth flow.
bool get _useUatMsg91 => Firebase.app().options.projectId == 'suisakhi-uat';

String _formatMsg91Error(
  FirebaseFunctionsException e, {
  bool verifying = false,
}) {
  switch (e.code) {
    case 'invalid-argument':
      return verifying
          ? 'The code is invalid or expired. Try again or request a new code.'
          : 'Enter a valid Indian mobile number.';
    case 'failed-precondition':
      return 'This code has expired or is unavailable. Request a new code.';
    case 'resource-exhausted':
      return 'Too many requests. Please wait before trying again.';
    case 'unauthenticated':
    case 'permission-denied':
      if (kDebugMode && _useUatMsg91) {
        return 'UAT device verification failed. Ask your tester administrator to '
            'check this device’s Firebase App Check debug-token registration.';
      }
      return 'Verification is unavailable for this app or account. Contact support.';
    default:
      return 'Could not reach the verification service. Check your connection and try again later.';
  }
}

String _formatPhoneVerifyError(FirebaseAuthException e) {
  final message = e.message?.toLowerCase() ?? '';
  final isConnectionFailure =
      e.code == 'network-request-failed' ||
      message.contains('connection abort') ||
      message.contains('connection reset') ||
      message.contains('connection timed out') ||
      message.contains('socket') ||
      message.contains('failed to connect') ||
      message.contains('unable to resolve host');

  if (isConnectionFailure) {
    return 'We couldn’t connect to verify your code. Check your internet connection, then tap '
        'Verify & Sign In to try again. If it keeps happening, tap Change and request a new OTP.';
  }

  switch (e.code) {
    case 'invalid-phone-number':
      return 'Invalid phone number.';
    case 'missing-phone-number':
      return 'Enter a valid phone number.';
    case 'too-many-requests':
      return 'We can’t send a sign-in code right now. Your account is not locked. '
          'Please wait before trying again. If you need urgent access, contact SuiSakhi support.';
    case 'internal-error':
      if (e.message != null && e.message!.trim().isNotEmpty) {
        return 'Phone verification hit a temporary authentication error. Please wait a moment and try again. '
            'If it continues, tap Change and request a new OTP.';
      }
      return 'Phone verification hit a temporary authentication error. Please try again in a moment.';
    case 'invalid-app-credential':
      return 'iOS app credential rejected (APNs / Firebase setup). In Xcode enable Push Notifications, '
          'ensure the same bundle ID as Firebase, and that Phone auth is enabled for this iOS app.';
    case 'quota-exceeded':
      return 'SMS quota exceeded for this project.';
    case 'captcha-check-failed':
      return 'Security check failed. Close and try again, or complete any browser step.';
    case 'missing-client-identifier':
      return 'iOS setup issue: enable Phone in Firebase Console and check bundle ID.';
    case 'app-not-authorized':
      return 'Firebase could not authorize this app for phone verification. Check the app registration, '
          'signing certificate fingerprints, and Firebase API key restrictions.';
    case 'operation-not-allowed':
      return 'Phone sign-in is disabled for this Firebase project. Enable the Phone provider in '
          'Firebase Console → Authentication → Sign-in method.';
    case 'invalid-verification-code':
      return 'Wrong verification code. Use the 6-digit code from the SMS Firebase sent — '
          'not a made-up code like 123456 unless you added this exact number as a '
          'test phone in Firebase Console → Authentication → Phone.';
    case 'invalid-verification-id':
    case 'expired-action-code':
      return 'Verification expired or invalid. Return to phone entry and send a new OTP.';
    case 'session-expired':
      return 'Session expired. Return to phone entry and request a new code.';
    case 'credential-already-in-use':
      return 'This phone number is already linked to another account. Contact support if you need help.';
    default:
      return e.message?.trim().isNotEmpty == true
          ? '${e.message}\n(${e.code})'
          : 'Error: ${e.code}';
  }
}

/// Debug-only sign-in for pre-created synthetic staging identities.
class _StagingSignInDialog extends StatefulWidget {
  const _StagingSignInDialog();

  @override
  State<_StagingSignInDialog> createState() => _StagingSignInDialogState();
}

class _StagingSignInDialogState extends State<_StagingSignInDialog> {
  final _email = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('UAT-Staging test sign-in'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Test email'),
            ),
            TextField(
              controller: _password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Test password'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () =>
              Navigator.pop(context, (_email.text.trim(), _password.text)),
          child: const Text('Sign in'),
        ),
      ],
    );
  }
}

class LoginScreen extends StatefulWidget {
  /// Null means the route was reached without an explicit Welcome choice, such
  /// as during the Firebase reCAPTCHA URL round-trip.
  final bool? partnerEntry;
  final bool resetPinAfterOtp;
  final bool resumeSession;

  const LoginScreen({
    super.key,
    this.partnerEntry,
    this.resetPinAfterOtp = false,
    this.resumeSession = false,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

/// Holds phone-verification UI state. Firebase callbacks must not depend on
/// [State.mounted] because GoRouter can rebuild the login route during the
/// reCAPTCHA return while phone verification is still active.
class _PhoneAuthFlowModel extends ChangeNotifier {
  final nameController = TextEditingController();
  final phoneController = TextEditingController();
  final otpController = TextEditingController();

  String? verificationId;
  String? msg91ChallengeId;
  int? forceResendingToken;
  bool otpStep = false;
  bool loading = false;
  bool flowActive = false;
  // Increment to invalidate callbacks from an earlier phone-number attempt.
  int requestGeneration = 0;
  int beginRequest() => ++requestGeneration;
  void invalidateRequest() {
    requestGeneration++;
    cancelVerificationFailDebounce();
  }

  String? error;
  String phoneDisplay = '';
  int resendCooldownSeconds = 0;
  int requestCooldownSeconds = 0;

  /// Set when user taps Send OTP (used after sign-in for profile name).
  String collectedDisplayName = '';

  /// Captured when the phone flow starts. Kept across the Firebase reCAPTCHA
  /// route round-trip; a successful sign-in clears it.
  bool partnerEntry = false;
  bool resetPinAfterOtp = false;
  bool _disposed = false;
  Timer? _verificationFailDebounce;
  Timer? _resendCooldownTimer;
  Timer? _requestCooldownTimer;

  bool get alive => !_disposed;

  @override
  void dispose() {
    _verificationFailDebounce?.cancel();
    _resendCooldownTimer?.cancel();
    _requestCooldownTimer?.cancel();
    nameController.dispose();
    phoneController.dispose();
    otpController.dispose();
    _disposed = true;
    super.dispose();
  }

  void cancelVerificationFailDebounce() {
    _verificationFailDebounce?.cancel();
    _verificationFailDebounce = null;
  }

  /// Firebase sometimes fires [verificationFailed] briefly before [codeSent]; delay
  /// so a real error still shows after 500ms, but spurious failures are cancelled.
  void debouncedVerificationFailed(String message) {
    cancelVerificationFailDebounce();
    _verificationFailDebounce = Timer(const Duration(milliseconds: 500), () {
      _verificationFailDebounce = null;
      if (_disposed) return;
      setFailed(message);
    });
  }

  void reset() {
    if (_disposed) return;
    invalidateRequest();
    verificationId = null;
    msg91ChallengeId = null;
    forceResendingToken = null;
    otpStep = false;
    loading = false;
    flowActive = false;
    error = null;
    phoneDisplay = '';
    _resendCooldownTimer?.cancel();
    resendCooldownSeconds = 0;
    _requestCooldownTimer?.cancel();
    requestCooldownSeconds = 0;
    collectedDisplayName = '';
    nameController.clear();
    phoneController.clear();
    otpController.clear();
    partnerEntry = false;
    resetPinAfterOtp = false;
    notifyListeners();
  }

  void setFailed(String message) {
    if (_disposed) return;
    loading = false;
    error = message;
    notifyListeners();
  }

  void setLoading(bool value) {
    if (_disposed) return;
    loading = value;
    notifyListeners();
  }

  void clearError() {
    if (_disposed) return;
    error = null;
    notifyListeners();
  }

  void backToPhoneInput() {
    if (_disposed) return;
    invalidateRequest();
    verificationId = null;
    msg91ChallengeId = null;
    forceResendingToken = null;
    otpStep = false;
    error = null;
    notifyListeners();
  }

  void mergeTimeoutVerificationId(String id) {
    if (_disposed) return;
    verificationId ??= id;
    notifyListeners();
  }

  /// Firebase may invoke [codeSent] during layout/build; notify immediately and
  /// again after the frame so the pushed route always repaints.
  void setCodeSent(String id, int? resendToken, {bool msg91 = false}) {
    if (_disposed) return;
    cancelVerificationFailDebounce();
    // Do not clear a server-side rate-limit cooldown on a late callback.
    verificationId = msg91 ? null : id;
    msg91ChallengeId = msg91 ? id : null;
    forceResendingToken = resendToken;
    otpStep = true;
    loading = false;
    error = null;
    startResendCooldown();
    notifyListeners();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed) return;
      notifyListeners();
    });
  }

  void startResendCooldown() {
    if (_disposed) return;
    _resendCooldownTimer?.cancel();
    resendCooldownSeconds = const Duration(minutes: 3).inSeconds;
    _resendCooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_disposed) {
        timer.cancel();
        return;
      }
      if (resendCooldownSeconds <= 1) {
        resendCooldownSeconds = 0;
        timer.cancel();
        _resendCooldownTimer = null;
      } else {
        resendCooldownSeconds--;
      }
      notifyListeners();
    });
  }

  String get resendCooldownLabel {
    final minutes = resendCooldownSeconds ~/ 60;
    final seconds = resendCooldownSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  void startRequestCooldown({int seconds = 300}) {
    if (_disposed) return;
    _requestCooldownTimer?.cancel();
    requestCooldownSeconds = seconds.clamp(1, 86400);
    final deadline = DateTime.now().add(
      Duration(seconds: requestCooldownSeconds),
    );
    _requestCooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_disposed) {
        timer.cancel();
        return;
      }
      final remaining = deadline.difference(DateTime.now()).inMilliseconds;
      if (remaining <= 0) {
        requestCooldownSeconds = 0;
        timer.cancel();
        _requestCooldownTimer = null;
      } else {
        requestCooldownSeconds = (remaining / 1000).ceil();
      }
      notifyListeners();
    });
    notifyListeners();
  }

  String get requestCooldownLabel {
    final minutes = requestCooldownSeconds ~/ 60;
    final seconds = requestCooldownSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }
}

/// Shared instance — must not be tied to [LoginScreen] lifecycle. GoRouter can
/// rebuild login when Firebase reCAPTCHA returns a custom URL scheme, while
/// phone and OTP input must remain available.
final _kPhoneAuthFlowModel = _PhoneAuthFlowModel();

/// Clears any unfinished phone/OTP UI when returning to the Welcome screen,
/// including after logout. The flow remains shared during Firebase reCAPTCHA.
void resetPhoneAuthFlowForWelcome() => _kPhoneAuthFlowModel.reset();

/// Hosts the phone and OTP states together on the login route. The shared model
/// keeps Firebase callbacks and input values alive across GoRouter URL returns.
class _PhoneAuthRouteHost extends StatefulWidget {
  const _PhoneAuthRouteHost({required this.model, required this.pageBuilder});

  final _PhoneAuthFlowModel model;
  final Widget Function() pageBuilder;

  @override
  State<_PhoneAuthRouteHost> createState() => _PhoneAuthRouteHostState();
}

class _PhoneAuthRouteHostState extends State<_PhoneAuthRouteHost> {
  @override
  void initState() {
    super.initState();
    widget.model.addListener(_onModel);
  }

  @override
  void didUpdateWidget(covariant _PhoneAuthRouteHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.model != widget.model) {
      oldWidget.model.removeListener(_onModel);
      widget.model.addListener(_onModel);
    }
  }

  @override
  void dispose() {
    widget.model.removeListener(_onModel);
    super.dispose();
  }

  void _onModel() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    // Do not add manual viewInsets padding here — [Scaffold] already resizes the body
    // for the keyboard. Doubling insets left a large empty band between fields and keys.
    final m = widget.model;
    return Scaffold(
      backgroundColor: Colors.white,
      resizeToAvoidBottomInset: true,
      body: Column(
        children: [
          if (m.loading) const LinearProgressIndicator(minHeight: 3),
          Expanded(child: SafeArea(child: widget.pageBuilder())),
        ],
      ),
    );
  }
}

class _LoginScreenState extends State<LoginScreen> {
  _PhoneAuthFlowModel get _phoneAuthModel => _kPhoneAuthFlowModel;
  Timer? _phoneVerifyWatchdog;
  StreamSubscription<User?>? _authSubscription;
  bool _resumeStarted = false;
  bool _restoringSession = false;
  String? _sessionRestoreError;

  @override
  void initState() {
    super.initState();
    _applyEntryIntent(widget.partnerEntry, widget.resetPinAfterOtp);
    _authSubscription = FirebaseAuth.instance.authStateChanges().listen((user) {
      // The login route can be opened before native Firebase persistence has
      // finished restoring. Resume as soon as the saved user becomes available,
      // unless the customer is actively completing a new OTP sign-in.
      if (user == null ||
          _phoneAuthModel.flowActive ||
          _phoneAuthModel.loading ||
          widget.resetPinAfterOtp) {
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            _phoneAuthModel.flowActive ||
            _phoneAuthModel.loading ||
            widget.resetPinAfterOtp) {
          return;
        }
        _scheduleSessionRestore();
      });
    });
    if (widget.resumeSession) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scheduleSessionRestore();
      });
    }
  }

  @override
  void didUpdateWidget(covariant LoginScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.partnerEntry != oldWidget.partnerEntry ||
        widget.resetPinAfterOtp != oldWidget.resetPinAfterOtp) {
      _applyEntryIntent(widget.partnerEntry, widget.resetPinAfterOtp);
    }
    if (widget.resumeSession && !oldWidget.resumeSession) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scheduleSessionRestore();
      });
    }
  }

  void _scheduleSessionRestore() {
    if (_resumeStarted || !mounted) return;
    _resumeStarted = true;
    setState(() {
      _restoringSession = true;
      _sessionRestoreError = null;
    });
    _phoneAuthModel.setLoading(true);
    unawaited(_restorePersistedSession());
  }

  Future<void> _restorePersistedSession() async {
    final timer = Stopwatch()..start();
    _logLoginTiming('session_restore.start', timer);
    try {
      // Wait for Firebase to finish restoring native auth state before deciding
      // whether this device needs a new OTP.
      final user = await FirebaseAuth.instance.authStateChanges().first;
      _logLoginTiming('session_restore.auth_state_ready', timer);
      _logLoginTiming(
        user == null
            ? 'session_restore.no_persisted_user'
            : 'session_restore.persisted_user_found',
        timer,
      );
      if (!mounted) return;
      if (user == null) {
        _phoneAuthModel.setLoading(false);
        setState(() => _restoringSession = false);
        GoRouter.of(context).go('/');
        return;
      }

      final destination = await AppPinStore.readDestination(user.uid);
      _logLoginTiming('session_restore.destination_read', timer);
      if (destination != null) {
        await AppState.instance.loadUserProfile(user.uid);
        _logLoginTiming('session_restore.user_profile_loaded', timer);
        await AppState.instance.loadRates();
        _logLoginTiming('session_restore.rates_loaded', timer);
        if (!mounted) return;
        _phoneAuthModel.setLoading(false);
        GoRouter.of(context).go(destination);
        _logLoginTiming('session_restore.route_changed', timer);
        return;
      }

      // Older sessions may not have a remembered destination. Reuse the
      // existing post-login profile resolver once, without requesting OTP.
      await _handleSignedInUser(user);
      _logLoginTiming('session_restore.post_login_handler_done', timer);
      if (mounted) setState(() => _restoringSession = false);
    } catch (e) {
      _logLoginTiming('session_restore.failed', timer);
      if (!mounted) return;
      _phoneAuthModel.setLoading(false);
      setState(() {
        _sessionRestoreError =
            'Could not restore your SuiSakhi session. Check your connection and try again.';
      });
      debugPrint('SuiSakhi session restore failed: $e');
    }
  }

  void _retrySessionRestore() {
    _resumeStarted = false;
    _scheduleSessionRestore();
  }

  void _applyEntryIntent(bool? partnerEntry, bool resetPinAfterOtp) {
    if (_phoneAuthModel.flowActive) return;
    if (partnerEntry == null && !resetPinAfterOtp) return;
    _phoneAuthModel.reset();
    _phoneAuthModel.partnerEntry = partnerEntry ?? false;
    _phoneAuthModel.resetPinAfterOtp = resetPinAfterOtp;
  }

  void _cancelPhoneWatchdog() {
    _phoneVerifyWatchdog?.cancel();
    _phoneVerifyWatchdog = null;
  }

  void _armPhoneWatchdog(Stopwatch timer) {
    _cancelPhoneWatchdog();
    _phoneVerifyWatchdog = Timer(const Duration(seconds: 130), () {
      _logLoginTiming('otp_request.watchdog_timeout', timer);
      if (!_phoneAuthModel.alive) return;
      if (!_phoneAuthModel.loading) return;
      // A resend can also stall while the OTP screen is open. Ignore late
      // callbacks from this request and leave the existing code usable.
      _phoneAuthModel.invalidateRequest();
      _phoneAuthModel.startRequestCooldown();
      _phoneAuthModel.setFailed(
        'Phone verification is taking too long. Complete any browser verification and check your connection. '
        'Avoid repeated SMS requests; try again later or contact support.',
      );
    });
  }

  @override
  void dispose() {
    _cancelPhoneWatchdog();
    unawaited(_authSubscription?.cancel());
    super.dispose();
  }

  static bool _isMeaningfulDisplayName(String? s) {
    final t = s?.trim() ?? '';
    return t.isNotEmpty && t != 'User' && t != 'Guest';
  }

  /// Display name: saved Firestore name first for returning phone users, then a
  /// name collected during OTP, then profile email local-part; never raw phone.
  String _resolvedProfileDisplayName({
    required User user,
    String? email,
    String? override,
    UserProfile? existing,
  }) {
    final existingName = existing?.name.trim();
    if (_isMeaningfulDisplayName(existingName)) return existingName!;

    final o = override?.trim();
    if (_isMeaningfulDisplayName(o)) return o!;

    final dn = user.displayName?.trim();
    if (_isMeaningfulDisplayName(dn)) return dn!;

    final local = user.email?.split('@').first;
    if (_isMeaningfulDisplayName(local)) return local!;

    return 'User';
  }

  String _destinationFor(UserRole role) {
    return switch (role) {
      UserRole.owner => '/owner',
      UserRole.support => '/support',

      // Legacy direct-role compatibility.
      UserRole.tailor => '/tailor',
      UserRole.delivery => '/delivery/services',

      // Generic Partner requires profile selection because UserRole alone
      // cannot determine the category-specific destination.
      UserRole.partner => '/profile-selection',

      // The signed-in flow creates/loads the Customer Profile before routing.
      // Send first-time and returning customers straight to the home screen;
      // onboarding and profile setup remain available as explicit routes.
      UserRole.customer => '/home',
    };
  }

  // ==========================================================================
  // PROFILE-BASED DESTINATION
  // ==========================================================================
  //
  // UserRole determines the high-level access domain.
  // partnerType determines the Partner-specific operational experience.
  //
  // Approved Partner Business Profiles must open operational modules,
  // not Partner Application forms.
  // ==========================================================================
  Future<void> _goToPostLoginRoute(
    BuildContext navCtx,
    User user,
    String destination,
  ) async {
    final timer = Stopwatch()..start();
    _logLoginTiming('destination_store.start', timer);
    try {
      await AppPinStore.saveDestination(user.uid, destination);
      _logLoginTiming('destination_store.done', timer);
    } catch (e) {
      _logLoginTiming('destination_store.failed', timer);
      debugPrint('Could not save PIN unlock destination: $e');
    }
    if (navCtx.mounted) {
      GoRouter.of(navCtx).go(destination);
      _logLoginTiming('destination_route_changed', timer);
    }
  }

  // ── Shared post-auth handler ─────────────────────────────────────────────
  Future<void> _handleSignedInUser(
    User user, {
    String? email,
    bool partnerEntry = false,
    String? displayNameOverride,
  }) async {
    final timer = Stopwatch()..start();
    _logLoginTiming('post_login.start', timer);
    // Step 1: Temporary profile
    AppState.instance.setProfile(
      UserProfile(
        name: _resolvedProfileDisplayName(
          user: user,
          email: email,
          override: displayNameOverride,
        ),
        email: email ?? user.email,
        photoUrl: user.photoURL,
        role: UserRole.customer,
        notifyWhatsApp: true,
      ),
    );

    // Step 2: Check config role (admin: owner/tailor/delivery emails + tailorPhones for OTP).
    _logLoginTiming('post_login.config_role.start', timer);
    final configRole = await AppState.instance.getRoleFromConfig(
      email ?? user.email,
      phoneE164: user.phoneNumber,
    );
    _logLoginTiming('post_login.config_role.done', timer);

    // Step 3: Load existing Firestore profile
    await AppState.instance.loadUserProfile(user.uid);
    _logLoginTiming('post_login.user_profile_loaded', timer);
    await AppState.instance.loadRates();
    _logLoginTiming('post_login.rates_loaded', timer);

    UserRole finalRole;
    bool returning = AppState.instance.hasCompletedSetup;
    final existing = AppState.instance.profile;

    if (configRole == UserRole.owner) {
      // Admin is a workspace on the customer account.
      finalRole = UserRole.customer;
    } else if (configRole == UserRole.support) {
      // Helpdesk is an additional workspace. Keep the account's user profile
      // as Customer so customer services and order ownership remain intact.
      finalRole = existing?.role == UserRole.support
          ? UserRole.customer
          : existing?.role ?? UserRole.customer;
    } else if (configRole != null) {
      // Email in owner/tailor/delivery config — highest priority
      finalRole = configRole;
    } else if (existing != null && existing.role != UserRole.customer) {
      // Firestore profile already has a non-customer role (set from a prior login)
      finalRole = existing.role;
    } else {
      finalRole = UserRole.customer;
    }

    // Step 4: Save final profile
    // Preserve all existing customer profile fields loaded from Firestore.
    // Important: Do not lose DOB, height, weight, fit preference, language,
    // and notification preferences during login role resolution.
    AppState.instance.setProfile(
      UserProfile(
        name: _resolvedProfileDisplayName(
          user: user,
          email: email,
          override: displayNameOverride,
          existing: existing,
        ),
        gender: existing?.gender ?? Gender.female,
        age: existing?.age ?? 0,
        role: finalRole,
        avatarPath: existing?.avatarPath,
        email: existing?.email ?? email ?? user.email,
        photoUrl: existing?.photoUrl ?? user.photoURL,

        // Preserve new customer profile fields.
        dateOfBirth: existing?.dateOfBirth,
        heightCm: existing?.heightCm,
        weightKg: existing?.weightKg,
        fitPreference: existing?.fitPreference,
        preferredLanguage: existing?.preferredLanguage ?? 'English',

        // Preserve notification preferences.
        notifySms: existing?.notifySms ?? true,
        notifyWhatsApp: existing?.notifyWhatsApp ?? true,
        notifyApp: existing?.notifyApp ?? true,
        notifyEmail: existing?.notifyEmail ?? false,

        payoutUpiId: existing?.payoutUpiId,
        deliveryAddress: existing?.deliveryAddress,
      ),
    );
    _logLoginTiming('post_login.profile_saved.start', timer);
    try {
      await AppState.instance.saveUserProfile();
      _logLoginTiming('post_login.profile_saved.done', timer);
    } on FirebaseException catch (e) {
      _logLoginTiming('post_login.profile_saved.failed', timer);
      // Most common: Firestore rules block writes to users/{uid}. Auth still succeeded.
      final navCtx0 = (mounted && context.mounted)
          ? context
          : suiSakhiRootNavigatorKey.currentContext;
      if (navCtx0 != null && navCtx0.mounted) {
        ScaffoldMessenger.of(navCtx0).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 12),
            content: Text(
              e.code == 'permission-denied'
                  ? 'You are signed in, but your profile could not sync. Please try again shortly. '
                        'If this continues, contact SuiSakhi support.'
                  : 'Could not save profile: ${e.message ?? e.code}',
            ),
          ),
        );
      }
    }
    try {
      _logLoginTiming('post_login.account_foundation.start', timer);
      final signedInUser = FirebaseAuth.instance.currentUser;
      final signedInPhone = signedInUser?.phoneNumber;

      if (signedInUser != null &&
          signedInPhone != null &&
          signedInPhone.trim().isNotEmpty) {
        await AppState.instance.ensureAccountAndDefaultProfileAfterLogin(
          uid: signedInUser.uid,
          mobileE164: signedInPhone.trim(),
          displayName: signedInUser.displayName,
        );
      }
      _logLoginTiming('post_login.account_foundation.done', timer);
    } on FirebaseException catch (e) {
      _logLoginTiming('post_login.account_foundation.failed', timer);
      debugPrint(
        'SuiSakhi account/profile foundation skipped: ${e.code} ${e.message}',
      );
    } catch (e) {
      _logLoginTiming('post_login.account_foundation.failed', timer);
      debugPrint('SuiSakhi account/profile foundation skipped: $e');
    }

    final navCtx = (mounted && context.mounted)
        ? context
        : suiSakhiRootNavigatorKey.currentContext;

    if (navCtx != null && navCtx.mounted) {
      // Partner applicants use the same authentication and default Customer
      // Profile foundation. Preserve configured staff access and existing
      // non-customer profiles, while sending regular customer accounts onward
      // to the Partner Opportunities list.
      if (partnerEntry &&
          configRole == null &&
          (existing == null || existing.role == UserRole.customer)) {
        _logLoginTiming('post_login.partner_entry_route', timer);
        _phoneAuthModel.setLoading(false);
        await _goToPostLoginRoute(navCtx, user, '/partner/opportunities');
        return;
      }

      try {
        final signedInUser = FirebaseAuth.instance.currentUser;
        final signedInPhone = signedInUser?.phoneNumber;

        if (signedInUser != null &&
            signedInPhone != null &&
            signedInPhone.trim().isNotEmpty) {
          _logLoginTiming('post_login.account_id_lookup.start', timer);
          final accountId = await AppState.instance.fetchAccountIdForMobile(
            signedInPhone.trim(),
          );
          _logLoginTiming('post_login.account_id_lookup.done', timer);

          _logLoginTiming('post_login.active_profiles_lookup.start', timer);
          var profiles = accountId != null && accountId.isNotEmpty
              ? await AppState.instance.fetchActiveProfilesForAccount(accountId)
              : <Map<String, dynamic>>[];
          _logLoginTiming(
            'post_login.active_profiles_lookup.done count=${profiles.length}',
            timer,
          );

          if (configRole == UserRole.owner) {
            profiles = workspaceProfiles(
              activeProfiles: profiles,
              isAdmin: await AppState.instance.isConfiguredAdmin(),
              customerName: AppState.instance.displayName,
            );
          }

          if (configRole == UserRole.support) {
            if (!profiles.any(
              (profile) =>
                  (profile['role'] ?? '').toString().toLowerCase() ==
                  'customer',
            )) {
              final customerName = AppState.instance.profile?.name.trim();
              profiles.insert(0, <String, dynamic>{
                'profileId': '__suisakhi_customer__',
                'role': 'customer',
                'displayName': customerName?.isNotEmpty == true
                    ? customerName
                    : 'Customer',
                'isDefaultProfile': true,
                'isSyntheticCustomerProfile': true,
              });
            }
            final supportIndex = profiles.indexWhere(
              (profile) =>
                  (profile['role'] ?? '').toString().toLowerCase() == 'support',
            );
            if (supportIndex >= 0) {
              profiles[supportIndex] = {
                ...profiles[supportIndex],
                'displayName': 'SuiSakhi Helpdesk',
                'isSyntheticHelpdeskProfile': true,
              };
            } else {
              profiles.add(<String, dynamic>{
                'profileId': '__suisakhi_helpdesk__',
                'role': 'support',
                'displayName': 'SuiSakhi Helpdesk',
                'isSyntheticHelpdeskProfile': true,
              });
            }
          }

          debugPrint('SuiSakhi active profile count: ${profiles.length}');
          /*
        debugPrint(
          'SuiSakhi profiles found for account $accountId: ${profiles.length}',
        );

        for (final p in profiles) {
          debugPrint(
            'Profile: role=${p['role']} displayName=${p['displayName']} shopName=${p['shopName']} status=${p['status']}',
          );
        }
*/
          if (profiles.length > 1 && navCtx.mounted) {
            _logLoginTiming('post_login.profile_selection.wait.start', timer);
            final selectedProfile =
                await Navigator.of(
                  navCtx,
                  rootNavigator: true,
                ).push<Map<String, dynamic>>(
                  MaterialPageRoute<Map<String, dynamic>>(
                    builder: (_) => ProfileSelectionScreen(profiles: profiles),
                  ),
                );
            _logLoginTiming('post_login.profile_selection.wait.done', timer);

            if (selectedProfile != null) {
              if (selectedProfile['isSyntheticAdminProfile'] == true) {
                if (!await AppState.instance.isConfiguredAdmin()) {
                  throw StateError('Admin access could not be verified.');
                }
                _phoneAuthModel.setLoading(false);
                if (navCtx.mounted) {
                  await _goToPostLoginRoute(navCtx, user, '/owner');
                }
                return;
              }
              if (selectedProfile['isSyntheticHelpdeskProfile'] == true) {
                _phoneAuthModel.setLoading(false);
                if (navCtx.mounted) {
                  await _goToPostLoginRoute(navCtx, user, '/support');
                }
                return;
              }
              if (selectedProfile['isSyntheticCustomerProfile'] == true) {
                _phoneAuthModel.setLoading(false);
                if (navCtx.mounted) {
                  await _goToPostLoginRoute(navCtx, user, '/home');
                }
                return;
              }

              final selectedProfileId =
                  selectedProfile['profileId']?.toString() ??
                  selectedProfile['docId']?.toString();

              if (accountId != null &&
                  accountId.isNotEmpty &&
                  selectedProfileId != null &&
                  selectedProfileId.trim().isNotEmpty) {
                _logLoginTiming('post_login.active_profile_save.start', timer);
                await AppState.instance.setActiveProfileForAccount(
                  accountId: accountId,
                  profileId: selectedProfileId,
                );
                _logLoginTiming('post_login.active_profile_save.done', timer);

                _phoneAuthModel.setLoading(false);

                if (navCtx.mounted) {
                  await _goToPostLoginRoute(
                    navCtx,
                    user,
                    workspaceProfileDestination(
                      selectedProfile,
                      accountId: accountId,
                      returning: returning,
                    ),
                  );
                }
                return;
              }
            }
          }
          if (profiles.length == 1 && navCtx.mounted) {
            final onlyProfile = profiles.first;

            if (onlyProfile['isSyntheticHelpdeskProfile'] == true) {
              _phoneAuthModel.setLoading(false);
              await _goToPostLoginRoute(navCtx, user, '/support');
              return;
            }
            if (onlyProfile['isSyntheticCustomerProfile'] == true) {
              _phoneAuthModel.setLoading(false);
              await _goToPostLoginRoute(navCtx, user, '/home');
              return;
            }

            final onlyProfileId =
                onlyProfile['profileId']?.toString() ??
                onlyProfile['docId']?.toString();

            if (accountId != null &&
                accountId.isNotEmpty &&
                onlyProfileId != null &&
                onlyProfileId.trim().isNotEmpty) {
              _logLoginTiming('post_login.active_profile_save.start', timer);
              await AppState.instance.setActiveProfileForAccount(
                accountId: accountId,
                profileId: onlyProfileId,
              );
              _logLoginTiming('post_login.active_profile_save.done', timer);

              _phoneAuthModel.setLoading(false);

              if (navCtx.mounted) {
                await _goToPostLoginRoute(
                  navCtx,
                  user,
                  workspaceProfileDestination(
                    onlyProfile,
                    accountId: accountId,
                    returning: returning,
                  ),
                );
              }
              return;
            }
          }
        }
      } catch (e) {
        _logLoginTiming('post_login.profile_resolution.failed', timer);
        debugPrint('Profile selection skipped: $e');
      }

      _phoneAuthModel.setLoading(false);

      if (navCtx.mounted) {
        _logLoginTiming('post_login.fallback_route', timer);
        await _goToPostLoginRoute(
          navCtx,
          user,
          configRole == UserRole.support
              ? '/support'
              : _destinationFor(finalRole),
        );
      }
    }
  }

  // ── Phone / OTP Sign-In ──────────────────────────────────────────────────
  /// Return to Welcome when the user closes the direct phone authentication page.
  void _closePhoneAuthPage(BuildContext pageContext) {
    FocusManager.instance.primaryFocus?.unfocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!pageContext.mounted) return;
      _phoneAuthModel.reset();
      GoRouter.of(pageContext).go('/');
    });
  }

  Future<void> _completePhoneSignIn(PhoneAuthCredential credential) async {
    _phoneAuthModel.setLoading(true);
    await _signInWithPhoneCredential(credential);
  }

  Future<void> _sendPhoneFlowOtp({bool resend = false}) async {
    // Lock synchronously before any network lookup. This blocks a fast double
    // tap/keyboard submit from starting a second Firebase SMS request.
    if (_phoneAuthModel.loading) return;
    if (_phoneAuthModel.requestCooldownSeconds > 0 ||
        _phoneAuthModel.resendCooldownSeconds > 0) {
      return;
    }
    if (resend &&
        (!_phoneAuthModel.otpStep ||
            _phoneAuthModel.resendCooldownSeconds > 0)) {
      return;
    }
    if (resend) _phoneAuthModel.startResendCooldown();
    final requestGeneration = _phoneAuthModel.beginRequest();
    _phoneAuthModel.setLoading(true);
    final timer = Stopwatch()..start();
    _logLoginTiming('otp_request.start', timer);

    // Wait for Firebase's initial auth event before deciding whether this
    // device needs OTP. currentUser can still be null while native credentials
    // are being restored immediately after app startup.
    User? existingUser;
    try {
      existingUser =
          FirebaseAuth.instance.currentUser ??
          await FirebaseAuth.instance.authStateChanges().first.timeout(
            const Duration(seconds: 10),
          );
    } catch (e) {
      _logLoginTiming('otp_request.auth_state_check.failed', timer);
      if (mounted && _phoneAuthModel.loading) {
        _phoneAuthModel.setFailed(
          'Could not check your existing sign-in. Check your connection and try again.',
        );
      }
      debugPrint('Firebase auth state check failed before OTP: $e');
      return;
    }
    _logLoginTiming('otp_request.auth_state_ready', timer);

    // The user may have closed the login page while Firebase initialized.
    if (!mounted || !_phoneAuthModel.loading) return;

    // A restored Firebase session must never trigger another OTP just because
    // the login screen was opened directly.
    if (existingUser != null) {
      _logLoginTiming('otp_request.existing_session_found', timer);
      _scheduleSessionRestore();
      return;
    }
    final nameCtrl = _phoneAuthModel.nameController;
    final phoneCtrl = _phoneAuthModel.phoneController;
    final raw = phoneCtrl.text.trim().replaceAll(RegExp(r'\s+'), '');
    // Accept a 10-digit Indian mobile, +91 followed by 10 digits, or a
    // properly formed international E.164 number. Reject accidental +91+91.
    final indianLocal = RegExp(r'^[6-9][0-9]{9}$').hasMatch(raw);
    final indianE164 = RegExp(r'^\+91[6-9][0-9]{9}$').hasMatch(raw);
    final international = RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(raw);
    if (!indianLocal && !indianE164 && !international) {
      _phoneAuthModel.setFailed(
        'Enter a valid mobile number with country code.',
      );
      return;
    }
    final e164 = indianLocal ? '+91$raw' : raw;
    final display = e164;

    _phoneAuthModel.clearError();
    _phoneAuthModel.flowActive = true;
    _armPhoneWatchdog(timer);

    final name = nameCtrl.text.trim();

    // Name may stay empty: after OTP, [loadUserProfile] + [_resolvedProfileDisplayName]
    // prefer the saved Firestore name for returning users.
    _phoneAuthModel.collectedDisplayName = name;
    _phoneAuthModel.phoneDisplay = display;

    if (_useUatMsg91) {
      if (!RegExp(r'^\+91[6-9][0-9]{9}$').hasMatch(e164)) {
        _cancelPhoneWatchdog();
        _phoneAuthModel.setFailed('Enter a valid Indian mobile number.');
        return;
      }
      try {
        _logLoginTiming('otp_request.msg91.start', timer);
        final result = await FirebaseFunctions.instanceFor(
          region: 'us-central1',
        ).httpsCallable('otpPlanBStart').call(<String, dynamic>{'phone': e164});
        if (requestGeneration != _phoneAuthModel.requestGeneration) return;
        final data = result.data;
        final id = data is Map ? data['challengeId'] : null;
        if (id is! String || id.isEmpty) {
          throw StateError('Missing verification challenge');
        }
        _cancelPhoneWatchdog();
        _phoneAuthModel.otpController.clear();
        _phoneAuthModel.setCodeSent(id, null, msg91: true);
        _logLoginTiming('otp_request.msg91.sent', timer);
      } on FirebaseFunctionsException catch (e) {
        if (requestGeneration != _phoneAuthModel.requestGeneration) return;
        if (kDebugMode) debugPrint('[MSG91] Start failed: ${e.code}');
        _cancelPhoneWatchdog();
        if (resend) _phoneAuthModel.backToPhoneInput();
        if (e.code == 'resource-exhausted' ||
            e.code == 'unavailable' ||
            e.code == 'deadline-exceeded') {
          final details = e.details;
          final retry = details is Map ? details['retryAfterSeconds'] : null;
          _phoneAuthModel.startRequestCooldown(
            seconds: retry is num && retry.isFinite ? retry.ceil() : 300,
          );
        }
        _phoneAuthModel.setFailed(_formatMsg91Error(e));
      } catch (_) {
        if (requestGeneration != _phoneAuthModel.requestGeneration) return;
        _cancelPhoneWatchdog();
        if (resend) _phoneAuthModel.backToPhoneInput();
        _phoneAuthModel.startRequestCooldown();
        _phoneAuthModel.setFailed(
          'Could not start verification. Please wait and try again.',
        );
      }
      return;
    }

    try {
      _logLoginTiming('otp_request.firebase_verify.start', timer);
      await FirebaseAuth.instance.verifyPhoneNumber(
        phoneNumber: e164,
        timeout: const Duration(seconds: 120),
        forceResendingToken: resend
            ? _phoneAuthModel.forceResendingToken
            : null,
        // Android instant verification — auto sign-in. On iOS always show OTP (avoids
        // rare plugin/callback ordering that completes before the OTP UI paints).
        verificationCompleted: (credential) async {
          if (requestGeneration != _phoneAuthModel.requestGeneration) return;
          _logLoginTiming('otp_request.auto_verification_completed', timer);
          _cancelPhoneWatchdog();
          if (!_phoneAuthModel.alive) return;
          _phoneAuthModel.cancelVerificationFailDebounce();
          _phoneAuthModel.setLoading(false);
          if (defaultTargetPlatform == TargetPlatform.iOS) return;
          await _completePhoneSignIn(credential);
        },
        verificationFailed: (e) {
          if (requestGeneration != _phoneAuthModel.requestGeneration) return;
          _logLoginTiming('otp_request.verification_failed', timer);
          debugPrint(
            '[PhoneAuth] verificationFailed code=${e.code}; '
            'message=${e.message}',
          );
          _cancelPhoneWatchdog();
          if (e.code == 'too-many-requests') {
            _phoneAuthModel.startRequestCooldown();
          }

          _phoneAuthModel.debouncedVerificationFailed(
            _formatPhoneVerifyError(e),
          );
        },
        // Do NOT gate on LoginScreen mounted — it can be false during GoRouter URL returns.
        codeSent: (verificationId, resendToken) {
          if (requestGeneration != _phoneAuthModel.requestGeneration) return;
          _logLoginTiming('otp_request.code_sent', timer);
          _cancelPhoneWatchdog();
          if (kDebugMode) {
            debugPrint('[PhoneAuth] codeSent verificationId received');
          }
          _phoneAuthModel.setCodeSent(verificationId, resendToken);
        },
        codeAutoRetrievalTimeout: (verificationId) {
          if (requestGeneration != _phoneAuthModel.requestGeneration) return;
          _logLoginTiming('otp_request.auto_retrieval_timeout', timer);
          if (kDebugMode) {
            debugPrint('[PhoneAuth] codeAutoRetrievalTimeout');
          }
          _phoneAuthModel.mergeTimeoutVerificationId(verificationId);
        },
      );
      _logLoginTiming('otp_request.firebase_verify.returned', timer);
    } catch (e) {
      if (requestGeneration != _phoneAuthModel.requestGeneration) return;
      _logLoginTiming('otp_request.firebase_verify.threw', timer);
      _cancelPhoneWatchdog();
      _phoneAuthModel.cancelVerificationFailDebounce();
      debugPrint('[PhoneAuth] verifyPhoneNumber threw: $e');
      _phoneAuthModel.setFailed(
        'Could not start phone verification. Try again.',
      );
    }
  }

  Future<void> _verifyPhoneFlowOtp() async {
    // Pinput can fire both onCompleted and onSubmitted for the same code.
    if (_phoneAuthModel.loading) return;
    final timer = Stopwatch()..start();
    _logLoginTiming('otp_submit.start', timer);
    final vid = _useUatMsg91
        ? _phoneAuthModel.msg91ChallengeId
        : _phoneAuthModel.verificationId;
    final otpCtrl = _phoneAuthModel.otpController;
    if (vid == null) {
      _phoneAuthModel.setFailed('No verification in progress. Send OTP again.');
      return;
    }
    final code = otpCtrl.text.trim();
    if (!RegExp(r'^[0-9]{6}$').hasMatch(code)) {
      _phoneAuthModel.setFailed('Enter the 6-digit OTP');
      return;
    }
    _phoneAuthModel.clearError();
    _phoneAuthModel.setLoading(true);
    if (_useUatMsg91) {
      final generation = _phoneAuthModel.beginRequest();
      try {
        final result =
            await FirebaseFunctions.instanceFor(region: 'us-central1')
                .httpsCallable('otpPlanBVerify')
                .call(<String, dynamic>{'challengeId': vid, 'otp': code});
        if (generation != _phoneAuthModel.requestGeneration) return;
        final data = result.data;
        final token = data is Map ? data['token'] : null;
        if (token is! String || token.isEmpty) {
          throw StateError('Missing sign-in token');
        }
        final credential = await FirebaseAuth.instance.signInWithCustomToken(
          token,
        );
        final user = credential.user;
        if (user == null) throw StateError('Missing signed-in user');
        _logLoginTiming('otp_submit.msg91.signed_in', timer);
        await _finishPhoneSignIn(user, timer);
      } on FirebaseFunctionsException catch (e) {
        if (generation != _phoneAuthModel.requestGeneration) return;
        if (kDebugMode) debugPrint('[MSG91] Verify failed: ${e.code}');
        if (e.code == 'failed-precondition') {
          _phoneAuthModel.backToPhoneInput();
        }
        _phoneAuthModel.setFailed(_formatMsg91Error(e, verifying: true));
      } on FirebaseAuthException catch (e) {
        if (generation != _phoneAuthModel.requestGeneration) return;
        _phoneAuthModel.backToPhoneInput();
        _phoneAuthModel.setFailed(_formatPhoneVerifyError(e));
      } catch (_) {
        if (generation != _phoneAuthModel.requestGeneration) return;
        _phoneAuthModel.setFailed(
          'Could not complete sign-in. Request a new code if needed.',
        );
      }
      return;
    }
    try {
      final credential = PhoneAuthProvider.credential(
        verificationId: vid,
        smsCode: code,
      );
      _logLoginTiming('otp_submit.credential_created', timer);
      await _completePhoneSignIn(credential);
      _logLoginTiming('otp_submit.sign_in_flow_returned', timer);
    } on FirebaseAuthException catch (e) {
      _logLoginTiming('otp_submit.firebase_failed', timer);
      _phoneAuthModel.setFailed(_formatPhoneVerifyError(e));
    } catch (_) {
      _logLoginTiming('otp_submit.failed', timer);
      _phoneAuthModel.setFailed('Invalid OTP. Please try again.');
    }
  }

  Future<void> _signInToStaging() async {
    if (!kDebugMode ||
        Firebase.app().options.projectId != 'suisakhi-uat-staging') {
      return;
    }
    final credentials = await showDialog<(String, String)>(
      context: context,
      builder: (_) => const _StagingSignInDialog(),
    );
    if (credentials == null) return;
    _phoneAuthModel.setLoading(true);
    try {
      final result = await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: credentials.$1,
        password: credentials.$2,
      );
      final user = result.user;
      if (user == null || user.phoneNumber == null) {
        await FirebaseAuth.instance.signOut();
        _phoneAuthModel.setFailed('This staging test account is unavailable.');
        return;
      }
      await _finishPhoneSignIn(user, Stopwatch()..start());
    } on FirebaseAuthException {
      _phoneAuthModel.setFailed(
        'Staging sign-in failed. Check the test credentials.',
      );
    } catch (_) {
      _phoneAuthModel.setFailed('Could not finish staging sign-in.');
    } finally {
      _phoneAuthModel.setLoading(false);
    }
  }

  Widget _buildPhoneOtpPage() {
    final m = _phoneAuthModel;
    final phoneCtrl = m.phoneController;
    final otpCtrl = m.otpController;

    const fieldScrollPad = EdgeInsets.only(bottom: 100);

    Widget primaryButton() {
      final waitingToRetry =
          !m.otpStep &&
          (m.requestCooldownSeconds > 0 || m.resendCooldownSeconds > 0);
      final phoneRetryLabel = m.requestCooldownSeconds > 0
          ? 'Wait at least ${m.requestCooldownLabel}'
          : 'Send again in ${m.resendCooldownLabel}';
      return SizedBox(
        width: double.infinity,
        height: 48,
        child: ElevatedButton(
          onPressed: m.loading || waitingToRetry
              ? null
              : () {
                  if (m.otpStep) {
                    _verifyPhoneFlowOtp();
                  } else {
                    _sendPhoneFlowOtp();
                  }
                },
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            padding: const EdgeInsets.symmetric(vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: m.loading
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2,
                  ),
                )
              : Text(
                  waitingToRetry
                      ? phoneRetryLabel
                      : m.otpStep
                      ? 'Verify & Sign In'
                      : 'Send OTP',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                  ),
                ),
        ),
      );
    }

    // [Builder] uses context under [Scaffold] body (insets already applied there).
    // Single scroll column keeps fields + button contiguous — no SliverFillRemaining gap.
    return Builder(
      builder: (context) {
        return SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(
            24,
            4,
            24,
            16 + MediaQuery.paddingOf(context).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      m.otpStep ? 'Enter OTP' : 'Sign in with OTP',
                      style: AppTextStyles.titleLarge,
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _closePhoneAuthPage(context),
                    icon: const Icon(
                      Icons.close_rounded,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                m.otpStep
                    ? 'Enter the six-digit code sent to your phone.'
                    : m.partnerEntry
                    ? 'Use your phone number to continue to Partner Opportunities.'
                    : 'Enter your mobile number to sign in or create an account.',
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              if (!m.otpStep) ...[
                /*
                TextField(
                  controller: nameCtrl,
                  keyboardType: TextInputType.name,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  autofocus: true,
                  scrollPadding: fieldScrollPad,
                  decoration: InputDecoration(
                    // Short label — long copy belongs in helper + subtitle (long labels
                    // + prefixIcon + isDense overlap the outline on narrow phones).
                    labelText: 'Your name',
                    hintText: 'e.g. Annaya Sharma',
                    helperText: 'Optional for returning users',
                    helperMaxLines: 1,
                    isDense: false,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 14,
                    ),
                    prefixIcon: const Icon(Icons.person_rounded, size: 20),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onSubmitted: (_) {
                    FocusScope.of(context).nextFocus();
                  },
                ),
                const SizedBox(height: 10),
                */
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.done,
                  scrollPadding: fieldScrollPad,
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: 'Mobile number',
                    hintText: '9876543210',
                    prefixIcon: const Icon(Icons.phone_rounded, size: 20),
                    prefixText: '+91 ',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onSubmitted: (_) {
                    if (!m.loading) _sendPhoneFlowOtp();
                  },
                ),
                const SizedBox(height: 2),
                Text(
                  'India +91. Else include country code.',
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.textHint,
                    fontSize: 11,
                  ),
                ),
              ] else ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.16),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.phone_rounded, color: AppColors.primary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Verification code sent to',
                              style: AppTextStyles.bodySmall.copyWith(
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              m.phoneDisplay,
                              style: AppTextStyles.titleMedium.copyWith(
                                fontSize: 14,
                                color: AppColors.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: m.loading
                            ? null
                            : () {
                                otpCtrl.clear();
                                m.verificationId = null;
                                m.flowActive = false;
                                _phoneAuthModel.backToPhoneInput();
                              },
                        child: const Text('Change'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Pinput(
                  controller: otpCtrl,
                  length: 6,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  closeKeyboardWhenCompleted: true,
                  defaultPinTheme: PinTheme(
                    width: 46,
                    height: 52,
                    textStyle: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.primary.withValues(alpha: 0.35),
                        width: 1.2,
                      ),
                    ),
                  ),
                  focusedPinTheme: PinTheme(
                    width: 48,
                    height: 54,
                    textStyle: const TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.primary, width: 1.8),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.12),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                  ),
                  submittedPinTheme: PinTheme(
                    width: 46,
                    height: 52,
                    textStyle: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.primary, width: 1.3),
                    ),
                  ),
                  errorPinTheme: PinTheme(
                    width: 46,
                    height: 52,
                    textStyle: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: Colors.red,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.red.shade50,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Colors.red.shade300,
                        width: 1.3,
                      ),
                    ),
                  ),
                  onCompleted: (_) {
                    if (!m.loading) _verifyPhoneFlowOtp();
                  },
                  onSubmitted: (_) {
                    if (!m.loading) _verifyPhoneFlowOtp();
                  },
                ),
                const SizedBox(height: 8),
                Center(
                  child: m.requestCooldownSeconds > 0
                      ? Text(
                          'Wait at least ${m.requestCooldownLabel} before trying again',
                          style: AppTextStyles.bodySmall.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        )
                      : m.resendCooldownSeconds > 0
                      ? Text(
                          'Resend OTP in ${m.resendCooldownLabel}',
                          style: AppTextStyles.bodySmall.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        )
                      : TextButton(
                          onPressed: m.loading
                              ? null
                              : () => _sendPhoneFlowOtp(resend: true),
                          child: const Text('Resend OTP'),
                        ),
                ),
              ],
              if (!m.loading && m.error != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.red.shade200),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        size: 16,
                        color: Colors.red,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          m.error!,
                          style: const TextStyle(
                            color: Colors.red,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 20),
              primaryButton(),
              if (kDebugMode &&
                  Firebase.app().options.projectId == 'suisakhi-uat-staging' &&
                  !m.otpStep)
                TextButton(
                  onPressed: m.loading ? null : _signInToStaging,
                  child: const Text('UAT-Staging test sign-in'),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSessionRestoringPage() {
    final error = _sessionRestoreError;
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (error == null)
                  const CircularProgressIndicator()
                else
                  const Icon(
                    Icons.cloud_off_outlined,
                    color: AppColors.error,
                    size: 48,
                  ),
                const SizedBox(height: 18),
                Text(
                  error ?? 'Restoring your SuiSakhi session…',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.bodyMedium,
                ),
                if (error != null) ...[
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: _retrySessionRestore,
                    child: const Text('Retry'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _signInWithPhoneCredential(
    PhoneAuthCredential credential,
  ) async {
    final timer = Stopwatch()..start();
    _logLoginTiming('credential_sign_in.start', timer);
    try {
      final userCred = await FirebaseAuth.instance.signInWithCredential(
        credential,
      );
      _logLoginTiming('credential_sign_in.firebase_done', timer);
      final user = userCred.user;
      if (user == null) {
        _phoneAuthModel.setLoading(false);
        return;
      }
      await _finishPhoneSignIn(user, timer);
    } on FirebaseAuthException catch (e) {
      _logLoginTiming('credential_sign_in.firebase_failed', timer);
      _phoneAuthModel.setFailed(_formatPhoneVerifyError(e));
    } catch (e) {
      _logLoginTiming('credential_sign_in.failed', timer);
      _phoneAuthModel.setFailed('Sign-in failed: $e');
    }
  }

  Future<void> _finishPhoneSignIn(User user, Stopwatch timer) async {
    if (kAppPinEnabled) {
      final resetPin = _kPhoneAuthFlowModel.resetPinAfterOtp;
      _logLoginTiming('credential_sign_in.local_pin_check.start', timer);
      final hasPin = await AppPinStore.hasPin(user.uid);
      _logLoginTiming('credential_sign_in.local_pin_check.done', timer);
      if (resetPin || !hasPin) {
        final saved = await suiSakhiRootNavigatorKey.currentState?.push<bool>(
          MaterialPageRoute<bool>(
            builder: (_) => PinSetupScreen(uid: user.uid, replacing: resetPin),
          ),
        );
        if (saved != true) {
          await FirebaseAuth.instance.signOut();
          _phoneAuthModel.setFailed(
            'PIN setup was not completed. Please sign in again.',
          );
          return;
        }
      }
    } else {
      _logLoginTiming('credential_sign_in.local_pin_check.skipped', timer);
    }
    _kPhoneAuthFlowModel.resetPinAfterOtp = false;
    final partnerEntry = _kPhoneAuthFlowModel.partnerEntry;
    _logLoginTiming('credential_sign_in.post_login.start', timer);
    await _handleSignedInUser(
      user,
      partnerEntry: partnerEntry,
      displayNameOverride:
          _kPhoneAuthFlowModel.collectedDisplayName.trim().isEmpty
          ? null
          : _kPhoneAuthFlowModel.collectedDisplayName.trim(),
    );
    _kPhoneAuthFlowModel.partnerEntry = false;
    _kPhoneAuthFlowModel.flowActive = false;
    _kPhoneAuthFlowModel.setLoading(false);
    _logLoginTiming('credential_sign_in.complete', timer);
  }

  // ── Build ────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closePhoneAuthPage(context);
      },
      child: _PhoneAuthRouteHost(
        model: _phoneAuthModel,
        pageBuilder: _restoringSession
            ? _buildSessionRestoringPage
            : _buildPhoneOtpPage,
      ),
    );
  }
}
