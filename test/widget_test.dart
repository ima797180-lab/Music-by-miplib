import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:my_wave/main.dart';

void main() {
  testWidgets('My Wave opens the redesigned glass discovery page', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MyWave());
    await tester.pump();
    expect(find.text('my wave'), findsOneWidget);
    expect(find.text('LISTEN NOW'), findsOneWidget);
    expect(find.text('Поиск'), findsOneWidget);
    expect(find.text('MOODS'), findsOneWidget);
  });
}
