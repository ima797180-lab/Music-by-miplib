import 'package:flutter_test/flutter_test.dart';
import 'package:my_wave/main.dart';

void main() {
  testWidgets('My Wave opens the search page', (tester) async {
    await tester.pumpWidget(const MyWaveApp());
    expect(find.text('MY WAVE'), findsOneWidget);
    expect(find.text('Твоя музыка.'), findsOneWidget);
    expect(find.text('Поиск'), findsOneWidget);
  });
}
