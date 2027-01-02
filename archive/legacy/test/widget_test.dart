import 'package:flutter_test/flutter_test.dart';

import 'package:flatmates/main.dart';
import 'package:flatmates/screens/dev_routes_screen.dart';

void main() {
  testWidgets('App starts', (WidgetTester tester) async {
    await tester.pumpWidget(const FlatmatesApp());
    await tester.pumpAndSettle();
    expect(find.byType(DevRoutesScreen), findsOneWidget);
  });
}
