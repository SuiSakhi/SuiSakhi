import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:record/record.dart';

import '../../services/order_lifecycle_service.dart';
import 'order_instruction_media_preview_dialog.dart';

Future<void> _deleteInstructionAudio(String path) async {
  try {
    await File(path).delete();
  } catch (_) {}
}

/// Order-scoped text and voice updates. The server owns writes, revisions,
/// read receipts and the pre-stitching cutoff.
class TailoringInstructionThread extends StatefulWidget {
  const TailoringInstructionThread({
    super.key,
    required this.orderId,
    required this.orderStatus,
    required this.customerView,
    this.accountId,
    this.profileId,
  });

  final String orderId;
  final String orderStatus;
  final bool customerView;
  final String? accountId;
  final String? profileId;

  @override
  State<TailoringInstructionThread> createState() =>
      _TailoringInstructionThreadState();
}

class _TailoringInstructionThreadState
    extends State<TailoringInstructionThread> {
  static const _lockedStatuses = {
    'cancelled',
    'inStitching',
    'qcPending',
    'qcPassed',
    'readyForPickup',
    'outForDelivery',
    'delivered',
  };

  final _messageController = TextEditingController();
  final _recorder = AudioRecorder();
  Timer? _recordingTimer;
  String? _audioPath;
  bool _recording = false;
  bool _sending = false;
  bool _threadExpanded = false;
  int _recordingSeconds = 0;
  final Set<String> _readReceiptAttempts = <String>{};

  bool get _locked => _lockedStatuses.contains(widget.orderStatus);

  @override
  void dispose() {
    _recordingTimer?.cancel();
    if (_recording) unawaited(_recorder.stop());
    _recorder.dispose();
    _messageController.dispose();
    super.dispose();
  }

  String _requestId() {
    final random = Random.secure();
    return List.generate(
      40,
      (_) => random.nextInt(16).toRadixString(16),
    ).join();
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _startRecording() async {
    try {
      if (!await _recorder.hasPermission()) {
        _showMessage('Allow microphone access to record a voice note.');
        return;
      }
      final path =
          '${Directory.systemTemp.path}/suisakhi_update_${DateTime.now().microsecondsSinceEpoch}.m4a';
      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          sampleRate: 16000,
          numChannels: 1,
          bitRate: 64000,
        ),
        path: path,
      );
      if (!mounted) return;
      setState(() {
        _recording = true;
        _recordingSeconds = 0;
        _audioPath = null;
      });
      _recordingTimer?.cancel();
      _recordingTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || !_recording) return;
        setState(() => _recordingSeconds++);
        if (_recordingSeconds >= 60) unawaited(_stopRecording());
      });
    } catch (_) {
      _showMessage('Could not start voice recording.');
    }
  }

  Future<void> _stopRecording() async {
    if (!_recording) return;
    _recordingTimer?.cancel();
    _recordingTimer = null;
    try {
      final path = await _recorder.stop();
      if (!mounted) return;
      setState(() {
        _recording = false;
        _audioPath = path?.isNotEmpty == true ? path : null;
      });
      if (_audioPath == null) {
        _showMessage('The voice note could not be saved.');
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _recording = false);
      _showMessage('The voice note could not be saved.');
    }
  }

  Future<void> _send() async {
    if (_recording || _sending) return;
    final note = _messageController.text.trim();
    final path = _audioPath;
    if (note.isEmpty && path == null) {
      _showMessage('Add a text note or record a voice note first.');
      return;
    }
    setState(() => _sending = true);
    try {
      List<int>? bytes;
      if (path != null) {
        bytes = await File(path).readAsBytes();
        if (bytes.isEmpty || bytes.length > 2 * 1024 * 1024) {
          throw StateError('Voice notes must be no larger than 2 MB.');
        }
      }
      await OrderLifecycleService.saveTailoringOrderInstruction(
        orderId: widget.orderId,
        requestId: _requestId(),
        accountId: widget.accountId,
        profileId: widget.profileId,
        note: note,
        audioBytes: bytes == null ? null : Uint8List.fromList(bytes),
        audioDurationSeconds: path == null ? null : _recordingSeconds,
      );
      if (path != null) await _deleteInstructionAudio(path);
      if (!mounted) return;
      setState(() {
        _messageController.clear();
        _audioPath = null;
        _recordingSeconds = 0;
      });
      _showMessage(
        widget.customerView
            ? 'Your note was sent to the Tailor.'
            : 'Your note was shared with the Customer.',
      );
    } on FirebaseFunctionsException catch (error) {
      _showMessage(error.message ?? 'Could not send this order note.');
    } catch (error) {
      _showMessage(
        error is StateError
            ? error.message.toString()
            : 'Could not send this order note.',
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _scheduleReadReceipts(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> documents,
  ) {
    if (!_threadExpanded) return;
    final ownRole = widget.customerView ? 'customer' : 'tailor';
    final unread = documents.where((document) {
      final data = document.data();
      return data['authorRole']?.toString() != ownRole &&
          data['seenAt'] == null &&
          _readReceiptAttempts.add(document.id);
    }).toList(growable: false);
    if (unread.isEmpty) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_threadExpanded) {
        for (final document in unread) {
          _readReceiptAttempts.remove(document.id);
        }
        return;
      }
      for (final document in unread) {
        unawaited(_markInstructionSeen(document.id));
      }
    });
  }

  Future<void> _markInstructionSeen(String updateId) async {
    try {
      await OrderLifecycleService.markTailoringOrderInstructionSeen(
        orderId: widget.orderId,
        updateId: updateId,
        accountId: widget.accountId,
        profileId: widget.profileId,
      );
    } catch (error) {
      _readReceiptAttempts.remove(updateId);
      debugPrint('Could not mark tailoring message as seen: $error');
    }
  }

  Future<void> _playAudio(String updateId) async {
    try {
      final uri = await OrderLifecycleService.getTailoringInstructionAudioUrl(
        orderId: widget.orderId,
        updateId: updateId,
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
      _showMessage(error.message ?? 'Could not open the voice note.');
    } catch (_) {
      _showMessage('Could not open the voice note.');
    }
  }

  String _createdLabel(Object? raw) {
    final date = raw is Timestamp ? raw.toDate().toLocal() : null;
    if (date == null) return 'Just now';
    final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
    final minute = date.minute.toString().padLeft(2, '0');
    final period = date.hour < 12 ? 'AM' : 'PM';
    return '${date.day}/${date.month}/${date.year} · $hour:$minute $period';
  }

  Widget _messageTile(
    BuildContext context,
    QueryDocumentSnapshot<Map<String, dynamic>> document,
  ) {
    final data = document.data();
    final authorRole = data['authorRole']?.toString() ?? '';
    final authorLabel = authorRole == 'customer' ? 'Customer' : 'Tailor';
    final message = data['message']?.toString().trim() ?? '';
    final hasAudio = data['audioStoragePath']?.toString().isNotEmpty == true;
    final ownRole = widget.customerView ? 'customer' : 'tailor';
    final isOwnMessage = authorRole == ownRole;
    final isSeen =
        data['seenAt'] != null ||
        (authorRole == 'customer' &&
            data['acknowledgementStatus'] == 'acknowledged');
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: authorRole == 'customer'
            ? const Color(0xFFFFF3F8)
            : const Color(0xFFF3FAF5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFEADCE2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '$authorLabel · ${_createdLabel(data['createdAt'])}',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ),
              if (isOwnMessage)
                Tooltip(
                  message: isSeen ? 'Seen' : 'Sent',
                  child: Icon(
                    isSeen ? Icons.done_all_rounded : Icons.check_rounded,
                    size: 17,
                    color: isSeen
                        ? const Color(0xFF2878D0)
                        : Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              if (isOwnMessage) const SizedBox(width: 4),
              Text('v${data['revision'] ?? '?'}'),
            ],
          ),
          if (message.isNotEmpty) ...[const SizedBox(height: 5), Text(message)],
          if (hasAudio)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => _playAudio(document.id),
                icon: const Icon(Icons.play_circle_outline_rounded),
                label: const Text('Play voice note'),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final updates = FirebaseFirestore.instance
        .collection('orders')
        .doc(widget.orderId)
        .collection('instruction_updates')
        .orderBy('revision')
        .limit(50)
        .snapshots();
    final title = widget.customerView
        ? 'Notes & change requests for Tailor'
        : 'Customer notes & change requests';
    return Container(
      margin: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFEADCE2)),
      ),
      child: ExpansionTile(
        title: Text(title),
        subtitle: Text(
          widget.customerView
              ? 'Send or review notes until stitching begins'
              : 'Review Customer notes and change requests',
        ),
        onExpansionChanged: (expanded) {
          if (mounted) setState(() => _threadExpanded = expanded);
        },
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        tilePadding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: updates,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text(
                        'Order notes could not be loaded. Pull to refresh.',
                      ),
                    );
                  }
                  final documents = snapshot.data?.docs ?? const [];
                  if (documents.isNotEmpty) {
                    _scheduleReadReceipts(documents);
                  }
                  if (documents.isEmpty && !snapshot.hasData) {
                    return const Padding(
                      padding: EdgeInsets.all(10),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  if (documents.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Text('No messages yet.'),
                    );
                  }
                  return Column(
                    children: documents
                        .map((item) => _messageTile(context, item))
                        .toList(),
                  );
                },
              ),
              if (_locked)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Notes are closed because stitching has started.',
                  ),
                )
              else ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _messageController,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: 1600,
                  decoration: const InputDecoration(
                    labelText: 'Write an optional note',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _sending
                          ? null
                          : _recording
                          ? _stopRecording
                          : _startRecording,
                      icon: Icon(
                        _recording ? Icons.stop_circle : Icons.mic_none,
                      ),
                      label: Text(
                        _recording
                            ? 'Stop · ${_recordingSeconds}s'
                            : _audioPath == null
                            ? 'Record voice note'
                            : 'Voice note ready',
                      ),
                    ),
                    if (_audioPath != null)
                      IconButton(
                        tooltip: 'Remove voice note',
                        onPressed: _sending
                            ? null
                            : () {
                                final path = _audioPath;
                                setState(() => _audioPath = null);
                                if (path != null) {
                                  unawaited(_deleteInstructionAudio(path));
                                }
                              },
                        icon: const Icon(Icons.close_rounded),
                      ),
                    FilledButton.icon(
                      onPressed: _sending || _recording ? null : _send,
                      icon: _sending
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.send_rounded),
                      label: Text(
                        widget.customerView
                            ? 'Send to Tailor'
                            : 'Send to Customer',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  widget.customerView
                      ? 'Customer changes stay open until stitching begins and need Tailor acknowledgement.'
                      : 'Voice and text notes are optional and remain part of this order history.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
