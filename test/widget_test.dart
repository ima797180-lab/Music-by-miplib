import 'package:flutter_test/flutter_test.dart';
import 'package:my_wave/main.dart';

void main() {
  testWidgets('My Wave opens on the search screen', (tester) async {
    await tester.pumpWidget(const MyWave());
    expect(find.text('MY WAVE'), findsOneWidget);
    expect(find.text('Трек или исполнитель'), findsOneWidget);
  });
}
