import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:minprof/main.dart' as app;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Cocody · recherche, choix volontaire et devis nominatif', (
    tester,
  ) async {
    app.main();
    Future<void> waitFor(String label) async {
      for (int i = 0; i < 40 && find.text(label).evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(find.text(label), findsWidgets);
      await tester.pumpAndSettle();
    }

    Future<void> tap(String label) async {
      await waitFor(label);
      final target = find.text(label).first;
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await waitFor('Awa K.');
    await tap('Voir le profil');
    await tap('Consulter le devis');
    await waitFor('Objectif de la séance');
    const objective = 'Distinguer masse et poids';
    await tester.tap(find.byType(TextField).last);
    await tester.pumpAndSettle();
    if (const bool.fromEnvironment('BOOK_TEST')) {
      debugPrint('MINPROF_INPUT_READY');
      for (int i = 0; i < 40; i++) {
        if (tester
                .widget<TextField>(find.byType(TextField).last)
                .controller
                ?.text ==
            objective)
          break;
        await tester.pump(const Duration(milliseconds: 250));
      }
    } else {
      await tap('À préciser avec le répétiteur');
      await waitFor('Votre devis');
      return;
    }
    await tester.pumpAndSettle();
    await tap('Utiliser cet objectif');
    await waitFor('Votre devis');
    expect(find.text(objective), findsOneWidget);
    expect(find.textContaining('Total · 5 000 F'), findsOneWidget);
    if (const bool.fromEnvironment('BOOK_TEST')) {
      await tap('Envoyer la demande');
      await waitFor('Mes séances');
      await waitFor('En attente');
      expect(find.text(objective), findsWidgets);
    }
  });
}
