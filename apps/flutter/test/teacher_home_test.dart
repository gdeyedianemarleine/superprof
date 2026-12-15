import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';
import 'package:minprof/ui.dart';

Data lesson(String ref, String subject, {bool blocked = false}) => {
  'id': ref + subject,
  'learner_ref': ref,
  'nickname': 'Même prénom',
  'grade': 'CM2',
  'state': 'Terminée',
  'start': DateTime.now().toUtc().toIso8601String(),
  'subject': subject,
  'blocked': blocked,
  'price': {'duration': 60, 'total': 1500},
};

void main() {
  for (final width in [320.0, 1150.0]) {
    testWidgets('Pilotage répétiteur · ${width.toInt()} px', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 1200);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      final app = AppState()
        ..me = {'role': 'teacher', 'approved': true}
        ..offers = [
          <String, dynamic>{
            'active': true,
            'grade': 'CM2',
            'subject__title': 'Calcul',
            'area': 'Plateau',
            'radius': 2000,
            'hourly': 1500,
            'travel': 0,
            'durations': [60],
          },
        ]
        ..bookings = [
          lesson('1', 'Calcul'),
          lesson('1', 'Lecture'),
          lesson('2', 'Calcul'),
          lesson('3', 'Masqué', blocked: true),
        ];
      await t.pumpWidget(
        MaterialApp(
          theme: theme(),
          home: Scaffold(body: app.teacherHome()),
        ),
      );
      Future<void> select(String name) async {
        await t.tap(find.text(name));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      }

      await select('Élèves');
      expect(find.textContaining('Même prénom'), findsNWidgets(2));
      expect(find.textContaining('Masqué'), findsNothing);
      await t.enterText(find.byType(TextFormField), 'lecture');
      await t.pumpAndSettle();
      expect(find.textContaining('Même prénom'), findsOneWidget);
      await select('Planning');
      await t.tap(find.byTooltip('Semaine suivante'));
      await t.pumpAndSettle();
      expect(find.textContaining('Aucun cours confirmé'), findsOneWidget);
      await select('Offres');
      expect(find.text('Suspendre'), findsOneWidget);
      await select('Revenus');
      expect(find.text('4 500 F'), findsOneWidget);
      expect(find.textContaining('Masqué'), findsNothing);
    });
  }
}
