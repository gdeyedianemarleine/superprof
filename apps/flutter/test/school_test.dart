import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';
import 'package:minprof/ui.dart';

class _Api extends Api {
  Data? sent;
  String? lastRoute;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    lastRoute = route;
    if (body != null) sent = body;
    final empty = route.endsWith('?period=week');
    return {
      'updated': DateTime.now().toIso8601String(),
      'attendance': {
        'completed': empty ? 0 : 1,
        'cancelled': empty ? 0 : 1,
        'other': 0,
        'absences': empty ? 0 : 1,
        'disputes': empty ? 0 : 1,
        'rows': [
          if (!empty)
            for (final cancelled in [true, false])
              {
                'start': cancelled
                    ? '2026-01-02T09:30:00Z'
                    : '2026-01-01T10:00:00Z',
                'subject': 'Français',
                'state': cancelled ? 'Annulée' : 'Terminée',
                'absence': cancelled,
                'dispute': cancelled,
              },
        ],
      },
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
  testWidgets(
    'P187 · assiduité, signalements cumulés et période vide à 320 px',
    (t) async {
      await t.binding.setSurfaceSize(const Size(320, 710));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final api = _Api();
      await t.pumpWidget(
        MaterialApp(
          theme: theme(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: SchoolPanel(
                api: api,
                parent: true,
                choices: const {'a': 'Élève'},
                subjects: const [],
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Cours terminés · 1'), findsOneWidget);
      expect(find.text('Réservations annulées · 1'), findsOneWidget);
      expect(find.text('Séances avec absence signalée · 1'), findsOneWidget);
      expect(find.text('Séances avec litige signalé · 1'), findsOneWidget);
      final detail = find.text('Détail des séances (2)');
      await t.ensureVisible(detail);
      await t.pumpAndSettle();
      await t.tap(detail);
      await t.pumpAndSettle();
      expect(find.text('Annulée'), findsOneWidget);
      expect(find.text('Absence signalée'), findsOneWidget);
      expect(find.text('Litige signalé'), findsOneWidget);
      expect(find.text('02/01 à 09 h 30 · Français'), findsOneWidget);
      final period = find.byType(DropdownButtonFormField<String>).last;
      await t.ensureVisible(period);
      await t.pumpAndSettle();
      await t.tap(period);
      await t.pumpAndSettle();
      await t.drag(find.byType(ListView).last, const Offset(0, 220));
      await t.pumpAndSettle();
      await t.tap(find.text('Cette semaine').last);
      await t.pumpAndSettle();
      expect(api.lastRoute, 'school/learners/a?period=week');
      expect(find.textContaining('Aucune séance à présenter'), findsOneWidget);
      expect(find.text('Absence signalée'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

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
        expect(find.textContaining('Assiduité'), findsNothing);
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
