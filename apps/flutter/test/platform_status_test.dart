import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/platform_status.dart';
import 'package:minprof/network.dart';
import 'package:minprof/ui.dart';

class _Api extends Api {
  int count = 0;
  int writes = 0;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (route == 'admin/platform-status/retry-inbox') {
      expect(body, {'confirm': true});
      writes++;
      return {'queued': 1};
    }
    expect(route, 'admin/platform-status');
    expect(body, isNull);
    if (count++ == 0) throw 'private.example';
    return <String, dynamic>{
      'updated': '2026-01-01T11:30:00Z',
      'environment': 'test',
      'configured': {'redis': true, 'sms': true, 'email': false, 'jeko': false},
      'database': {
        'applied': 31,
        'pending': 1,
        'postgis': true,
        'btreeGist': true,
        'latencyMs': 12,
      },
      'attention': {
        'payments': 1,
        'tickets': 2,
        'unassigned': 1,
        'inboxFailed': writes == 0 ? 1 : 0,
      },
    };
  }
}

void main() {
  for (final width in [360.0, 768.0, 1440.0]) {
    testWidgets('Supervision et reprise à $width px', (t) async {
      t.view.physicalSize = Size(width, 900);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = width == 360 ? 2 : 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final api = _Api();
      await t.pumpWidget(
        MaterialApp(
          theme: theme(),
          home: Scaffold(body: PlatformStatus(api: api)),
        ),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('Diagnostic indisponible'), findsOneWidget);
      expect(find.textContaining('private.example'), findsNothing);
      await t.tap(find.text('Actualiser'));
      await t.pumpAndSettle();
      expect(api.count, 2);
      expect(find.text('12 ms'), findsOneWidget);
      await t.ensureVisible(find.text('Jèko'));
      await t.pumpAndSettle();
      expect(find.text('Inactif ou incomplet'), findsNWidgets(2));
      for (final action in ['Annuler', 'Relancer']) {
        await t.ensureVisible(find.text('Relancer les alertes'));
        await t.pumpAndSettle();
        await t.tap(find.text('Relancer les alertes'));
        await t.pumpAndSettle();
        expect(api.writes, 0);
        await t.ensureVisible(find.text(action));
        await t.pumpAndSettle();
        await t.tap(find.text(action));
        await t.pumpAndSettle();
      }
      expect(api.writes, 1);
      expect(find.text('Relancer les alertes'), findsNothing);
      expect(find.text('Alertes remises en file · 1'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
