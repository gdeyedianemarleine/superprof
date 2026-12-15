import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/teacher_goals.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  bool conflict = false;
  final writes = <Data>[];
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    expect(route.startsWith('me/teacher-goals'), isTrue);
    if (body != null) {
      writes.add(body);
      if (conflict) throw 'Bilan modifié.';
    }
    return <String, dynamic>{
      'month': Uri.parse(route).queryParameters['month'] ?? '2031-01',
      'version': 1,
      'goal': body?['goal'] ?? 9000,
      'costs': body?['costs'] ?? 500,
      'paid': 4500,
      'commission': 500,
      'result': body == null ? 4000 : -500,
      'retention': <String, dynamic>{'value': 0, 'total': 0},
      for (final key in ['attendance', 'response', 'punctuality'])
        key: <String, dynamic>{'value': 2, 'total': 3},
    };
  }
}

Future<void> _tap(WidgetTester t, Finder target) async {
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

Future<_Api> _open(WidgetTester t, double width) async {
  await t.binding.setSurfaceSize(Size(width, 850));
  addTearDown(() => t.binding.setSurfaceSize(null));
  final api = _Api();
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(body: TeacherGoals(api: api)),
    ),
  );
  await t.pumpAndSettle();
  return api;
}

void main() {
  testWidgets('Saisie 320 px des dépenses et résultat négatif', (t) async {
    final api = await _open(t, 320);
    expect(find.text('4 000 F CFA'), findsOneWidget);
    await _tap(t, find.text('Objectif et frais'));
    await t.enterText(find.byType(TextFormField).last, '5000');
    await _tap(t, find.text('Enregistrer'));
    expect(api.writes.single, {
      'goal': 9000,
      'costs': 5000,
      'month': '2031-01',
      'version': 1,
    });
    expect(find.text('-500 F CFA'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'Aucun taux fictif, changement de mois et modification concurrente',
    (t) async {
      final api = await _open(t, 1100);
      await _tap(t, find.byTooltip('Mois précédent'));
      expect(find.text('12/2030'), findsOneWidget);
      expect(find.text('Données insuffisantes'), findsOneWidget);
      expect(find.text('67 % · 2 sur 3'), findsNWidgets(3));
      api.conflict = true;
      await _tap(t, find.text('Objectif et frais'));
      await _tap(t, find.text('Enregistrer'));
      expect(find.text('Bilan modifié.'), findsOneWidget);
      expect(find.text('4 000 F CFA'), findsNothing);
      expect(api.writes.single['month'], '2030-12');
    },
  );
}
