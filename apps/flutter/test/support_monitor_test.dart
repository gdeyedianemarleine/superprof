import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/support_monitor.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  bool conflict = false;
  bool deny = false;
  Data? posted;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (deny) throw 'Accès refusé.';
    if (route.contains('/agents?')) {
      return <String, dynamic>{
        'page': 1,
        'pages': 1,
        'version': conflict ? 3 : 2,
        'items': [
          {'id': 'agent-id', 'code': 'AgentCible', 'workload': 2},
        ],
      };
    }
    if (route.endsWith('/reassign')) {
      posted = body;
      return <String, dynamic>{'version': 3};
    }
    return <String, dynamic>{
      'page': 1,
      'pages': 1,
      'asOf': '2026-05-03T11:00:00Z',
      'counts': {
        'active': 1,
        'priority': 1,
        'waiting': 0,
        'old': 1,
        'closed': 0,
      },
      'items': route.contains('queue=closed')
          ? []
          : [
              {
                'id': 'aaaabbbb-cccc',
                'created': '2026-05-02T08:00:00Z',
                'kind': 'Absence',
                'version': 2,
                'priority': true,
                'state': 'Ouvert',
                'agent': posted == null ? 'CB20DA' : 'AgentCible',
              },
            ],
    };
  }
}

void main() {
  Future<_Api> open(WidgetTester t, double width) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 700);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    final api = _Api();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SupportMonitor(api: api)),
      ),
    );
    await t.pumpAndSettle();
    return api;
  }

  Future<void> tap(WidgetTester t, String label) async {
    final finder = find.text(label);
    await t.ensureVisible(finder);
    await t.pumpAndSettle();
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  for (final width in [320.0, 1280.0]) {
    testWidgets('Assistance · charge, motif et confirmation à $width px', (
      t,
    ) async {
      final api = await open(t, width);
      expect(find.text('Ancienneté · 1 j 3 h'), findsOneWidget);
      await tap(t, 'Réaffecter');
      expect(find.text('En cours · 2'), findsOneWidget);
      await tap(t, 'AgentCible');
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Confirmer'),
            )
            .onPressed,
        isNull,
      );
      await tap(t, 'Relève');
      expect(api.posted, isNull);
      await tap(t, 'Confirmer');
      expect(api.posted, {
        'agent': 'agent-id',
        'version': 2,
        'reason': 'handoff',
      });
      expect(find.text('Agent AgentCible'), findsOneWidget);
      await tap(t, 'Clôturés · 0');
      expect(find.text('Aucun dossier pour ce filtre.'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('Conflit d’affectation et retrait des droits', (t) async {
    final api = await open(t, 800);
    api.conflict = true;
    await tap(t, 'Réaffecter');
    expect(find.textContaining('dossier a changé'), findsOneWidget);
    expect(find.text('Agent CB20DA'), findsNothing);
    api.deny = true;
    await tap(t, 'Réessayer');
    expect(find.text('Accès refusé.'), findsOneWidget);
    expect(api.posted, isNull);
  });
}
