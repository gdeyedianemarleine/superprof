import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/payout_desk.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  final routes = <String>[];
  bool fail = false;
  bool blocked = false;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    expect(body, isNull);
    routes.add(route);
    if (fail) throw 'Indisponible';
    final ready = !blocked && route.endsWith('=1');
    return <String, dynamic>{
      'page': ready ? 1 : 2,
      'pages': 2,
      'total': 21,
      'items': [
        <String, dynamic>{
          'at': '2026-08-01T14:00:00Z',
          'gross': 5000,
          'remaining': 5000,
          'refunded': 0,
          'paid': 0,
          'commissionPaid': 0,
          'pending': ready ? 0 : 1000,
          'status': ready ? 'À verser' : 'Remboursement en cours',
          'rateBps': ready ? 1250 : null,
          'commission': ready ? 625 : null,
          'net': ready ? 4375 : null,
          'booking': 'b',
          'request': 'r',
          'beneficiary': 'identifiant privé',
        },
      ],
    };
  }
}

Future<void> tap(WidgetTester t, String text) async {
  final target = find.text(text);
  if (target.evaluate().isEmpty) await t.scrollUntilVisible(target, 200);
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'Un remboursement intervenu entre deux lectures bloque les références',
    (t) async {
      final api = _Api();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PayoutDesk(api: api)),
        ),
      );
      await t.pumpAndSettle();
      api.blocked = true;
      await tap(t, 'Voir les références');
      expect(find.text('identifiant privé'), findsNothing);
      expect(find.text('Remboursement en cours'), findsOneWidget);
    },
  );
  testWidgets(
    '320 px · référence confidentielle à la demande et aucun transfert',
    (t) async {
      await t.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final api = _Api();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PayoutDesk(api: api)),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('identifiant privé'), findsNothing);
      expect(find.text('Commission · 12,50 %'), findsOneWidget);
      expect(find.text('4 375 F CFA'), findsOneWidget);
      await tap(t, 'Voir les références');
      expect(find.text('identifiant privé'), findsOneWidget);
      await tap(t, 'Fermer');
      await tap(t, 'Suivant');
      expect(find.text('Remboursement en cours'), findsOneWidget);
      expect(find.text('Voir les références'), findsNothing);
      expect(find.text('identifiant privé'), findsNothing);
      await tap(t, 'Précédent');
      expect(api.routes, [
        'admin/payouts?page=1',
        'admin/payouts?page=1',
        'admin/payouts?page=2',
        'admin/payouts?page=1',
      ]);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Une erreur de chargement masque le registre puis permet la reprise',
    (t) async {
      final api = _Api();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PayoutDesk(api: api)),
        ),
      );
      await t.pumpAndSettle();
      api.fail = true;
      await t.tap(find.byTooltip('Actualiser'));
      await t.pumpAndSettle();
      expect(find.text('À verser'), findsNothing);
      api.fail = false;
      await tap(t, 'Réessayer');
      expect(find.text('À verser'), findsOneWidget);
    },
  );
}
