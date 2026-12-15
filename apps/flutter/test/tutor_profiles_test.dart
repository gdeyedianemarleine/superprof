import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';
import 'package:minprof/features/discovery/feed.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    expect(method, 'DELETE');
  }
}

Data offer(
  int i, {
  String area = 'Cocody',
  String grade = '3e',
  int duration = 90,
  bool reviewed = true,
}) => {
  'id': 'offre-$i',
  'tutor': 'prof-$i',
  'name': 'Profil $i',
  'subject': 'Maths',
  'grade': grade,
  'area': area,
  'phone': 'Confidentiel',
  'lat': 5.345678,
  'price': {'duration': duration, 'total': 5000, 'travel': 500},
  'reviews': [
    if (reviewed)
      <String, dynamic>{
        'rating': 4,
        'review': 'Cours $i',
        'reply': 'Réponse $i',
      },
  ],
  'count': reviewed ? 1 : 0,
  'matches': [
    <String, dynamic>{
      'id': 'offre-$i',
      'subject': 'Maths',
      'price': {'duration': duration, 'total': 5000, 'travel': 500},
    },
    if (i == 1)
      <String, dynamic>{
        'id': 'autre',
        'subject': 'Anglais',
        'price': {'duration': duration, 'total': 3000, 'travel': 0},
      },
  ],
};

void main() {
  for (final width in [320.0, 1280.0]) {
    testWidgets('Filtres, réponses et comparaison par matière à $width', (
      t,
    ) async {
      await t.binding.setSurfaceSize(Size(width, 1300));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final feed = Feed(_Api())..id = 's';
      addTearDown(feed.dispose);
      feed.receive({
        'id': 's',
        'version': 1,
        'items': [
          offer(1),
          offer(2),
          offer(3, reviewed: false),
          offer(4, area: 'Angré'),
          offer(5, grade: '4e'),
          offer(6, duration: 60),
        ],
      });
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TutorProfiles(
              feed: feed,
              grade: '3e',
              area: 'Cocody',
              duration: 90,
              subjects: const ['Maths', 'Anglais'],
              reviewsOnly: true,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('Réponse 1'), findsOneWidget);
      expect(find.textContaining('Confidentiel'), findsNothing);
      expect(find.textContaining('5.345678'), findsNothing);
      expect(find.byType(CheckboxListTile), findsNWidgets(2));
      for (int i = 0; i < 2; i++) {
        await t.tap(find.byType(CheckboxListTile).at(i));
        await t.pumpAndSettle();
      }
      await t.tap(find.text('Comparer · 2/3'));
      await t.pumpAndSettle();
      expect(find.text('Modifier la sélection'), findsOneWidget);
      feed.receive({
        'id': 's',
        'version': 2,
        'items': [offer(1)],
      });
      await t.pumpAndSettle();
      expect(find.text('Profil 2'), findsNothing);
      expect(find.text('Modifier la sélection'), findsNothing);
      await t.tap(find.text('Anglais'));
      await t.pumpAndSettle();
      expect(find.text('3 000 F'), findsOneWidget);
      feed.receive({'id': 's', 'version': 3, 'items': []});
      await t.pumpAndSettle();
      expect(find.textContaining('Réponse 1'), findsNothing);
      expect(t.takeException(), isNull);
    });
  }
}
