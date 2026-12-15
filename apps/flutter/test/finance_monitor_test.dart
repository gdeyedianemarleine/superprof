import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/finance_monitor.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  int calls = 0;
  bool denied = false;
  String status = 'ok';
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    expect(route, 'admin/finance-monitor');
    expect(body, isNull);
    calls++;
    if (denied) throw 'Accès refusé.';
    return <String, dynamic>{
      'asOf': '2026-01-01T10:12:05Z',
      'worker': status,
      'failed': status == 'failed' ? 2 : 0,
      'activePaid': 4,
      'due': 1,
      'paid': 9000,
      'commission': 1000,
      for (final k in [
        'planPending',
        'planApproved',
        'lessonPending',
        'payouts',
      ])
        k: <String, dynamic>{
          'count': k == 'payouts' ? 1 : 0,
          'amount': k == 'payouts' ? 15000 : 0,
        },
    };
  }
}

void main() {
  for (final width in [320.0, 1200.0]) {
    testWidgets('Bilan à $width px et actualisation automatique', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 730);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final api = _Api();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: FinanceMonitor(api: api)),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('15 000 F CFA'), findsOneWidget);
      expect(find.text('9 000 F CFA'), findsOneWidget);
      expect(find.text('1 000 F CFA'), findsOneWidget);
      expect(find.textContaining('sans erreur'), findsOneWidget);
      api.status = 'failed';
      await t.pump(const Duration(minutes: 1));
      await t.pumpAndSettle();
      expect(api.calls, 2);
      expect(find.textContaining('dernier cycle : 2'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(minutes: 1));
      expect(api.calls, 2);
    });
  }
  testWidgets('Accès retiré, purge du bilan puis contrôle du service', (
    t,
  ) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final api = _Api();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: FinanceMonitor(api: api)),
      ),
    );
    await t.pumpAndSettle();
    api.denied = true;
    await t.tap(find.byTooltip('Actualiser'));
    await t.pumpAndSettle();
    expect(find.text('15 000 F CFA'), findsNothing);
    expect(find.text('Accès refusé.'), findsOneWidget);
    api.denied = false;
    api.status = 'missing';
    await t.tap(find.text('Réessayer'));
    await t.pumpAndSettle();
    expect(find.textContaining('Aucun bilan récent'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
