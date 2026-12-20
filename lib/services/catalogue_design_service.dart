import 'dart:io' show File;
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:image_picker/image_picker.dart';

import '../models/catalogue_agreement.dart';
import '../models/catalogue_design.dart';
import '../models/catalogue_design_asset.dart';
import '../models/catalogue_design_version.dart';
import '../models/catalogue_design_view.dart';
import '../models/catalogue_processing_status.dart';
import '../models/catalogue_view_candidate.dart';
import 'catalogue_upload_policy.dart';
import 'firebase_storage_helpers.dart';

class PublishedCatalogueBundle {
  const PublishedCatalogueBundle({required this.version, required this.views});

  final CatalogueDesignVersion version;
  final List<CatalogueDesignView> views;

  CatalogueDesignView? get primaryView {
    if (views.isEmpty) return null;
    final primaryId = version.primaryViewId?.trim() ?? '';
    for (final view in views) {
      if (view.viewId == primaryId) return view;
    }
    for (final view in views) {
      if (view.isPrimary) return view;
    }
    return views.first;
  }
}

class CatalogueDesignService {
  CatalogueDesignService._();

  static final FirebaseFirestore _db = FirebaseFirestore.instance;
  static final FirebaseStorage _storage = FirebaseStorage.instanceFor(
    app: Firebase.app(),
  );
  static final FirebaseFunctions _functions = FirebaseFunctions.instance;

  static CollectionReference<Map<String, dynamic>> get _designs =>
      _db.collection('designs');

  static Stream<List<CatalogueDesign>> watchPublishedDesigns({
    String? garmentTypeCode,
    String? occasionCode,
  }) {
    Query<Map<String, dynamic>> query = _designs
        .where('lifecycleStatus', isEqualTo: 'approved')
        .where('publicationStatus', isEqualTo: 'published')
        .where(
          'commercial.commercialType',
          whereIn: const ['free', 'paid', 'premium'],
        );
    final garment = garmentTypeCode?.trim() ?? '';
    if (garment.isNotEmpty) {
      query = query.where('garmentTypeCodes', arrayContains: garment);
    }
    return query.snapshots().map((snapshot) {
      final designs = snapshot.docs
          .map(CatalogueDesign.fromDoc)
          .where(
            (design) =>
                design.commercial.commercialType ==
                    CatalogueCommercialType.free ||
                design.commercial.commercialType ==
                    CatalogueCommercialType.paid ||
                design.commercial.commercialType ==
                    CatalogueCommercialType.premium,
          )
          .toList();
      final occasion = occasionCode?.trim() ?? '';
      if (occasion.isEmpty) return designs;
      return designs
          .where((design) => design.occasionCodes.contains(occasion))
          .toList();
    });
  }

  /// Returns the version and views a Customer is allowed to preview.
  /// The public catalogue always resolves the published version, never a draft.
  static Future<PublishedCatalogueBundle?> getPublishedBundle(
    CatalogueDesign design,
  ) async {
    if (!design.isPublished ||
        (design.commercial.commercialType != CatalogueCommercialType.free &&
            design.commercial.commercialType != CatalogueCommercialType.paid &&
            design.commercial.commercialType !=
                CatalogueCommercialType.premium)) {
      return null;
    }
    final versionId = design.activeVersionId?.trim() ?? '';
    if (versionId.isEmpty) return null;
    final versionRef = _designs
        .doc(design.designId)
        .collection('versions')
        .doc(versionId);
    final versionDoc = await versionRef.get();
    if (!versionDoc.exists) return null;
    final version = CatalogueDesignVersion.fromMap(versionDoc.data()!);
    final viewSnapshot = await versionRef
        .collection('views')
        .orderBy('displayOrder')
        .get();
    final views = viewSnapshot.docs
        .where((document) => document.data()['excludedFromVersion'] != true)
        .map((document) => CatalogueDesignView.fromMap(document.data()))
        .toList(growable: false);
    final publishedViews = views.isNotEmpty
        ? views
        : version.legacyView == null
        ? const <CatalogueDesignView>[]
        : <CatalogueDesignView>[version.legacyView!];
    if (publishedViews.isEmpty) return null;
    return PublishedCatalogueBundle(version: version, views: publishedViews);
  }

