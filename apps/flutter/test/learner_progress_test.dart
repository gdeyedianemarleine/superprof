import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/learner_progress.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  bool blocked = false;
  final calls = <String>[];
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    calls.add(route);
    expect(body, isNull);
    final item = <String, dynamic>{
      'lesson': 'session-id',
      'learner_ref': 'abcdef654321',
      'nickname': 'Élève',
      'grade': '3e',
      'state': 'Terminée',
      'start': '2026-03-01T08:00:00Z',
      'subject': 'Mathématiques',
    };
    if (route.contains('?page='))
      return <String, dynamic>{
        'page': 1,
        'pages': 1,
        'items': blocked ? [] : [item],
      };
    if (blocked) throw 'Accès révoqué';
    return <String, dynamic>{
      'learner': item,
      'objective': 'Diviser',
      'months': ['2026-04', '2026-03'],
      'month': route.endsWith('2026-04') ? '2026-04' : '2026-03',
      'subjects': route.endsWith('2026-04')
          ? []
          : [
              <String, dynamic>{
                'title': 'Mathématiques',
                'average': 15,
                'change': 2,
                'scores': 2,
                'minutes': 180,
                'sessions': 2,
                'observations': [
                  <String, dynamic>{
                    'autonomy': 'avec_indice',
                    'start': item['start'],
                    'followup': 'seul',
                    'strengths': 'Multiplication',
                    'difficulties': 'Division',
                    'nextStep': 'Exercices',
                  },
                ],
              },
            ],
    };
  }
}

void main() {
  Future<_Api> open(WidgetTester t, String tab) async {
    final api = _Api();
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 720);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LearnerProgress(api: api, section: tab),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Élève · 3e · ABCDEF'), findsOneWidget);
    await t.tap(
      find.text(tab == 'monthly' ? 'Rapport mensuel' : 'Voir le suivi'),
    );
    await t.pumpAndSettle();
    expect(api.calls.last, 'me/learner-progress/session-id');
    return api;
  }

  testWidgets('Diagnostic et rapport du mois, changement de période à 320 px', (
    t,
  ) async {
    final api = await open(t, 'diagnostics');
    expect(find.text('Division'), findsOneWidget);
    expect(find.text('Retour du parent · En autonomie'), findsOneWidget);
    await t.tap(find.text('Rapport mensuel'));
    await t.pumpAndSettle();
    expect(find.textContaining('15,00 / 20'), findsOneWidget);
    await t.tap(find.text('03/2026'));
    await t.pumpAndSettle();
    await t.tap(find.text('04/2026').last);
    await t.pumpAndSettle();
    expect(api.calls.last, 'me/learner-progress/session-id?month=2026-04');
    expect(find.textContaining('Aucun bilan'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('Accès révoqué après ouverture, données et liste purgées', (
    t,
  ) async {
    final api = await open(t, 'monthly');
    api.blocked = true;
    await t.tap(find.byTooltip('Actualiser'));
    await t.pumpAndSettle();
    expect(find.text('Accès révoqué'), findsOneWidget);
    expect(find.text('Diviser'), findsNothing);
    await t.tap(find.byTooltip('Retour aux élèves'));
    await t.pumpAndSettle();
    expect(find.textContaining('Aucun élève'), findsOneWidget);
  });
}
