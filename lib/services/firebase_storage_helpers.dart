import 'dart:async';
import 'dart:io' show File;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart' show compute, kIsWeb;

class _ImageOptimizationInput {
  const _ImageOptimizationInput(this.bytes, this.contentType);

  final Uint8List bytes;
  final String contentType;
}

Uint8List? _optimizeRasterImage(_ImageOptimizationInput input) {
  final type = input.contentType.toLowerCase();
  if (!const {
    'image/jpeg',
    'image/jpg',
    'image/png',
    'image/webp',
  }.contains(type)) {
    return null;
  }
  try {
    final decoded = img.decodeImage(input.bytes);
    if (decoded == null) return null;
    final oriented = img.bakeOrientation(decoded);
    const maxDimension = 2048;
    final resized =
        oriented.width <= maxDimension && oriented.height <= maxDimension
        ? oriented
        : img.copyResize(
            oriented,
            width: oriented.width >= oriented.height ? maxDimension : null,
            height: oriented.height > oriented.width ? maxDimension : null,
            interpolation: img.Interpolation.average,
          );
    final optimized = switch (type) {
      'image/jpeg' || 'image/jpg' => img.encodeJpg(resized, quality: 84),
      'image/png' => img.encodePng(resized, level: 9),
      'image/webp' => img.encodeWebP(resized),
      _ => input.bytes,
    };
    return optimized.length < input.bytes.length ? optimized : null;
  } catch (_) {
    return null;
  }
}

/// Shared image upload + download URL with retries (auth token, propagation, rules).
class FirebaseStorageHelpers {
  FirebaseStorageHelpers._();

  static bool _isObjectNotFound(FirebaseException e) {
    final c = e.code.toLowerCase();
    return c == 'object-not-found' || c.contains('object-not-found');
  }

  static Future<void> _refreshIdToken() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    try {
      await user.getIdToken(true);
    } catch (_) {}
  }

  /// Prefer [file] on iOS/Android (streaming upload); falls back to [bytes].
  static Future<String?> putImageGetDownloadUrl({
    required Reference ref,
    Uint8List? bytes,
    File? file,
    required String contentType,
    Map<String, String>? customMetadata,
  }) async {
    await putImage(
      ref: ref,
      bytes: bytes,
      file: file,
      contentType: contentType,
      customMetadata: customMetadata,
    );
    return getDownloadUrlWithRetry(ref);
  }

  /// Uploads an optimized image without creating or returning a shareable URL.
  /// Use this for private identity evidence and other restricted documents.
  static Future<void> putImage({
    required Reference ref,
    Uint8List? bytes,
    File? file,
    required String contentType,
    Map<String, String>? customMetadata,
    bool verifyObjectVisibility = true,
  }) async {
    await _refreshIdToken();

    Uint8List? sourceBytes = bytes;
    final fileIsReadable =
        !kIsWeb &&
        file != null &&
        await file.exists() &&
        await file.length() > 0;
    if (sourceBytes == null && fileIsReadable) {
      final length = await file.length();
      // Avoid loading unusually large uploads into memory on a mobile device.
      if (length <= 40 * 1024 * 1024) sourceBytes = await file.readAsBytes();
    }
    Uint8List? optimizedBytes;
    if (sourceBytes != null &&
        sourceBytes.isNotEmpty &&
        sourceBytes.length <= 40 * 1024 * 1024) {
      try {
        optimizedBytes = await compute(
          _optimizeRasterImage,
          _ImageOptimizationInput(sourceBytes, contentType),
        );
      } catch (_) {
        optimizedBytes = null;
      }
    }
    final uploadBytes = optimizedBytes ?? sourceBytes;
    late final UploadTask task;
    final metadata = SettableMetadata(
      contentType: contentType,
      customMetadata: {
        ...?customMetadata,
        if (optimizedBytes != null) 'suisakhiImageOptimized': 'true',
      },
    );
    if (uploadBytes != null && uploadBytes.isNotEmpty) {
      task = ref.putData(uploadBytes, metadata);
    } else if (fileIsReadable) {
      task = ref.putFile(file, metadata);
    } else {
      throw StateError('The selected image could not be read.');
    }

    late final TaskSnapshot snapshot;
    try {
      snapshot = await task.timeout(const Duration(minutes: 3));
    } on TimeoutException {
      await task.cancel();
      rethrow;
    }
    if (snapshot.state != TaskState.success || snapshot.bytesTransferred <= 0) {
      throw StateError('The image upload did not complete.');
    }

    if (verifyObjectVisibility) {
      await waitUntilMetadataVisible(snapshot.ref);
    }
  }

  /// Confirms the object exists server-side before asking for a tokenized URL.
  static Future<void> waitUntilMetadataVisible(Reference ref) async {
    for (var attempt = 0; attempt < 24; attempt++) {
      try {
        await ref.getMetadata();
        return;
      } on FirebaseException catch (e) {
        if (e.code == 'permission-denied' || e.code == 'unauthorized') {
          rethrow;
        }
        if (_isObjectNotFound(e) && attempt < 23) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
          continue;
        }
        rethrow;
      }
    }
  }

  static Future<String?> getDownloadUrlWithRetry(Reference ref) async {
    for (var attempt = 0; attempt < 25; attempt++) {
      try {
        return await ref.getDownloadURL();
      } on FirebaseException catch (e) {
        if (e.code == 'permission-denied' || e.code == 'unauthorized') {
          rethrow;
        }
        if (_isObjectNotFound(e) && attempt < 24) {
          await Future<void>.delayed(const Duration(milliseconds: 300));
          continue;
        }
        rethrow;
      }
    }
    return null;
  }

  static String imageFileExt(String path) {
    final p = path.toLowerCase().trim();
    if (p.endsWith('.png')) return 'png';
    if (p.endsWith('.heic')) return 'heic';
    if (p.endsWith('.webp')) return 'webp';
    if (p.endsWith('.jpeg')) return 'jpeg';
    if (p.endsWith('.jpg')) return 'jpg';
    return 'jpg';
  }

  static String imageContentType({String? mimeType, String path = ''}) {
    final m = mimeType?.trim();
    if (m != null &&
        m.isNotEmpty &&
        m.contains('/') &&
        m.toLowerCase().startsWith('image/')) {
      return m;
    }
    switch (imageFileExt(path)) {
      case 'png':
        return 'image/png';
      case 'heic':
        return 'image/heic';
      case 'webp':
        return 'image/webp';
      default:
        return 'image/jpeg';
    }
  }
}
