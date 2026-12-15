import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/duplicate_monitor.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  final writes = <Data>[];
  bool conflict = false;
  @override
  Future<dynamic> call(String path, [Data? body, String? method]) async {
    if (body != null) {
      expect(path, 'admin/duplicate-monitor/case');
      writes.add(body);
      if (conflict) throw 'Dossier modifié';
      return <String, dynamic>{};
    }
    expect(Uri.parse(path).path, 'admin/duplicate-monitor');
    return <String, dynamic>{
      'page': 1,
      'more': false,
      'totals': {'open': 1, 'escalated': 0, 'distinct': 0},
      'items': [
        if (writes.isEmpty)
          <String, dynamic>{
            'id': 'case',
            'reason': 'reference',
            'status': 'open',
            'version': 0,
            'payments': [
              for (final kind in ['lesson', 'subscription'])
                <String, dynamic>{
                  'kind': kind,
                  'issued': '2026-02-20T10:00:00Z',
                  'amount': 4500,
                  'number': 'R-A00000000000000000000001',
                },
            ],
          },
      ],
    };
  }
}

Future<void> tap(WidgetTester t, String label) async {
  final f = find.text(label);
  if (f.evaluate().isEmpty) await t.scrollUntilVisible(f, 200);
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  for (final width in [320.0, 1280.0]) {
    testWidgets('Révision explicite à $width px', (t) async {
      t.view.physicalSize = Size(width, 860);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final api = _Api();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: DuplicateMonitor(api: api)),
        ),
      );
      await t.pumpAndSettle();
      await tap(t, '7 jours');
      await tap(t, 'Signaler pour contrôle');
      await tap(t, 'Annuler');
      expect(api.writes, isEmpty);
      await tap(t, 'Classer comme distinctes');
      await tap(t, 'Confirmer');
      expect(api.writes.single, {
        'version': 0,
        'days': 7,
        'decision': 'distinct',
      });
      expect(
        find.text('Aucun signalement pour cette sélection.'),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
    });
  }
  testWidgets('Conflit sans répétition de la décision', (t) async {
    final api = _Api()..conflict = true;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: DuplicateMonitor(api: api)),
      ),
    );
    await t.pumpAndSettle();
    await tap(t, 'Signaler pour contrôle');
    await tap(t, 'Confirmer');
    expect(find.text('Dossier modifié'), findsOneWidget);
    await tap(t, 'Actualiser la liste');
    expect(api.writes.length, 1);
  });
}
