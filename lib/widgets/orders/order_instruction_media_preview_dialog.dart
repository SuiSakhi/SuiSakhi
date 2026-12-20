import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../common/build_version_label.dart';

/// In-app playback for a pending local recording or an already-uploaded draft.
class OrderInstructionMediaPreviewDialog extends StatefulWidget {
  const OrderInstructionMediaPreviewDialog({
    super.key,
    required this.kind,
    this.localFilePath,
    this.storagePath,
    this.networkUrl,
  }) : assert(
         localFilePath != null || storagePath != null || networkUrl != null,
       );

  final String kind;
  final String? localFilePath;
  final String? storagePath;
  final String? networkUrl;

  @override
  State<OrderInstructionMediaPreviewDialog> createState() =>
      _OrderInstructionMediaPreviewDialogState();
}

class _OrderInstructionMediaPreviewDialogState
    extends State<OrderInstructionMediaPreviewDialog> {
  VideoPlayerController? _controller;
  Directory? _temporaryDirectory;
  Object? _error;
  String? _failureStage;
  bool _loading = true;
  bool _isPlaying = false;

  bool get _isVideo => widget.kind == 'video';

  @override
  void initState() {
    super.initState();
    _initializePlayback();
  }

  Future<void> _initializePlayback() async {
    var stage = 'resolve_storage_url';
    try {
      late final VideoPlayerController controller;
      final localPath = widget.localFilePath?.trim() ?? '';
      final directUrl = widget.networkUrl?.trim() ?? '';
      if (localPath.isNotEmpty) {
        controller = VideoPlayerController.file(File(localPath));
      } else if (directUrl.isNotEmpty) {
        controller = VideoPlayerController.networkUrl(Uri.parse(directUrl));
      } else {
        final storagePath = widget.storagePath?.trim() ?? '';
        if (storagePath.isEmpty) {
          throw StateError('Recording location is missing.');
        }
        stage = 'download_authenticated_recording';
        final bytes = await FirebaseStorage.instance
            .ref(storagePath)
            .getData(_isVideo ? 30 * 1024 * 1024 : 15 * 1024 * 1024)
            .timeout(const Duration(seconds: 60));
        if (bytes == null || bytes.isEmpty) {
          throw StateError('The recording is empty.');
        }
        final directory = await Directory.systemTemp.createTemp(
          'suisakhi-note-',
        );
        if (!mounted) {
          await directory.delete(recursive: true);
          return;
        }
        _temporaryDirectory = directory;
        final rawExtension = storagePath.split('.').last.toLowerCase();
        final extension =
            const {
              'm4a',
              'mp4',
              'mov',
              'aac',
              'mp3',
              'wav',
            }.contains(rawExtension)
            ? rawExtension
            : (_isVideo ? 'mp4' : 'm4a');
        final file = File('${directory.path}/recording.$extension');
        await file.writeAsBytes(bytes, flush: true);
        if (!mounted) return;
        controller = VideoPlayerController.file(file);
      }

      _controller = controller;
      controller.addListener(_onPlaybackChanged);
      stage = 'initialize_player';
      await controller.initialize();
      if (!mounted) return;
      setState(() => _loading = false);
    } catch (error) {
      if (error is FirebaseException) {
        debugPrint(
          'Order instruction ${widget.kind} playback failed at $stage: '
          '${error.plugin}/${error.code}',
        );
      } else {
        debugPrint(
          'Order instruction ${widget.kind} playback failed at $stage: '
          '${error.runtimeType}',
        );
      }
      if (!mounted) return;
      setState(() {
        _error = error;
        _failureStage = stage;
        _loading = false;
      });
    }
  }

  void _onPlaybackChanged() {
    final playing = _controller?.value.isPlaying ?? false;
    if (playing == _isPlaying || !mounted) return;
    setState(() => _isPlaying = playing);
  }

  Future<void> _togglePlayback() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (controller.value.isPlaying) {
      await controller.pause();
    } else {
      if (controller.value.position >= controller.value.duration) {
        await controller.seekTo(Duration.zero);
      }
      await controller.play();
    }
  }

  @override
  void dispose() {
    _controller?.removeListener(_onPlaybackChanged);
    final controller = _controller;
    final directory = _temporaryDirectory;
    unawaited(() async {
      if (controller != null) await controller.dispose();
      if (directory != null && await directory.exists()) {
        await directory.delete(recursive: true).catchError((_) => directory);
      }
    }());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final screen = MediaQuery.sizeOf(context);
    final previewWidth = (screen.width * .78).clamp(220.0, 440.0).toDouble();
    final maxVideoHeight = screen.height * .42;
    return AlertDialog(
      title: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_isVideo ? 'Preview video note' : 'Listen to voice note'),
          const SizedBox(height: 4),
          DefaultTextStyle(
            style: Theme.of(context).textTheme.labelSmall ?? const TextStyle(),
            child: const BuildVersionLabel(),
          ),
        ],
      ),
      content: SizedBox(
        width: previewWidth,
        child: _loading
            ? const SizedBox(
                height: 140,
                child: Center(child: CircularProgressIndicator()),
              )
            : _error != null || controller == null
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'This recording could not be opened. Please try again.',
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Code: ${_failureStage ?? 'unknown'}/'
                    '${_error is FirebaseException ? (_error as FirebaseException).code : 'player'}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_isVideo)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Builder(
                        builder: (context) {
                          final aspectRatio = controller.value.aspectRatio > 0
                              ? controller.value.aspectRatio
                              : 16 / 9;
                          final width = math.min(
                            previewWidth,
                            maxVideoHeight * aspectRatio,
                          );
                          return SizedBox(
                            width: width,
                            height: width / aspectRatio,
                            child: VideoPlayer(controller),
                          );
                        },
                      ),
                    )
                  else
                    const SizedBox(
                      height: 136,
                      child: Center(
                        child: Icon(Icons.graphic_eq_rounded, size: 64),
                      ),
                    ),
                  VideoProgressIndicator(
                    controller,
                    allowScrubbing: true,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  IconButton.filledTonal(
                    onPressed: _togglePlayback,
                    icon: Icon(
                      _isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                    ),
                    tooltip: _isPlaying ? 'Pause' : 'Play',
                  ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
