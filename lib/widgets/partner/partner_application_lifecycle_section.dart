import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_text_styles.dart';
import '../../models/partner_application.dart';
import '../../services/firebase_storage_helpers.dart';
import 'partner_agreement_acceptance_dialog.dart';

/// Common lifecycle presentation for every SuiSakhi Partner application.
///
/// This widget is presentation-only. Persistence, navigation, Apply Again,
/// and category-specific hydration remain owned by the application screen.
class PartnerApplicationStatusNotice extends StatelessWidget {
  const PartnerApplicationStatusNotice({
    super.key,
    required this.application,
    required this.partnerLabel,
  });

  final PartnerApplication application;
  final String partnerLabel;

  @override
  Widget build(BuildContext context) {
    final presentation = _presentation(application, partnerLabel);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: presentation.color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: presentation.color.withValues(alpha: 0.30)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(presentation.icon, color: presentation.color, size: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  presentation.title,
                  style: AppTextStyles.titleMedium.copyWith(
                    color: presentation.color,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  presentation.message,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.textSecondary,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static _LifecyclePresentation _presentation(
    PartnerApplication application,
    String partnerLabel,
  ) {
    switch (application.status) {
      case PartnerApplicationStatus.draft:
        return _LifecyclePresentation(
          icon: Icons.edit_document,
          title: 'Application status: Draft',
          message:
              'Complete or update the $partnerLabel application. '
              'Save it for later or submit it for SuiSakhi Admin review.',
          color: const Color(0xFF607D8B),
        );
      case PartnerApplicationStatus.submitted:
        return _LifecyclePresentation(
          icon: Icons.schedule_send_outlined,
          title: 'Application status: Submitted',
          message:
              'The $partnerLabel application has been submitted and is '
              'waiting for SuiSakhi Admin review.',
          color: const Color(0xFFFF9800),
        );
      case PartnerApplicationStatus.underReview:
        return _LifecyclePresentation(
          icon: Icons.manage_search_rounded,
          title: 'Application status: Under Review',
          message:
              'SuiSakhi Admin is reviewing the $partnerLabel application. '
              'Editing is temporarily unavailable.',
          color: const Color(0xFF2196F3),
        );
      case PartnerApplicationStatus.changesRequested:
        final instructions = application.reviewNotes?.trim();
        return _LifecyclePresentation(
          icon: Icons.edit_note_rounded,
          title: 'Application status: Changes Requested',
          message: instructions == null || instructions.isEmpty
              ? 'SuiSakhi Admin needs additional information. Update the '
                    'application and resubmit it for review.'
              : 'Admin comment: $instructions',
          color: const Color(0xFFFF9800),
        );
      case PartnerApplicationStatus.approved:
        return _LifecyclePresentation(
          icon: Icons.verified_rounded,
          title: 'Application status: Approved',
          message:
              'The $partnerLabel application has been approved. The '
              'approved Partner Business Profile remains governed separately.',
          color: const Color(0xFF2E7D32),
        );
      case PartnerApplicationStatus.rejected:
        final reason = application.rejectionReason?.trim();
        return _LifecyclePresentation(
          icon: Icons.cancel_outlined,
          title: 'Application Not Approved',
          message: reason == null || reason.isEmpty
              ? 'SuiSakhi could not approve this application. Contact '
                    'SuiSakhi Helpdesk if clarification is required.'
              : 'Reason: $reason\n\nThe rejected application remains '
                    'unchanged for audit history. You may Apply Again.',
          color: AppColors.error,
        );
      case PartnerApplicationStatus.suspended:
        return _LifecyclePresentation(
          icon: Icons.pause_circle_outline_rounded,
          title: 'Application status: Suspended',
          message:
              'This $partnerLabel application or Partner Business Profile '
              'is currently suspended. Review Admin instructions or contact '
              'SuiSakhi Helpdesk.',
          color: const Color(0xFFD84315),
        );
      case PartnerApplicationStatus.inactive:
        return _LifecyclePresentation(
          icon: Icons.block_outlined,
          title: 'Application status: Inactive',
          message:
              'This $partnerLabel application or Partner Business Profile '
              'is currently inactive.',
          color: const Color(0xFF757575),
        );
    }
  }
}

/// Common lifecycle-aware actions for every Partner application screen.
///
/// Each screen supplies callbacks so category-specific save and hydration logic
/// remains outside this reusable component.
class PartnerApplicationLifecycleActions extends StatefulWidget {
  const PartnerApplicationLifecycleActions({
    super.key,
    required this.application,
    required this.saving,
    required this.canSaveDraft,
    required this.canSubmit,
    required this.onSaveDraft,
    required this.onSubmitForReview,
    required this.onApplyAgain,
    required this.onContinueLater,
  });

  final PartnerApplication application;
  final bool saving;
  final bool canSaveDraft;
  final bool canSubmit;
  final VoidCallback onSaveDraft;
  final Future<void> Function(Map<String, dynamic> legalAcceptance)
  onSubmitForReview;
  final VoidCallback onApplyAgain;
  final VoidCallback onContinueLater;

  @override
  State<PartnerApplicationLifecycleActions> createState() =>
      _PartnerApplicationLifecycleActionsState();
}

class _PartnerApplicationLifecycleActionsState
    extends State<PartnerApplicationLifecycleActions> {
  final _picker = ImagePicker();
  final Map<String, XFile> _identityDocuments = {};
  bool _uploadingDocuments = false;

  @override
  Widget build(BuildContext context) {
    final status = widget.application.status;

    if (status == PartnerApplicationStatus.rejected) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton.icon(
            onPressed: widget.saving ? null : widget.onApplyAgain,
            icon: widget.saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.refresh_rounded),
            label: Text(
              widget.saving ? 'Creating New Application...' : 'Apply Again',
            ),
          ),
          const SizedBox(height: 10),
          _backButton(),
        ],
      );
    }

