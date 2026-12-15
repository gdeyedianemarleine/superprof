import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/renewal_desk.dart';
import 'package:minprof/features/account/plan_refund_desk.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  final writes = <Data>[];
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (body != null) writes.add({'route': route, ...body});
    if (route == 'me/plan-payments?page=1')
      return <String, dynamic>{
        'page': 1,
        'more': false,
        'items': [
          <String, dynamic>{
            'enrollment': 'e',
            'paid': '2026-01-01',
            'amount': 5000,
            'name': 'Plan',
          },
        ],
      };
    if (route == 'admin/plan-refunds/r/references')
      return <String, dynamic>{
        'refund_id': 'r',
        'request_id': 'merchant',
        'beneficiary': 'parent',
        'amount': 2400,
      };
    if (route == 'me/renewal')
      return <String, dynamic>{
        'version': writes.length,
        'enabled': writes.length == 1,
        'eligible': writes.length != 1,
        'amount': 5000,
        'days': 30,
        'enrollment': 'e',
        'name': 'Plan',
        'reason': '',
        'expires': '2027-01-01',
      };
    return <String, dynamic>{
      'amount': 5000,
      'available': 2500,
      'version': 2,
      'more': false,
      'items': [
        if (route.startsWith('admin'))
          <String, dynamic>{
            'id': 'r',
            'name': 'Plan',
            'amount': 2400,
            'version': 3,
            'created': '2026-01-01',
            'reason': 'Indisponibilité',
            'decision': '',
            'state': writes.isEmpty ? 'pending' : 'approved',
          },
      ],
    };
  }
}

Future<void> tap(WidgetTester t, String label) async {
  final x = find.text(label);
  await t.ensureVisible(x);
  await t.pumpAndSettle();
  await t.tap(x);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('Le parent retrouve un paiement et ouvre son suivi sans débit', (
    t,
  ) async {
    final api = _Api();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PlanRefundDesk(api: api, history: true)),
      ),
    );
    await t.pumpAndSettle();
    await tap(t, 'Demander ou suivre un remboursement');
    expect(find.text('Demander un remboursement'), findsOneWidget);
    expect(api.writes, isEmpty);
  });
  testWidgets(
    'Les références comptables nécessitent une lecture explicite après approbation',
    (t) async {
      final api = _Api()..writes.add({});
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PlanRefundDesk(api: api)),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('merchant'), findsNothing);
      await tap(t, 'Références de versement');
      expect(find.text('merchant'), findsOneWidget);
    },
  );

  testWidgets('Renouvellement au prix affiché puis révocation', (t) async {
    final api = _Api();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: RenewalDesk(api: api)),
      ),
    );
    await t.pumpAndSettle();
    await tap(t, 'Activer');
    expect(api.writes, isEmpty);
    expect(find.textContaining('5 000 F CFA'), findsWidgets);
    await tap(t, 'J’accepte');
    expect(api.writes.single, {
      'route': 'me/renewal',
      'version': 0,
      'enrollment': 'e',
      'enabled': true,
      'amount': 5000,
      'days': 30,
    });
    await tap(t, 'Désactiver');
    await tap(t, 'Confirmer la désactivation');
    expect(api.writes.last, {
      'route': 'me/renewal',
      'version': 1,
      'enabled': false,
    });
  });
  for (final admin in [false, true]) {
    testWidgets('Remboursement motivé admin $admin', (t) async {
      await t.binding.setSurfaceSize(Size(admin ? 1200 : 320, 850));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final api = _Api();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlanRefundDesk(api: api, enrollment: admin ? null : 'e'),
          ),
        ),
      );
      await t.pumpAndSettle();
      await tap(t, admin ? 'Accepter' : 'Demander un remboursement');
      final submit = admin ? 'Confirmer' : 'Envoyer la demande';
      await tap(t, submit);
      expect(api.writes, isEmpty);
      const reason = 'Motif suffisamment précis';
      await t.enterText(find.byType(TextFormField).last, reason);
      if (!admin) {
        await t.enterText(find.byType(TextFormField).first, '2501');
        await tap(t, submit);
        expect(api.writes, isEmpty);
        await t.enterText(find.byType(TextFormField).first, '2400');
      }
      await tap(t, submit);
      expect(
        api.writes.single,
        admin
            ? {
                'route': 'admin/plan-refunds/r/decision',
                'action': 'approve',
                'version': 3,
                'decision': reason,
              }
            : {
                'route': 'me/plans/e/refunds',
                'reason': reason,
                'version': 2,
                'amount': 2400,
              },
      );
      if (admin)
        expect(find.text('Accepté · versement à confirmer'), findsOneWidget);
    });
  }
}