  static Stream<List<CatalogueViewCandidate>> watchViewCandidates({
    required String designId,
    required String versionId,
  }) {
    return _designs
        .doc(designId.trim())
        .collection('versions')
        .doc(versionId.trim())
        .collection('generated_view_candidates')
        .orderBy('candidateIndex')
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map(CatalogueViewCandidate.fromDoc)
              .where((candidate) => candidate.status == 'pendingSelection')
              .toList(growable: false),
        );
  }

  static Stream<List<CatalogueViewReconstructionRun>>
  watchViewReconstructionRuns({
    required String designId,
    required String versionId,
  }) {
    return _designs
        .doc(designId.trim())
        .collection('versions')
        .doc(versionId.trim())
        .collection('view_reconstruction_runs')
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map(CatalogueViewReconstructionRun.fromDoc)
              .toList(growable: false),
        );
  }

  static Future<void> selectViewCandidate(
    CatalogueViewCandidate candidate,
  ) async {
    await _functions.httpsCallable('selectCatalogueViewCandidate').call({
      'designId': candidate.designId,
      'versionId': candidate.versionId,
      'candidateId': candidate.candidateId,
    });
  }

  static Future<void> retryViewReconstruction({
    required String designId,
    required String versionId,
    String? sourceViewType,
  }) async {
    await _functions.httpsCallable('retryCatalogueViewReconstruction').call({
      'designId': designId,
      'versionId': versionId,
      'sourceViewType': ?sourceViewType,
    });
  }

  static Future<List<Map<String, String>>> generateFabricPreviews({
    required String designId,
    required String versionId,
    required String fabricImageBase64,
    required String fabricMimeType,
  }) async {
    final endpoint = Firebase.app().options.projectId == 'suisakhi-uat'
        ? 'generateCatalogueFabricPreviewsV2'
        : 'generateCatalogueFabricPreviews';
    final result = await _functions
        .httpsCallable(
          endpoint,
          options: HttpsCallableOptions(timeout: const Duration(seconds: 560)),
        )
        .call({
          'designId': designId,
          'versionId': versionId,
          'fabricImageBase64': fabricImageBase64,
          'fabricMimeType': fabricMimeType,
        });
    final data = result.data;
    final previews = data is Map ? data['previews'] : null;
    if (previews is! List) return const [];
    return previews
        .whereType<Map>()
        .map(
          (preview) => preview.map(
            (key, value) => MapEntry(key.toString(), value.toString()),
          ),
        )
        .toList(growable: false);
  }

  static Stream<List<CatalogueDesign>> watchMySubmissions() {
    final uid = _requireUid();
    return _designs
        .where('submittedByUid', isEqualTo: uid)
        .snapshots()
        .map(
          (snapshot) =>
              snapshot.docs.map(CatalogueDesign.fromDoc).toList()..sort(
                (a, b) =>
                    (b.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0))
                        .compareTo(
                          a.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0),
                        ),
              ),
        );
  }

  static Future<String> createDraft({
    required CatalogueDesignOwnerType ownerType,
    required String title,
    required CatalogueDesignCommercial commercial,
    String? ownerAccountId,
    String? ownerProfileId,
    String? description,
    List<String> garmentTypeCodes = const [],
    List<String> occasionCodes = const [],
    List<String> styleCodes = const [],
    List<String> fabricCompatibilityCodes = const [],
    CatalogueAgreementAcceptance? catalogueAgreement,
    CatalogueRightsDeclaration? rightsDeclaration,
  }) async {
    final uid = _requireUid();
    final doc = _designs.doc();
    final design = CatalogueDesign(
      designId: doc.id,
      ownerType: ownerType,
      submittedByUid: uid,
      ownerAccountId: ownerAccountId,
      ownerProfileId: ownerProfileId,
      title: title.trim().isEmpty ? 'Untitled Design' : title.trim(),
      description: description,
      garmentTypeCodes: garmentTypeCodes,
      occasionCodes: occasionCodes,
      styleCodes: styleCodes,
      fabricCompatibilityCodes: fabricCompatibilityCodes,
      commercial: commercial,
      catalogueAgreement: catalogueAgreement,
      rightsDeclaration: rightsDeclaration,
      lifecycleStatus: CatalogueDesignLifecycleStatus.draft,
      publicationStatus: CataloguePublicationStatus.unpublished,
    );
    final payload = design.toMap()
      ..['createdAt'] = FieldValue.serverTimestamp()
      ..['updatedAt'] = FieldValue.serverTimestamp();
    await doc.set(payload);
    return doc.id;
  }

  static Future<CatalogueDesignVersion> createVersion({
    required String designId,
  }) async {
    final uid = _requireUid();
    final normalizedDesignId = designId.trim();
    if (normalizedDesignId.isEmpty) {
      throw StateError('Catalogue design ID is required.');
    }
    final designRef = _designs.doc(normalizedDesignId);
    final designSnapshot = await designRef.get();
    if (!designSnapshot.exists) {
      throw StateError('Catalogue design not found.');
    }
    final versionRef = designRef.collection('versions').doc();
    final version = CatalogueDesignVersion(
      versionId: versionRef.id,
      designId: normalizedDesignId,
      versionNumber: await _nextVersionNumber(designRef),
      viewCount: 0,
      processing: const CatalogueProcessingResult(
        status: CatalogueProcessingStatus.queued,
      ),
      submittedByUid: uid,
      submittedAt: DateTime.now(),
    );
    await versionRef.set(
      version.toMap()
        ..['createdAt'] = FieldValue.serverTimestamp()
        ..['updatedAt'] = FieldValue.serverTimestamp(),
    );
    return version;
  }

  static Future<CatalogueDesignView> uploadView({
    required String designId,
    required String versionId,
    required XFile file,
    required CatalogueDesignViewType viewType,
    required int displayOrder,
    required bool isPrimary,
    String? title,
  }) async {
    final validation = await CatalogueUploadPolicy.validate(file);
    if (!validation.accepted) {
      throw StateError(
        validation.errorMessage ?? 'Catalogue view upload rejected.',
      );
    }
    final normalizedDesignId = designId.trim();
    final normalizedVersionId = versionId.trim();
    final versionRef = _designs
        .doc(normalizedDesignId)
        .collection('versions')
        .doc(normalizedVersionId);
    final versionSnapshot = await versionRef.get();
    final designSnapshot = await _designs.doc(normalizedDesignId).get();

    final designData = designSnapshot.data();

    debugPrint(
      'CATALOGUE_DESIGN_DEBUG '
      'exists=${designSnapshot.exists} '
      'ownerType=${designData?['ownerType']} '
      'ownerAccountId=${designData?['ownerAccountId']} '
      'ownerProfileId=${designData?['ownerProfileId']} '
      'submittedByUid=${designData?['submittedByUid']} '
      'lifecycleStatus=${designData?['lifecycleStatus']} '
      'publicationStatus=${designData?['publicationStatus']}',
    );
    if (!versionSnapshot.exists) {
      throw StateError('Catalogue version not found.');
    }
    final viewRef = versionRef.collection('views').doc();
    final extension = validation.extension!;
    final storagePath =
        'catalogue_designs/$normalizedDesignId/'
        'versions/$normalizedVersionId/'
        'views/${viewRef.id}/original/source.$extension';
    final storageRef = _storage.ref(storagePath);
    debugPrint(
      'CATALOGUE_STORAGE_DEBUG '
      'uid=${FirebaseAuth.instance.currentUser?.uid} '
      'designId=$normalizedDesignId '
      'versionId=$normalizedVersionId '
      'path=$storagePath '
      'contentType=${validation.contentType} '
      'extension=${validation.extension} '
      'bytes=${validation.byteSize}',
    );
    File? ioFile;
    if (!kIsWeb && file.path.isNotEmpty) {
      final candidate = File(file.path);
      if (await candidate.exists() && await candidate.length() > 0) {
        ioFile = candidate;
      }
    }
    Uint8List? bytes;
    if (ioFile == null) {
      bytes = Uint8List.fromList(await file.readAsBytes());
    }
    try {
      final downloadUrl = await FirebaseStorageHelpers.putImageGetDownloadUrl(
        ref: storageRef,
        file: ioFile,
        bytes: bytes,
        contentType: validation.contentType!,
      );
      if (downloadUrl == null) {
        throw StateError('The Design View could not be uploaded.');
      }
      final view = CatalogueDesignView(
        viewId: viewRef.id,
        designId: normalizedDesignId,
        versionId: normalizedVersionId,
        viewType: viewType,
        displayOrder: displayOrder,
        isPrimary: isPrimary,
        title: title,
        originalAsset: CatalogueDesignAsset(
          assetType: CatalogueAssetType.original,
          storagePath: storagePath,
          downloadUrl: downloadUrl,
          mimeType: validation.contentType!,
          byteSize: validation.byteSize!,
          createdAt: DateTime.now(),
        ),
        processing: const CatalogueProcessingResult(
          status: CatalogueProcessingStatus.queued,
          missingLayers: CatalogueSvgLayer.values,
        ),
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      await viewRef.set(
        view.toMap()
          ..['createdAt'] = FieldValue.serverTimestamp()
          ..['updatedAt'] = FieldValue.serverTimestamp(),
      );
      return view;
    } catch (_) {
      try {
        await storageRef.delete();
      } catch (_) {
        // Best-effort orphan cleanup only.
      }
      rethrow;
    }
  }

  static Future<void> finalizeVersion({
    required String designId,
    required CatalogueDesignVersion version,
    required List<CatalogueDesignView> views,
  }) async {
    if (views.isEmpty || views.length > 10) {
      throw StateError('A Catalogue version requires 1 to 10 Design Views.');
    }
    final primaryViews = views
        .where((view) => view.isPrimary)
        .toList(growable: false);
    if (primaryViews.length != 1) {
      throw StateError('Select exactly one Primary View.');
    }
    final primaryView = primaryViews.single;
    if (!primaryView.viewType.canBePrimary) {
      throw StateError(
        'Primary View must be Front, Back, Combined Front + Back, or Single View.',
      );
    }
    final normalizedDesignId = designId.trim();
    final designRef = _designs.doc(normalizedDesignId);
    final versionRef = designRef.collection('versions').doc(version.versionId);
    final batch = _db.batch();
    batch.update(versionRef, {
      'primaryViewId': primaryView.viewId,
      'viewCount': views.length,
      'processing': const CatalogueProcessingResult(
        status: CatalogueProcessingStatus.queued,
      ).toMap(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    batch.update(designRef, {
      'activeVersionId': version.versionId,
      'lifecycleStatus': CatalogueDesignLifecycleStatus.uploaded.name,
      'processingStatus': CatalogueProcessingStatus.queued.name,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
  }

  // Legacy single-view upload retained for existing flows and records.
  static Future<CatalogueDesignVersion> uploadOriginal({
    required String designId,
    required XFile file,
  }) async {
    final uid = _requireUid();
    final validation = await CatalogueUploadPolicy.validate(file);
    if (!validation.accepted) {
      throw StateError(validation.errorMessage ?? 'Catalogue upload rejected.');
    }
    final designRef = _designs.doc(designId.trim());
    final versionRef = designRef.collection('versions').doc();
    final versionId = versionRef.id;
    final extension = validation.extension!;
    final storagePath =
        'catalogue_designs/$designId/versions/$versionId/original/source.$extension';
    final storageRef = _storage.ref(storagePath);
    File? ioFile;
    if (!kIsWeb && file.path.isNotEmpty) {
      final candidate = File(file.path);
      if (await candidate.exists() && await candidate.length() > 0) {
        ioFile = candidate;
      }
    }
    Uint8List? bytes;
    if (ioFile == null) {
      bytes = Uint8List.fromList(await file.readAsBytes());
    }
    try {
      final downloadUrl = await FirebaseStorageHelpers.putImageGetDownloadUrl(
        ref: storageRef,
        file: ioFile,
        bytes: bytes,
        contentType: validation.contentType!,
      );
      if (downloadUrl == null) {
        throw StateError('The original Catalogue asset could not be uploaded.');
      }
      final version = CatalogueDesignVersion(
        versionId: versionId,
        designId: designId,
        versionNumber: await _nextVersionNumber(designRef),
        originalAsset: CatalogueDesignAsset(
          assetType: CatalogueAssetType.original,
          storagePath: storagePath,
          downloadUrl: downloadUrl,
          mimeType: validation.contentType!,
          byteSize: validation.byteSize!,
          createdAt: DateTime.now(),
        ),
        processing: const CatalogueProcessingResult(
          status: CatalogueProcessingStatus.queued,
          missingLayers: CatalogueSvgLayer.values,
        ),
        submittedByUid: uid,
        submittedAt: DateTime.now(),
      );
      final batch = _db.batch();
      batch.set(
        versionRef,
        version.toMap()
          ..['createdAt'] = FieldValue.serverTimestamp()
          ..['updatedAt'] = FieldValue.serverTimestamp(),
      );
      batch.update(designRef, {
        'activeVersionId': versionId,
        'lifecycleStatus': CatalogueDesignLifecycleStatus.uploaded.name,
        'processingStatus': CatalogueProcessingStatus.queued.name,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      await batch.commit();
      return version;
    } catch (_) {
      try {
        await storageRef.delete();
      } catch (_) {
        // Best-effort orphan cleanup.
      }
      rethrow;
    }
  }

  static Future<void> submitForReview(String designId) async {
    final uid = _requireUid();
    final ref = _designs.doc(designId.trim());
    await _db.runTransaction((transaction) async {
      final snapshot = await transaction.get(ref);
      if (!snapshot.exists) throw StateError('Catalogue design not found.');
      final design = CatalogueDesign.fromDoc(snapshot);
      if (design.submittedByUid != uid) {
        throw StateError('Only the submitting user can submit this design.');
      }
      if (design.activeVersionId == null) {
        throw StateError('Upload an original design asset before submission.');
      }
      if (design.ownerType == CatalogueDesignOwnerType.designer) {
        if (design.catalogueAgreement == null) {
          throw StateError('Accept the current Catalogue agreement first.');
        }
        if (design.rightsDeclaration?.isComplete != true) {
          throw StateError('Complete the per-design rights declaration first.');
        }
      }
      transaction.update(ref, {
        'lifecycleStatus': CatalogueDesignLifecycleStatus.readyForReview.name,
        'reviewNotes': null,
        'rejectionReason': null,
        'submittedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  static Future<void> markChangesRequested({
    required String designId,
    required String reviewNotes,
  }) async {
    final notes = reviewNotes.trim();
    if (notes.isEmpty) throw StateError('Review instructions are required.');
    await _designs.doc(designId.trim()).update({
      'lifecycleStatus': CatalogueDesignLifecycleStatus.changesRequested.name,
      'reviewNotes': notes,
      'rejectionReason': null,
      'reviewedByUid': _requireUid(),
      'reviewedAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  static Future<void> approve({
    required String designId,
    double? approvedDesignCharge,
    String? commercialVersion,
  }) async {
    final ref = _designs.doc(designId.trim());
    await _db.runTransaction((transaction) async {
      final snapshot = await transaction.get(ref);
      if (!snapshot.exists) throw StateError('Catalogue design not found.');
      final design = CatalogueDesign.fromDoc(snapshot);
      if (design.commercial.commercialType != CatalogueCommercialType.free &&
          design.commercial.commercialType != CatalogueCommercialType.paid &&
          design.commercial.commercialType != CatalogueCommercialType.premium) {
        throw StateError(
          'Only Free, Paid, or Premium designs can be approved for the Customer catalogue.',
        );
      }
      final commercial = CatalogueDesignCommercial(
        commercialType: design.commercial.commercialType,
        currency: design.commercial.currency,
        designerExpectedPrice: design.commercial.designerExpectedPrice,
        approvedDesignCharge: approvedDesignCharge,
        royaltyRuleId: design.commercial.royaltyRuleId,
        commercialVersion: commercialVersion,
      );
      transaction.update(ref, {
        'commercial': commercial.toMap(),
        'lifecycleStatus': CatalogueDesignLifecycleStatus.approved.name,
        'reviewNotes': null,
        'rejectionReason': null,
        'reviewedByUid': _requireUid(),
        'reviewedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  static Future<void> updateApprovedDesignCharge({
    required String designId,
    required double approvedDesignCharge,
  }) async {
    if (!approvedDesignCharge.isFinite || approvedDesignCharge < 0) {
      throw StateError('Enter a valid non-negative design rate.');
    }
    final ref = _designs.doc(designId.trim());
    await _db.runTransaction((transaction) async {
      final snapshot = await transaction.get(ref);
      if (!snapshot.exists) throw StateError('Catalogue design not found.');
      final design = CatalogueDesign.fromDoc(snapshot);
      if (design.lifecycleStatus != CatalogueDesignLifecycleStatus.approved) {
        throw StateError('Only an approved design can have its rate adjusted.');
      }
      if (design.commercial.commercialType != CatalogueCommercialType.paid &&
          design.commercial.commercialType != CatalogueCommercialType.premium) {
        throw StateError('Only Paid or Premium designs have a rate.');
      }
      final currentVersion =
          double.tryParse(design.commercial.commercialVersion ?? '') ?? 1.0;
      final commercial = CatalogueDesignCommercial(
        commercialType: design.commercial.commercialType,
        currency: design.commercial.currency,
        designerExpectedPrice: design.commercial.designerExpectedPrice,
        approvedDesignCharge: approvedDesignCharge,
        royaltyRuleId: design.commercial.royaltyRuleId,
        commercialVersion: (currentVersion + 0.1).toStringAsFixed(1),
      );
      transaction.update(ref, {
        'commercial': commercial.toMap(),
        'priceUpdatedByUid': _requireUid(),
        'priceUpdatedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  static Future<void> reject({
    required String designId,
    required String reason,
  }) async {
    final normalized = reason.trim();
    if (normalized.length < 10) {
      throw StateError('Provide a clear rejection reason.');
    }
    await _designs.doc(designId.trim()).update({
      'lifecycleStatus': CatalogueDesignLifecycleStatus.rejected.name,
      'rejectionReason': normalized,
      'reviewNotes': null,
      'reviewedByUid': _requireUid(),
      'reviewedAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  static Future<void> publish(String designId) async {
    final ref = _designs.doc(designId.trim());
    await _db.runTransaction((transaction) async {
      final snapshot = await transaction.get(ref);
      if (!snapshot.exists) throw StateError('Catalogue design not found.');
      final design = CatalogueDesign.fromDoc(snapshot);
      if (design.lifecycleStatus != CatalogueDesignLifecycleStatus.approved) {
        throw StateError('Only an approved Catalogue design can be published.');
      }
      if (design.commercial.commercialType != CatalogueCommercialType.free &&
          design.commercial.commercialType != CatalogueCommercialType.paid &&
          design.commercial.commercialType != CatalogueCommercialType.premium) {
        throw StateError(
          'Only Free, Paid, or Premium designs can be published to Customers.',
        );
      }
      transaction.update(ref, {
        'publicationStatus': CataloguePublicationStatus.published.name,
        'publishedByUid': _requireUid(),
        'publishedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  static Future<void> unpublish(String designId) async {
    await _designs.doc(designId.trim()).update({
      'publicationStatus': CataloguePublicationStatus.unpublished.name,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  static Future<int> _nextVersionNumber(
    DocumentReference<Map<String, dynamic>> designRef,
  ) async {
    final snapshot = await designRef
        .collection('versions')
        .orderBy('versionNumber', descending: true)
        .limit(1)
        .get();
    if (snapshot.docs.isEmpty) return 1;
    final raw = snapshot.docs.first.data()['versionNumber'];
    final current = raw is int ? raw : int.tryParse(raw?.toString() ?? '') ?? 0;
    return current + 1;
  }

  static String _requireUid() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid.isEmpty) {
      throw StateError('A signed-in user is required.');
    }
    return uid;
  }
}
