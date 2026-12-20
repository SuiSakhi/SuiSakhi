import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Uses the Firebase project actually connected to this installation.
String buildVersionLabel(String projectId, String version, String buildNumber) {
  final environment = switch (projectId) {
    'suisakhi-uat-staging' => 'UAT-Staging Build',
    'suisakhi-uat' => 'UAT Build',
    'suisakhitest' || 'suisakhi-dev' => 'DEV Build',
    _ => '',
  };
  final versionText = '$version ($buildNumber)';
  return environment.isEmpty ? versionText : '$environment · $versionText';
}

class BuildVersionLabel extends StatefulWidget {
  const BuildVersionLabel({super.key});

  @override
  State<BuildVersionLabel> createState() => _BuildVersionLabelState();
}

class _BuildVersionLabelState extends State<BuildVersionLabel> {
  late final Future<PackageInfo> _info = PackageInfo.fromPlatform();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<PackageInfo>(
      future: _info,
      builder: (context, snapshot) {
        final info = snapshot.data;
        if (info == null) return const SizedBox.shrink();
        return Text(
          buildVersionLabel(
            Firebase.app().options.projectId,
            info.version,
            info.buildNumber,
          ),
          textAlign: TextAlign.center,
        );
      },
    );
  }
}
