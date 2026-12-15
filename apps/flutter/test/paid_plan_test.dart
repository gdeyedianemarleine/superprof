import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/network.dart';
import 'package:minprof/features/account/plan_desk.dart';

class _Api extends Api {
  final writes = <Data>[];
  String status = '';
  bool uncertain = false;
  String host = 'pay.jeko.africa';
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (route == 'me/plans?page=1') {
      return <String, dynamic>{
        'methods': ['wave'],
        'items': [],
        'more': false,
        'history': <Data>[
          {
            'id': 'devis',
            'quote': 4500,
            'days': 30,
            'name': 'Soutien',
            'version': writes.length + 1,
            'revision': 2,
            'state': status == 'paid' ? 'Payant actif' : 'Devis sans accès',
            'expires': '2027-04-01',
            'open': true,
            'payment': status,
          },
        ],
      };
    }
    expect(route, 'me/plans/devis/payment');
    writes.add(body!);
    if (uncertain) throw 'sensitive';
    if (status == 'pending' && writes.length > 1)
      status = 'paid';
    else
      status = 'pending';
    return <String, dynamic>{
      'version': writes.length + 1,
      'status': status,
      'redirect':
          'https://$host/pay_request/pr/00000000-0000-0000-0000-000000000000',
    };
  }
}

Future<void> _mount(WidgetTester t, _Api api) async {
  await t.binding.setSurfaceSize(const Size(360, 860));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(body: PlanDesk(api: api, admin: false)),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, String title) async {
  await t.ensureVisible(find.text(title));
  await t.tap(find.text(title));
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'Consentement au devis remisé, vérification manuelle puis activation serveur',
    (t) async {
      final api = _Api();
      await _mount(t, api);
      await _tap(t, 'Régler 4 500 F avec Jèko');
      await _tap(t, 'Wave');
      expect(api.writes, isEmpty);
      await _tap(t, 'Créer la demande');
      expect(api.writes.single, {
        'action': 'start',
        'version': 1,
        'method': 'wave',
        'amount': 4500,
      });
      expect(find.text('Ouvrir Jèko'), findsOneWidget);
      expect(find.text('Annuler maintenant'), findsNothing);
      await _tap(t, 'Vérifier le paiement');
      expect(api.writes.last, {'action': 'check', 'version': 2});
      expect(find.textContaining('Payant actif'), findsOneWidget);
      expect(find.text('Ouvrir Jèko'), findsNothing);
      expect(find.text('Annuler maintenant'), findsNothing);
    },
  );
  testWidgets('Lien externe refusé et reprise sans rejouer le paiement', (
    t,
  ) async {
    final api = _Api()
      ..status = 'pending'
      ..host = 'pay.jeko.africa.example';
    await _mount(t, api);
    await _tap(t, 'Vérifier le paiement');
    expect(find.text('Ouvrir Jèko'), findsNothing);
    api.uncertain = true;
    await _tap(t, 'Vérifier le paiement');
    expect(find.textContaining('sensitive'), findsNothing);
    expect(find.textContaining('Actualiser'), findsOneWidget);
    expect(api.writes.every((x) => x['action'] == 'check'), isTrue);
    expect(api.writes.length, 2);
  });
}
