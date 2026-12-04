/// End to end on a device or emulator: see [signInAndCreateRoom].
///
/// Run: `flutter test integration_test -d <device>`. The same flow runs
/// headless in `test/app_flow_test.dart` as part of `flutter test`.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'flows.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('sign in by phone, create a room from a contract, call it',
      signInAndCreateRoom);
}
