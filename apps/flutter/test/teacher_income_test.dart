import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';
import 'package:minprof/ui.dart';

void main() {
  for (final width in [360, 768, 1440]) {
    testWidgets('Outils et simulation répétiteur à $width px', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width.toDouble(), 850);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      final app = AppState()
        ..me = {'role': 'teacher', 'approved': true}
        ..offers = <Data>[
          {
            'active': true,
            'subject__title': 'Calcul',
            'grade': 'CM2',
            'area': 'Cocody',
            'hourly': 1501,
            'travel': 500,
            'durations': [60, 90],
            'radius': 2000,
          },
        ];
      await t.pumpWidget(
        MaterialApp(
          theme: theme(),
          home: Scaffold(body: app.teacherHome()),
        ),
      );
      Future<void> tap(String label) async {
        final target = find.text(label).last;
        await t.ensureVisible(target);
        await t.pumpAndSettle();
        await t.tap(target);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      }

      await tap('Outils');
      for (final name in [
        'Résultats scolaires',
        'Bibliothèque pédagogique',
        'Ressources',
        'Emploi et formation',
      ]) {
        await t.scrollUntilVisible(
          find.text(name),
          120,
          scrollable: find.byType(Scrollable).last,
        );
        expect(find.text(name), findsOneWidget);
      }
      await tap('Revenus');
      if (find.text("Simuler mes revenus").evaluate().isEmpty) {
        await t.drag(find.byType(ListView).last, const Offset(0, -410));
        await t.pumpAndSettle();
      }
      await tap('Simuler mes revenus');
      expect(find.text('2 001 F'), findsOneWidget);
      await tap('60 min');
      await tap('90 min');
      final amount = find.widgetWithText(TextFormField, 'Nombre de séances');
      await t.enterText(amount, '0');
      await t.pumpAndSettle();
      expect(find.text('Revenu brut estimé'), findsNothing);
      await t.enterText(amount, '3');
      await t.pumpAndSettle();
      expect(find.text('8 256 F'), findsOneWidget);
      expect(find.text('Revenu net estimé'), findsNothing);
      await tap('Estimer le net après trajet');
      expect(find.text('Séances retenues · 3'), findsOneWidget);
      expect(find.text('Net avant frais personnels'), findsNothing);
      await t.enterText(find.byKey(const Key('rateEstimate')), '10');
      await t.enterText(find.byKey(const Key('tripCost')), '500');
      await t.pumpAndSettle();
      expect(find.text('6 081 F CFA'), findsOneWidget);
      await tap('Fermer');
      expect(find.text('8 256 F'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
