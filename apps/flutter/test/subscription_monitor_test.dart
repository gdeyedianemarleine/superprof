import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/subscription_monitor.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  final writes = <Data>[];
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (body != null) {
      expect(route, 'admin/subscriptions/row/verify');
      writes.add(body);
      return {'status': 'paid', 'verified': true};
    }
    expect(route, 'admin/subscriptions?page=1');
    return <String, dynamic>{
      'page': 1,
      'more': false,
      'stats': <String, dynamic>{
        'active': writes.length,
        'expiring': 0,
        'revenue': writes.length * 3000,
        'pending': 0,
        'review': writes.isEmpty ? 1 : 0,
      },
      'items': [
        if (writes.isEmpty)
          <String, dynamic>{
            'id': 'row',
            'status': 'review',
            'reference': 'plan-0000',
            'amount': 3000,
            'method': 'wave',
            'created': '2026-01-01T12:00:00Z',
            'missing': true,
          },
      ],
    };
  }
}

void main() {
  testWidgets(
    'Recouvrer une demande exige une référence valide et la confirmation du serveur',
    (t) async {
      t.view.physicalSize = const Size(360, 920);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final api = _Api();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: SubscriptionMonitor(api: api)),
        ),
      );
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Vérifier chez Jèko'));
      await t.tap(find.text('Vérifier chez Jèko'));
      await t.pumpAndSettle();
      await t.tap(find.text('Vérifier'));
      await t.pumpAndSettle();
      expect(api.writes, isEmpty);
      expect(find.text('Identifiant UUID requis'), findsOneWidget);
      const id = '7e9f8ed2-506f-4078-82f2-c640dc42a7d1';
      await t.enterText(find.byType(TextFormField), id);
      await t.tap(find.text('Vérifier'));
      await t.pumpAndSettle();
      expect(api.writes.single, {'requestId': id});
      expect(find.text('Actifs · 1'), findsOneWidget);
      expect(
        find.text('Paiement confirmé et abonnement activé.'),
        findsOneWidget,
      );
    },
  );
}
