import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../services/order_lifecycle_service.dart';
import 'order_instruction_media_preview_dialog.dart';

/// Opens customer-recorded tailoring instructions through Firebase Storage.
class OrderInstructionMediaLinks extends StatefulWidget {
  const OrderInstructionMediaLinks({
    super.key,
    required this.media,
    this.accountId,
    this.profileId,
    this.resolveStoragePath,
  });

  final List<Map<String, dynamic>> media;
  final String? accountId;
  final String? profileId;
  final Future<String> Function(Map<String, dynamic>)? resolveStoragePath;

  @override
  State<OrderInstructionMediaLinks> createState() =>
      _OrderInstructionMediaLinksState();
}

class _OrderInstructionMediaLinksState
    extends State<OrderInstructionMediaLinks> {
  final Set<String> _opening = {};

  Future<void> _open(Map<String, dynamic> item) async {
    final storagePath = item['storagePath']?.toString().trim() ?? '';
    if (storagePath.isEmpty || _opening.contains(storagePath)) return;
    setState(() => _opening.add(storagePath));
    try {
      var authorizedPath = storagePath;
      if (widget.resolveStoragePath != null) {
        authorizedPath = await widget.resolveStoragePath!(item);
      } else {
        final parts = storagePath.split('/');
        if (parts.length == 5 &&
            parts[0] == 'order_instruction_media' &&
            parts[2] == 'orders') {
          authorizedPath =
              await OrderLifecycleService.authorizeTailoringInstructionPlayback(
                orderId: parts[3],
                storagePath: authorizedPath,
                accountId: widget.accountId,
                profileId: widget.profileId,
              );
        }
      }
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) => OrderInstructionMediaPreviewDialog(
          kind: item['kind']?.toString() ?? '',
          storagePath: authorizedPath,
        ),
      );
    } catch (error) {
      debugPrint('Order instruction media dialog failed: ${error.runtimeType}');
      if (mounted) {
        final code = error is FirebaseFunctionsException
            ? error.code
            : 'authorization';
        _message('Could not open this instruction recording. Code: $code');
      }
    } finally {
      if (mounted) setState(() => _opening.remove(storagePath));
    }
  }

  void _message(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    if (widget.media.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: widget.media
            .map((item) {
              final kind = item['kind']?.toString() ?? '';
              final path = item['storagePath']?.toString() ?? '';
              if (!['audio', 'video'].contains(kind) || path.isEmpty) {
                return const SizedBox.shrink();
              }
              final opening = _opening.contains(path);
              return OutlinedButton.icon(
                onPressed: opening ? null : () => _open(item),
                icon: opening
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        kind == 'audio'
                            ? Icons.play_circle_outline_rounded
                            : Icons.videocam_outlined,
                      ),
                label: Text(
                  kind == 'audio' ? 'Open voice note' : 'Open video note',
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.primary,
                ),
              );
            })
            .toList(growable: false),
      ),
    );
  }
}
