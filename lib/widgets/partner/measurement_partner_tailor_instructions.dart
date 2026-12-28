import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import '../../services/order_lifecycle_service.dart';
import '../orders/order_instruction_media_preview_dialog.dart';

/// Read-only Tailor voice instructions addressed to this assigned Measurement
/// Partner. The callable verifies the current account, profile and order link.
class MeasurementPartnerTailorInstructions extends StatefulWidget {
  const MeasurementPartnerTailorInstructions({
    super.key,
    required this.orderId,
    required this.accountId,
    required this.profileId,
  });

  final String orderId;
  final String accountId;
  final String profileId;

  @override
  State<MeasurementPartnerTailorInstructions> createState() =>
      _MeasurementPartnerTailorInstructionsState();
}

class _MeasurementPartnerTailorInstructionsState
    extends State<MeasurementPartnerTailorInstructions> {
  List<Map<String, dynamic>> _instructions = const [];
  bool _expanded = false;
  bool _loading = false;
  String? _error;
  final Set<String> _opening = <String>{};

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final instructions =
          await OrderLifecycleService.getMeasurementPartnerTailorInstructions(
            orderId: widget.orderId,
            accountId: widget.accountId,
            profileId: widget.profileId,
          );
      if (!mounted) return;
      setState(() => _instructions = instructions);
    } on FirebaseFunctionsException catch (error) {
      if (!mounted) return;
      setState(
        () => _error = 'Could not load Tailor instructions (${error.code}).',
      );
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _error = 'Could not load Tailor instructions. Please retry.',
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _play(String instructionId) async {
    if (_opening.contains(instructionId)) return;
    setState(() => _opening.add(instructionId));
    try {
      final uri =
          await OrderLifecycleService.getMeasurementPartnerTailorInstructionAudioUrl(
            orderId: widget.orderId,
            instructionId: instructionId,
            accountId: widget.accountId,
            profileId: widget.profileId,
          );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) => OrderInstructionMediaPreviewDialog(
          kind: 'audio',
          networkUrl: uri.toString(),
        ),
      );
    } on FirebaseFunctionsException catch (error) {
      if (mounted) {
        _showMessage(
          'The instruction recording could not be loaded (${error.code}).',
        );
      }
    } catch (_) {
      if (mounted) {
        _showMessage('The instruction recording could not be loaded.');
      }
    } finally {
      if (mounted) setState(() => _opening.remove(instructionId));
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  String _createdLabel(Object? value) {
    final date = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    if (date == null) return 'Tailor';
    return 'Tailor · ${MaterialLocalizations.of(context).formatMediumDate(date)} · ${TimeOfDay.fromDateTime(date).format(context)}';
  }

  Widget _content() {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(12),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null) {
      return ListTile(
        dense: true,
        title: Text(_error!),
        trailing: IconButton(
          tooltip: 'Retry',
          onPressed: _load,
          icon: const Icon(Icons.refresh_rounded),
        ),
      );
    }
    if (_instructions.isEmpty) {
      return const Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Text('No voice instructions have been shared yet.'),
      );
    }
    return Column(
      children: _instructions
          .map((instruction) {
            final id = instruction['instructionId']?.toString() ?? '';
            final message = instruction['message']?.toString().trim() ?? '';
            final hasAudio = instruction['hasAudio'] == true;
            final opening = _opening.contains(id);
            return ListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              title: Text(_createdLabel(instruction['createdAt'])),
              subtitle: message.isEmpty ? null : Text(message),
              trailing: hasAudio
                  ? IconButton(
                      tooltip: 'Play Tailor voice instruction',
                      onPressed: opening ? null : () => _play(id),
                      icon: opening
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.play_circle_outline_rounded),
                    )
                  : null,
            );
          })
          .toList(growable: false),
    );
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
    tilePadding: EdgeInsets.zero,
    childrenPadding: const EdgeInsets.only(bottom: 4),
    title: const Text('Tailor voice instructions'),
    subtitle: const Text('Instructions shared for this measurement task'),
    onExpansionChanged: (expanded) {
      setState(() => _expanded = expanded);
      if (expanded && _instructions.isEmpty && _error == null) _load();
    },
    children: _expanded
        ? [
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  onPressed: _loading ? null : _load,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Refresh'),
                ),
              ],
            ),
            _content(),
          ]
        : const [],
  );
}
