import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';
import 'package:minprof/ui.dart';

class _Api extends Api {
  Data? sent;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (body != null) sent = body;
    return {
      'updated': DateTime.now().toIso8601String(),
      'stats': [
        {
          'subject': 'Français',
          'source': 'teacher',
          'average': 12.5,
          'change': -1,
          'decline': true,
        },
      ],
      'grades': [
        {
          'subject': 'Français',
          'source': 'teacher',
          'day': '2026-01-01',
          'kind': 'Séance',
          'score': 12.5,
          'normalized': 12.5,
          'scale': 20,
          'weight': 1,
          'comment': '',
        },
      ],
      'reports': [
        {
          'lesson': 'a',
          'day': '2026-01-01',
          'subject': 'Français',
          'original': {'goal': 'Lecture'},
          'additions': [],
        },
      ],
    };
  }
}

void main() {
  for (final parent in [true, false]) {
    testWidgets('Résultats scolaires parent=$parent', (t) async {
      t.view.physicalSize = const Size(360, 760);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final api = _Api();
      await t.pumpWidget(
        MaterialApp(
          theme: theme(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: SchoolPanel(
                api: api,
                parent: parent,
                choices: const {'a': 'Élève'},
                subjects: const ['Français'],
                initial: null,
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('Baisse'), findsOneWidget);
      expect(find.text('Bilan PDF'), parent ? findsOneWidget : findsNothing);
      if (parent) {
        await t.tap(find.text('Bilan PDF'));
        await t.pumpAndSettle();
        expect(find.text('Télécharger le PDF'), findsOneWidget);
        await t.tap(find.text('Annuler'));
        await t.pumpAndSettle();
        expect(api.sent, isNull);
      }
      if (parent) {
        await t.tap(find.text('Déclarer un résultat'));
        await t.pumpAndSettle();
        await t.tap(find.byType(DropdownButtonFormField<String>).last);
        await t.pumpAndSettle();
        await t.tap(find.text('Français').last);
        await t.pumpAndSettle();
        await t.tap(find.text('Absence sans note'));
        await t.pumpAndSettle();
      } else {
        expect(find.text('Déclarer un résultat'), findsNothing);
        await t.ensureVisible(find.byType(ExpansionTile));
        await t.tap(find.byType(ExpansionTile));
        await t.pumpAndSettle();
        await t.ensureVisible(find.text('Ajouter un complément'));
        await t.tap(find.text('Ajouter un complément'));
        await t.pumpAndSettle();
        await t.enterText(find.byType(TextFormField), 'Lecture');
      }
      await t.ensureVisible(find.text('Enregistrer'));
      await t.tap(find.text('Enregistrer'));
      await t.pumpAndSettle();
      expect(api.sent, isNotNull);
      if (parent) {
        expect(api.sent!['score'], isNull);
        expect(api.sent!['subject'], 'Français');
      } else {
        expect(api.sent!['revision'], 1);
      }
      expect(t.takeException(), isNull);
    });
  }
}
