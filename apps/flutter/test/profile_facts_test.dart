import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';
import 'package:minprof/features/discovery/feed.dart';
import 'package:minprof/network.dart';
import 'tutor_profiles_test.dart' show offer;

void main() {
  testWidgets(
    'Diplôme et expérience sur les profils compatibles publiés uniquement',
    (t) async {
      await t.binding.setSurfaceSize(const Size(320, 1300));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final feed = Feed(Api())..id = 's';
      addTearDown(feed.dispose);
      feed.receive({
        'id': 's',
        'version': 1,
        'items': [
          {
            ...offer(1),
            'qualifications': <String, dynamic>{
              'degreeListed': true,
              'years': 0,
              'degree': 'Secret',
            },
          },
          {
            ...offer(2),
            'qualifications': <String, dynamic>{
              'degreeListed': false,
              'years': 3,
            },
          },
          offer(3),
        ],
      });
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TutorProfiles(
              feed: feed,
              subjects: const ['Maths'],
              grade: '3e',
              area: 'Cocody',
              duration: 90,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('Secret'), findsNothing);
      await t.tap(find.text('Diplôme renseigné'));
      await t.pumpAndSettle();
      expect(find.text('Profil 1'), findsOneWidget);
      expect(find.text('Profil 2'), findsNothing);
      expect(find.text('Profil 3'), findsNothing);
      await t.tap(find.text('Expérience ≥ 3 ans'));
      await t.pumpAndSettle();
      expect(find.textContaining('Aucun profil'), findsOneWidget);
      await t.tap(find.text('Diplôme renseigné'));
      await t.pumpAndSettle();
      expect(find.text('Profil 2'), findsOneWidget);
      expect(find.text('Profil 1'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('Aucun taux inventé en cas de seuil insuffisant', (t) async {
    for (final rates in [
      null,
      <String, dynamic>{'punctuality': 0, 'response': 83},
      <String, dynamic>{'punctuality': -1, 'response': 'Secret'},
    ]) {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: TutorActivity(rates: rates)),
        ),
      );
      await t.pumpAndSettle();
      if (rates?['response'] == 83) {
        expect(find.text('Ponctualité · 0 %'), findsOneWidget);
        expect(find.text('Taux de réponse · 83 %'), findsOneWidget);
      } else {
        expect(find.textContaining('Données insuffisantes'), findsNWidgets(2));
        expect(find.textContaining('%'), findsNothing);
      }
      expect(find.textContaining('Secret'), findsNothing);
    }
  });
}
