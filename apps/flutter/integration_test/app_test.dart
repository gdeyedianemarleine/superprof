import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:minprof/main.dart' as app;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Accueil sans session et accès au formulaire sans envoyer de SMS',
    (tester) async {
      app.main();
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      expect(find.text('Démo locale'), findsNothing);
      expect(find.text('Donner des cours'), findsOneWidget);
      final start = find.text('Trouver un répétiteur');
      await tester.ensureVisible(start);
      await tester.tap(start);
      await tester.pumpAndSettle();
      expect(find.text('Demander un code'), findsOneWidget);
      final phone = tester.widget<TextField>(find.byType(TextField));
      expect(phone.controller?.text, isEmpty);
      expect(phone.keyboardType, TextInputType.phone);
    },
  );
}
