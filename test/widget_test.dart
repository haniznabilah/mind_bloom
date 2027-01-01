import 'package:flutter_test/flutter_test.dart';
import 'package:mind_bloom/main.dart';

void main() {
  testWidgets('MindBloom splash screen smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const MindBloomApp());
    expect(find.text('MindBloom'), findsOneWidget);
    expect(find.text('Get Started'), findsOneWidget);
  });
}
