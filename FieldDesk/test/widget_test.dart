import 'package:fielddesk/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows the hold-on screen', (tester) async {
    await tester.pumpWidget(const FieldDeskApp());
    expect(find.text('Hold on.'), findsOneWidget);
    expect(find.byType(BracketMark), findsOneWidget);
  });
}
