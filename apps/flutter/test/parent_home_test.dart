import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';

class _FamilyApi extends Api {
  _FamilyApi({this.empty = false});
  final bool empty;
  String grade = 'CM2';
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (route == 'me')
      return <String, dynamic>{
        'name': 'Parent',
        'role': 'parent',
        'subjects': ['Mathématiques', 'Français'],
      };
    if (empty) return [];
    if (route == 'household/learners/a/grades?page=1')
      return <String, dynamic>{
        'grade': grade,
        'page': 1,
        'pages': 1,
        'items': [
          {
            'previous': 'CM1',
            'grade': grade,
            'created': '2026-09-01T10:00:00Z',
          },
        ],
      };
    if (route == 'household/learners/a' && method == 'PUT') {
      expect(body!['previous_grade'], grade);
      grade = body['grade'];
      return {'id': 'a'};
    }
    if (route == 'household/learners')
      return [
        <String, dynamic>{
          'id': 'a',
          'nickname': 'A',
          'grade': grade,
          'goal': 'Comprendre les fractions',
        },
        <String, dynamic>{
          'id': 'b',
          'nickname': 'B',
          'grade': 'CE1',
          'goal': 'Lire seul',
        },
      ];
    if (route == 'bookings')
      return [
        for (final (id, subject, blocked) in [
          ('a', 'Mathématiques', false),
          ('a', 'Allemand', true),
          ('b', 'Français', false),
        ])
          <String, dynamic>{
            'id': subject,
            'subject': subject,
            'state': 'Terminée',
            'child': id,
            'start': '2025-02-20T14:00:00Z',
            'blocked': blocked,
            'report': {'acquis': 'Bilan $subject', 'durée': '75'},
            'price': {'duration': 90},
            'exercise': 'Question',
            'followup_at': '2025-02-27T14:00:00Z',
          },
      ];
    return [];
  }
}

Future<void> _open(WidgetTester t, Size size, {bool empty = false}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    ProviderScope(
      overrides: [transport.overrideWithValue(_FamilyApi(empty: empty))],
      child: const Minprof(),
    ),
  );
  await t.pumpAndSettle();
  final state = t.state<AppState>(find.byType(Shell));
  if (state.tab != 5) await state.visit(5);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('P031 et P032 · parcours de l’enfant actif', (t) async {
    await _open(t, const Size(360, 900));
    await t.ensureVisible(find.text('Parcours scolaire'));
    await t.pumpAndSettle();
    await t.tap(find.text('Parcours scolaire'));
    await t.pumpAndSettle();
    expect(find.text('CM1 → CM2'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.textContaining('B · CE1'),
      ),
      findsNothing,
    );
    await t.pumpWidget(const SizedBox.shrink());
  });
  for (final width in [360.0, 768.0, 1440.0]) {
    testWidgets('Famille active, agenda et outils à ${width.toInt()} px', (
      t,
    ) async {
      await _open(t, Size(width, 900));
      final state = t.state<AppState>(find.byType(Shell));
      state.change(() {
        state.bookings = [
          ...state.bookings,
          for (final (name, id, day, bookingState, blocked) in [
            ('Géographie', 'a', 18, 'Confirmée', false),
            ('Anglais', 'a', 12, 'Confirmée', false),
            ('Musique', 'b', 11, 'Confirmée', false),
            ('Sport', 'a', 10, 'Confirmée', true),
            ('Dessin', 'a', 13, 'Contre-proposition', false),
          ])
            <String, dynamic>{
              'id': name,
              'subject': name,
              'child': id,
              'start': DateTime.utc(2030, 8, day, 15).toIso8601String(),
              'state': bookingState,
              'blocked': blocked,
            },
        ];
      });
      await t.pumpAndSettle();
      final scroll = find
          .descendant(
            of: find.byKey(const PageStorageKey('parent-home')),
            matching: find.byType(Scrollable),
          )
          .first;
      Future<void> reveal(String name) async {
        await t.scrollUntilVisible(find.text(name), 180, scrollable: scroll);
        await t.pumpAndSettle();
        expect(find.text(name), findsOneWidget);
        expect(t.takeException(), isNull);
      }

      expect(find.text('1 en attente'), findsOneWidget);
      await reveal('Anglais');
      expect(
        t.getTopLeft(find.text('Anglais')).dy,
        lessThan(t.getTopLeft(find.text('Géographie')).dy),
      );
      expect(find.text('Sport'), findsNothing);
      expect(find.text('Musique'), findsNothing);
      expect(find.text('Dessin'), findsOneWidget);
      await reveal('Dossiers des enfants');
      await reveal('Budget et dépenses');
      await reveal('Gérer mon compte');
      await t.scrollUntilVisible(
        find.text('B · CE1'),
        -220,
        scrollable: scroll,
      );
      await t.pumpAndSettle();
      await t.tap(find.text('B · CE1'));
      await t.pumpAndSettle();
      expect(find.text('1 en attente'), findsNothing);
      await reveal('Musique');
      expect(find.text('Anglais'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
  testWidgets('La classe corrigée est conservée sur la fiche active', (
    t,
  ) async {
    await _open(t, const Size(1400, 1100));
    await t.tap(find.text('Modifier la fiche'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.byType(DropdownButtonFormField<String>));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.text('6e').last);
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.text('Enregistrer'));
    await t.pumpAndSettle();
    expect(find.text('A · 6e'), findsWidgets);
    expect(find.text('B · CE1'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
    'Le carnet familial distingue les enfants et ignore les bilans bloqués',
    (t) async {
      await _open(t, const Size(1400, 1100));
      expect(find.text('Comprendre les fractions'), findsOneWidget);
      expect(find.text('Allemand'), findsNothing);
      expect(find.text('Français'), findsNothing);
      await t.tap(find.text('Mathématiques'));
      await t.pumpAndSettle();
      expect(find.text('Bilan Mathématiques'), findsOneWidget);
      expect(find.text('Partager le résultat'), findsOneWidget);
      await t.tap(find.text('B · CE1'));
      await t.pumpAndSettle();
      expect(find.text('Lire seul'), findsOneWidget);
      expect(find.text('Français'), findsOneWidget);
      expect(find.text('Bilan Mathématiques'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'Un parent sans enfant peut ouvrir le formulaire sur petit écran',
    (t) async {
      await _open(t, const Size(360, 800), empty: true);
      await t.tap(find.text('Ajouter un enfant'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 450));
      expect(find.text('Surnom'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
}
