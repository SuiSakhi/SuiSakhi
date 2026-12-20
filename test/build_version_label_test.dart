import 'package:flutter_test/flutter_test.dart';
import 'package:suisakhi/widgets/common/build_version_label.dart';

void main() {
  test('labels UAT and development using the connected project', () {
    expect(
      buildVersionLabel('suisakhi-uat', '1.0.0', '2'),
      'UAT Build · 1.0.0 (2)',
    );
    expect(
      buildVersionLabel('suisakhitest', '1.0.0', '3'),
      'DEV Build · 1.0.0 (3)',
    );
    expect(buildVersionLabel('suisakhi-prod', '1.0.0', '4'), '1.0.0 (4)');
  });
}
