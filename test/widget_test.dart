import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:my_wave/main.dart';

void main() {
  testWidgets('My Wave opens the search page', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MyWaveApp());
    await tester.pump();
    expect(find.text('MY WAVE'), findsOneWidget);
    expect(find.text('Твоя музыка.'), findsOneWidget);
    expect(find.text('Поиск'), findsOneWidget);
  });
}
