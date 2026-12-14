import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:minprof/main.dart' as app;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Cocody', (tester) async {
    app.main();
    for (int i = 0; i < 20 && find.text('Awa K.').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(find.text('Awa K.'), findsOneWidget);
    await tester.tap(find.text('Voir le profil').first);
    await tester.pumpAndSettle();
    expect(find.text('Consulter le devis'), findsOneWidget);
  });
}
