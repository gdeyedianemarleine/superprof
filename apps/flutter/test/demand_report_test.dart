import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/demand_report.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  final calls = <String>[];
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    calls.add(route);
    final counts = <String, dynamic>{
      'pending': 2,
      'confirmed': 0,
      'finished': 3,
      'cancelled': 0,
      'declined': 0,
      'review': 0,
      'other': 0,
      'total': 5,
    };
    return <String, dynamic>{
      'asOf': '2026-05-12T12:00:00Z',
      'subjects': ['Chimie'],
      'totals': counts,
      'items': [
        for (final day in ['2026-05-04', '2026-05-11'])
          {...counts, 'week': day},
      ],
      'prediction': calls.length > 1
          ? {'low': 4, 'high': 9, 'estimate': 7}
          : null,
    };
  }
}

void main() {
  for (final width in [320.0, 1200.0]) {
    testWidgets('Prévision, changement de période et activité à $width px', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 900);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      final api = _Api();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DemandReport(api: api, section: 'forecast'),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('Historique insuffisant'), findsOneWidget);
      await t.tap(find.text('8 semaines'));
      await t.pumpAndSettle();
      expect(api.calls.last, 'admin/demand-report?weeks=8');
      expect(find.text('7 demandes estimées'), findsOneWidget);
      await t.tap(find.text('Activité'));
      await t.pumpAndSettle();
      expect(find.textContaining('8 semaines complètes'), findsOneWidget);
      await t.tap(find.text('Demandes'));
      await t.pumpAndSettle();
      expect(find.text('Du 04/05/2026 · 5'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