    if (status == PartnerApplicationStatus.submitted ||
        status == PartnerApplicationStatus.underReview ||
        status == PartnerApplicationStatus.approved ||
        status == PartnerApplicationStatus.suspended ||
        status == PartnerApplicationStatus.inactive) {
      return _backButton();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          onPressed: widget.canSaveDraft && !widget.saving
              ? widget.onSaveDraft
              : null,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
            textStyle: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          icon: widget.saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.save_outlined),
          label: Text(widget.saving ? 'Saving Draft...' : 'Save Draft'),
        ),
        const SizedBox(height: 10),
        _identityDocumentSection(),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed:
              widget.canSubmit &&
                  _identityDocuments.length == 3 &&
                  !widget.saving &&
                  !_uploadingDocuments
              ? () => _reviewAgreementsAndSubmit(context)
              : null,
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
            textStyle: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          icon: _uploadingDocuments
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.send_rounded),
          label: Text(
            widget.application.status ==
                    PartnerApplicationStatus.changesRequested
                ? 'Resubmit for Review'
                : 'Submit for Review',
          ),
        ),
        const SizedBox(height: 10),
        _backButton(label: 'Continue Later', icon: Icons.schedule_outlined),
      ],
    );
  }

  Widget _backButton({
    String label = 'Back to Partner Opportunities',
    IconData icon = Icons.arrow_back_rounded,
  }) {
    return OutlinedButton.icon(
      onPressed: widget.saving ? null : widget.onContinueLater,
      icon: Icon(icon),
      label: Text(label),
    );
  }

  Future<void> _reviewAgreementsAndSubmit(BuildContext context) async {
    try {
      final acceptance = await PartnerAgreementAcceptanceDialog.show(
        context,
        widget.application,
      );
      if (acceptance == null || !context.mounted) return;
      setState(() => _uploadingDocuments = true);
      final identityDocuments = await _uploadIdentityDocuments();
      await widget.onSubmitForReview({
        ...acceptance,
        'identityDocuments': identityDocuments,
      });
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Bad state: ', '')),
        ),
      );
    } finally {
      if (mounted) setState(() => _uploadingDocuments = false);
    }
  }

  Widget _identityDocumentSection() {
    const documents = <(String, String)>[
      ('aadhaarFront', 'Aadhaar card · front'),
      ('aadhaarBack', 'Aadhaar card · back'),
      ('addressProof', 'Address proof · not Aadhaar'),
    ];
    return Card(
      color: const Color(0xFFFFF4F8),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Identity documents for review',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            const Text(
              'Add the front and back of Aadhaar plus one different address proof. Only you and SuiSakhi Admin can view these files.',
            ),
            const SizedBox(height: 8),
            for (final (key, label) in documents)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: Icon(
                  _identityDocuments.containsKey(key)
                      ? Icons.check_circle_outline
                      : Icons.add_a_photo_outlined,
                  color: _identityDocuments.containsKey(key)
                      ? Colors.green
                      : AppColors.primary,
                ),
                title: Text(label),
                subtitle: Text(
                  _identityDocuments.containsKey(key)
                      ? 'Photo attached'
                      : 'Choose a photo or take one',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: widget.saving || _uploadingDocuments
                    ? null
                    : () => _pickIdentityDocument(key, label),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickIdentityDocument(String key, String label) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take photo'),
              onTap: () => Navigator.pop(sheetContext, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.pop(sheetContext, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    try {
      final file = await _picker.pickImage(
        source: source,
        imageQuality: 92,
        maxWidth: 2200,
      );
      if (file != null && mounted) {
        setState(() => _identityDocuments[key] = file);
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not attach $label. Please retry.')),
      );
    }
  }

  Future<Map<String, String>> _uploadIdentityDocuments() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('Sign in before submitting documents.');
    final applicationId = widget.application.id;
    const keys = ['aadhaarFront', 'aadhaarBack', 'addressProof'];
    final result = <String, String>{};
    for (final key in keys) {
      final file = _identityDocuments[key];
      if (file == null) {
        throw StateError('Attach all three identity documents.');
      }
      final name = switch (key) {
        'aadhaarFront' => 'aadhaar_front',
        'aadhaarBack' => 'aadhaar_back',
        _ => 'address_proof',
      };
      final path =
          'partner_application_documents/$applicationId/${user.uid}/$name';
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) throw StateError('$key photo is empty.');
      await FirebaseStorageHelpers.putImage(
        ref: FirebaseStorage.instance.ref(path),
        bytes: bytes,
        contentType: FirebaseStorageHelpers.imageContentType(
          mimeType: file.mimeType,
          path: file.path,
        ),
        customMetadata: {
          'ownerUid': user.uid,
          'applicationId': applicationId,
          'documentType': key,
        },
      );
      result[key] = path;
    }
    return result;
  }
}

class _LifecyclePresentation {
  const _LifecyclePresentation({
    required this.icon,
    required this.title,
    required this.message,
    required this.color,
  });

  final IconData icon;
  final String title;
  final String message;
  final Color color;
}
