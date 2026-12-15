import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/withdrawal_desk.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  final writes = <String>[];
  final payloads = <Data>[];
  String block = '';
  bool fail = false;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (fail) throw 'Accès interdit.';
    if (body != null) {
      writes.add(route);
      payloads.add(body);
      return <String, dynamic>{};
    }
    return <String, dynamic>{
      'page': 1,
      'total': 1,
      'pages': 1,
      'items': [
        <String, dynamic>{
          'booking': 'séance-1',
          'id': 'demande-1',
          'at': '2026-08-01T14:00:00Z',
          'amount': 4325,
          'commission': 675,
          'gross': 5000,
          'block': block,
          'reason': '',
          'version': 5,
        },
      ],
    };
  }
}

Future<_Api> _open(
  WidgetTester t, {
  bool admin = false,
  String block = '',
}) async {
  final api = _Api()..block = block;
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: WithdrawalDesk(api: api, admin: admin),
      ),
    ),
  );
  await t.pumpAndSettle();
  return api;
}

Future<void> tap(WidgetTester t, String label) async {
  final target = find.text(label);
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('Répétiteur 320 px · envoi explicite puis annulation', (t) async {
    await t.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final api = await _open(t);
    expect(find.text('4 325 F CFA net'), findsOneWidget);
    expect(find.text('Approuver'), findsNothing);
    await tap(t, 'Demander le retrait');
    expect(api.writes, isEmpty);
    await tap(t, 'Confirmer');
    expect(api.payloads.single, {
      'booking': 'séance-1',
      'amount': 4325,
      'version': 5,
    });
    await tap(t, 'Annuler la demande');
    await tap(t, 'Confirmer');
    expect(api.writes, ['me/withdrawals', 'me/withdrawals/demande-1/cancel']);
    expect(t.takeException(), isNull);
  });

  testWidgets('Refus motivé et interdiction de valider un litige', (t) async {
    final api = await _open(t, admin: true, block: 'Litige ouvert');
    expect(find.text('Approuver'), findsNothing);
    await tap(t, 'Refuser');
    expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    await t.enterText(find.byType(TextField), 'Vérification à reprendre.');
    await t.pumpAndSettle();
    await tap(t, 'Confirmer');
    expect(api.payloads.single, {
      'reason': 'Vérification à reprendre.',
      'approve': false,
      'version': 5,
    });
    expect(api.writes.single, 'admin/withdrawals/demande-1/decision');
  });

  testWidgets('Approbation sans preuve, perte d’accès et purge', (t) async {
    final api = await _open(t, admin: true);
    await tap(t, 'Approuver');
    await tap(t, 'Confirmer');
    expect(find.text('En attente de la preuve du versement.'), findsOneWidget);
    expect(api.payloads.single, {'reason': '', 'approve': true, 'version': 5});
    api.block = 'Rapprochement manuel';
    await t.tap(find.byTooltip('Actualiser'));
    await t.pumpAndSettle();
    expect(find.text('Rapprochement manuel'), findsOneWidget);
    expect(find.text('En attente de la preuve du versement.'), findsNothing);
    api.fail = true;
    await t.tap(find.byTooltip('Actualiser'));
    await t.pumpAndSettle();
    expect(find.text('4 325 F CFA net'), findsNothing);
    expect(find.text('Accès interdit.'), findsOneWidget);
  });
}
