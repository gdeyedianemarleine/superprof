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
    if (route == 'household/learners/a' && method == 'PUT') {
      grade = body!['grade'];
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
