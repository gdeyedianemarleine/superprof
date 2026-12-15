import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/refund_requests.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';
import 'package:minprof/ui.dart';

class _Ledger extends Api {
  bool conflict = false;
  final requests = <Data>[];
  final row = {
    'id': 'r1',
    'amount': 2200,
    'reference': 'MP-0123456789ABCDEF0123456789ABCDEF',
    'version': 4,
    'created': '2026-04-09T10:30:00Z',
    'state': 'pending',
    'reason': 'Cours écourté',
    'decision': '',
  };
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (body != null) {
      requests.add({'route': route, ...body});
      if (conflict) throw 'Paiement modifié. Actualisez.';
    }
    if (route == 'payments/s1/refunds')
      return {
        'version': requests.isEmpty ? 3 : 4,
        'amount': 5000,
        'available': requests.isEmpty ? 2200 : 0,
        'items': requests.isEmpty ? [] : [row],
      };
    if (route == 'admin/refunds?page=1')
      return {
        'page': 1,
        'pages': 1,
        'total': requests.isEmpty ? 1 : 0,
        'items': requests.isEmpty ? [row] : [],
      };
    if (route == 'admin/refunds/r1/decline') return {'state': 'declined'};
    throw 'Requête inconnue';
  }
}

Future<void> scroll(WidgetTester t, Finder target) async {
  if (target.evaluate().isEmpty)
    await t.scrollUntilVisible(
      target,
      220,
      scrollable: find.byType(Scrollable).first,
    );
  await t.ensureVisible(target);
  await t.pumpAndSettle();
}

Future<void> tap(WidgetTester t, String label) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await t.pumpAndSettle();
  final target = find.text(label);
  await scroll(t, target);
  await t.tap(target);
  await t.pumpAndSettle();
}

Future<_Ledger> _open(
  WidgetTester t, {
  bool admin = false,
  double scale = 1,
}) async {
  t.view.physicalSize = const Size(360, 880);
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  final api = _Ledger();
  await t.pumpWidget(
    MaterialApp(
      theme: theme(),
      home: Scaffold(
        body: RefundRequests(api: api, booking: admin ? null : 's1'),
      ),
    ),
  );
  await t.pumpAndSettle();
  return api;
}

void main() {
  testWidgets('Un relevé de simulation ne diffuse aucun montant', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: RevenueView(fixture: true, data: {'paid': 4800})),
      ),
    );
    expect(find.textContaining('Relevé non disponible'), findsOneWidget);
    expect(find.textContaining('4 800'), findsNothing);
  });
  test('Réserver la demande au parent sur paiement vérifié', () {
    final state = AppState()..me = {'role': 'parent', 'fixture': false};
    final b = {
      'id': 's1',
      'state': 'Terminée',
      'payment': 'Confirmé par Jèko',
      'checkout': 'success',
    };
    expect(state.refundControls(b), isNotEmpty);
    expect(state.refundControls({...b, 'checkout': 'review'}), isEmpty);
    expect(state.refundControls({...b, 'blocked': true}), isEmpty);
    state.me = {'role': 'teacher'};
    expect(state.refundControls(b), isEmpty);
    state.me = {'role': 'parent', 'fixture': true};
    expect(state.refundControls(b), isEmpty);
  });
  testWidgets('Famille · plafond et accord explicite avant demande', (t) async {
    final server = await _open(t, scale: 2);
    await tap(t, 'Demander un remboursement');
    await t.enterText(find.byType(TextField).first, '2201');
    await t.enterText(find.byType(TextField).last, 'Cours écourté');
    await tap(t, 'Vérifier');
    expect(find.textContaining('Indiquez un montant entier'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, '2200');
    await tap(t, 'Vérifier');
    expect(server.requests, isEmpty);
    await tap(t, 'Envoyer la demande');
    expect(server.requests, [
      {
        'route': 'payments/s1/refunds',
        'version': 3,
        'amount': 2200,
        'reason': 'Cours écourté',
      },
    ]);
    await scroll(t, find.text('En attente de confirmation'));
    expect(find.text('Demander un remboursement'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('Un conflit impose la relecture sans renvoi', (t) async {
    final server = await _open(t);
    server.conflict = true;
    await tap(t, 'Demander un remboursement');
    await t.enterText(find.byType(TextField).first, '2200');
    await t.enterText(find.byType(TextField).last, 'Cours écourté');
    await tap(t, 'Vérifier');
    await tap(t, 'Envoyer la demande');
    expect(find.text('Paiement modifié. Actualisez.'), findsOneWidget);
    await tap(t, 'Actualiser');
    expect(server.requests, hasLength(1));
    expect(find.text('En attente de confirmation'), findsOneWidget);
  });

  testWidgets(
    'Administration · refus motivé, versionné, sans action de versement',
    (t) async {
      final server = await _open(t, admin: true, scale: 2);
      await tap(t, 'Refuser la demande');
      await scroll(t, find.byType(TextField));
      await t.enterText(
        find.byType(TextField),
        'La séance a bien été effectuée.',
      );
      await tap(t, 'Vérifier');
      expect(server.requests, isEmpty);
      await tap(t, 'Confirmer le refus');
      expect(server.requests, [
        {
          'route': 'admin/refunds/r1/decline',
          'version': 4,
          'decision': 'La séance a bien été effectuée.',
        },
      ]);
      await scroll(t, find.text('Aucune demande à traiter.'));
      expect(find.text('Aucune demande à traiter.'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Le net affiché provient exclusivement du montant versé confirmé',
    (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RevenueView(
                fixture: false,
                data: const {
                  'gross': 10000,
                  'confirmed': 2,
                  'disputed': 1500,
                  'pending': 500,
                  'refunded': 1200,
                  'commission': 700,
                  'paid': 4800,
                  'remaining': 1300,
                },
              ),
            ),
          ),
        ),
      );
      expect(find.text('4 800 F'), findsOneWidget);
      expect(find.text('1 300 F'), findsOneWidget);
      expect(find.text('700 F'), findsOneWidget);
      expect(find.text('Net effectivement reversé'), findsOneWidget);
    },
  );
}
