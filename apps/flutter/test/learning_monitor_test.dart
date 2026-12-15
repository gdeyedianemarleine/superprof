import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/learning_monitor.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  final calls = <String>[];
  bool denied = false;
  bool hidden = false;
  bool ready = true;

  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    expect(body, isNull);
    calls.add(route);
    if (denied) throw 'Refusé';
    return <String, dynamic>{
      'months': ['2026-03', '2026-02'],
      'month': route.endsWith('2026-02') ? '2026-02' : '2026-03',
      'minimum': 5,
      'progressReady': ready,
      'records': hidden
          ? null
          : {'learners': 15, 'families': 11, 'reports': 25},
      'diagnostics': hidden
          ? null
          : {'independent': 10, 'guided': 5, 'retry': 5, 'unobserved': 5},
      'progress': hidden || !ready
          ? null
          : {'higher': 5, 'stable': 10, 'lower': 5, 'unpaired': 5},
    };
  }
}

void main() {
  for (final width in [320.0, 1200.0]) {
    testWidgets('Dossiers et suivis à $width px', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 720);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final api = _Api();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: LearningMonitor(api: api)),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('15'), findsOneWidget);
      await t.tap(find.text('Diagnostics'));
      await t.pumpAndSettle();
      expect(find.text('Réussite en autonomie'), findsOneWidget);
      await t.tap(find.text('Progressions'));
      await t.pumpAndSettle();
      expect(find.text('10 sur 25 · 40 %'), findsOneWidget);
      expect(api.calls, ['admin/learning-monitor']);
      await t.tap(find.text('Mars 2026'));
      await t.pumpAndSettle();
      api.hidden = true;
      await t.tap(find.text('Février 2026').last);
      await t.pumpAndSettle();
      expect(api.calls.last, 'admin/learning-monitor?month=2026-02');
      expect(find.text('Résultats non publiés'), findsOneWidget);
      expect(find.text('10 sur 25 · 40 %'), findsNothing);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('Suivi en attente, refus puis nouvelle lecture', (t) async {
    final api = _Api()..ready = false;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LearningMonitor(api: api, section: 'progress'),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('disponible le 8'), findsOneWidget);
    api.denied = true;
    await t.tap(find.byTooltip('Actualiser'));
    await t.pumpAndSettle();
    expect(find.text('Refusé'), findsOneWidget);
    expect(find.text('Progressions'), findsNothing);
    api.denied = false;
    api.ready = true;
    await t.tap(find.text('Réessayer'));
    await t.pumpAndSettle();
    expect(find.text('Autonomie stable'), findsOneWidget);
  });
}
