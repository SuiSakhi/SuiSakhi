import 'package:flutter/material.dart';

import '../../services/garment_care_service.dart';
import 'order_instruction_media_links.dart';

class CareVoiceNoteLink extends StatelessWidget {
  const CareVoiceNoteLink({
    super.key,
    required this.jobId,
    required this.storagePath,
    this.accountId,
    this.profileId,
  });

  final String jobId;
  final String storagePath;
  final String? accountId;
  final String? profileId;

  @override
  Widget build(BuildContext context) {
    if (jobId.isEmpty || storagePath.isEmpty) return const SizedBox.shrink();
    return OrderInstructionMediaLinks(
      media: [
        {'kind': 'audio', 'storagePath': storagePath},
      ],
      resolveStoragePath: (_) async {
        final authorizedPath =
            await GarmentCareService.authorizeCareVoicePlayback(
              jobId: jobId,
              accountId: accountId,
              profileId: profileId,
            );
        if (authorizedPath != storagePath) {
          throw StateError('The care voice note changed. Refresh the job.');
        }
        return authorizedPath;
      },
    );
  }
}
