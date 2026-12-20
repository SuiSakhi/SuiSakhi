import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

class PickupPhotoAttachmentButton extends StatefulWidget {
  const PickupPhotoAttachmentButton({
    super.key,
    required this.storagePath,
    this.label = 'View pickup photo',
  });

  final String storagePath;
  final String label;

  @override
  State<PickupPhotoAttachmentButton> createState() =>
      _PickupPhotoAttachmentButtonState();
}

class _PickupPhotoAttachmentButtonState
    extends State<PickupPhotoAttachmentButton> {
  bool _loading = false;

  Future<void> _showPhoto() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final result = await FirebaseFunctions.instance
          .httpsCallable('getTailoringOrderPhotoPreview')
          .call<dynamic>({'storagePath': widget.storagePath});
      final data = result.data;
      if (data is! Map || data['base64'] is! String) {
        throw const FormatException('Invalid photo preview.');
      }
      final Uint8List bytes = base64Decode(data['base64'] as String);
      if (bytes.isEmpty) throw const FormatException('Empty photo preview.');
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => Dialog(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: InteractiveViewer(
                    child: Image.memory(
                      bytes,
                      fit: BoxFit.contain,
                      errorBuilder: (context, error, stackTrace) =>
                          const Padding(
                            padding: EdgeInsets.all(24),
                            child: Text('Could not display this photo.'),
                          ),
                    ),
                  ),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Close'),
              ),
            ],
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      final message =
          error is FirebaseFunctionsException &&
              error.code == 'permission-denied'
          ? 'You do not have access to this order photo.'
          : error is FirebaseFunctionsException && error.code == 'not-found'
          ? 'The saved photo could not be found.'
          : 'Could not open this order photo. Please try again.';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: _loading ? null : _showPhoto,
    icon: _loading
        ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : const Icon(Icons.photo_camera_back_outlined),
    label: Text(widget.label),
  );
}
