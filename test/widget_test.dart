import 'package:flutter_test/flutter_test.dart';
import 'package:smartfish/main.dart';

void main() {
  testWidgets('SmartFish app launches', (WidgetTester tester) async {
    await tester.pumpWidget(const SmartFishApp());
    expect(find.text('7outnet'), findsOneWidget);
  });
}
