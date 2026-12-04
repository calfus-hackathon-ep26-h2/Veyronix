/// Headless run of the end-to-end flow in `integration_test/flows.dart`.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import '../integration_test/flows.dart';

void main() {
  testWidgets('end to end: phone sign-in, new contract room, call it',
      (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await signInAndCreateRoom(tester);
  });
}
