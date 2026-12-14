import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';
import 'package:minprof/ui.dart';

class _Api extends Api {
  final calls = <String>[];
  bool refuse = false;
  Data? sent;
  Data row = {
    'id': 'a',
    'child': 'c',
    'nickname': 'Koffi',
    'subject': 'Français',
    'start': '2027-02-01',
    'end': '2027-02-28',
    'quota': 8,
    'used': 2,
    'remaining': 6,
    'restored': 1,
    'status': 'active',
  };

  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    calls.add(route);
    sent = body;
    if (body == null)
      return {
        'items': [row],
        'subjects': ['Français'],
      };
    if (route == 'me/packages/a/close') return {...row, 'status': 'closed'};
    if (refuse) throw 'Un forfait couvre déjà cette période.';
    return {
      ...row,
      ...body,
      'used': 0,
      'restored': 0,
      'remaining': body['quota'],
    };
  }
}

Future<_Api> _open(
  WidgetTester t, {
  bool existing = false,
  bool child = true,
  double scale = 1,
}) async {
  final api = _Api();
  t.view.physicalSize = const Size(360, 810);
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  await t.pumpWidget(
    MaterialApp(
      theme: theme(),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: PackagePanel(
            api: api,
            initial: {
              'items': [if (existing) api.row],
              'subjects': ['Français'],
            },
            learners: [
              if (child) {'id': 'c', 'nickname': 'Koffi', 'grade': '3e'},
            ],
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return api;
}

Future<void> _tap(WidgetTester t, String label) async {
  final target = find.text(label).last;
  FocusManager.instance.primaryFocus?.unfocus();
  await t.pumpAndSettle();
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'Création confirmée par enfant et matière, sans réservation ni paiement',
    (t) async {
      final api = await _open(t);
      await _tap(t, 'Nouveau forfait');
      await t.enterText(find.byType(TextField).at(0), '8');
      await t.enterText(find.byType(TextField).at(1), '01/03/2090');
      await t.enterText(find.byType(TextField).at(2), '31/03/2090');
      await _tap(t, 'Vérifier le forfait');
      expect(api.calls, isEmpty);
      await _tap(t, 'Créer le forfait');
      expect(api.calls, ['me/packages']);
      expect(api.sent, {
        'child': 'c',
        'subject': 'Français',
        'quota': 8,
        'start': '2090-03-01',
        'end': '2090-03-31',
      });
      expect(find.text('Séances restantes · 8'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Quota, date impossible et conflit de forfait restent modifiables',
    (t) async {
      final api = await _open(t, scale: 2);
      await _tap(t, 'Nouveau forfait');
      await t.enterText(find.byType(TextField).at(0), '101');
      await _tap(t, 'Vérifier le forfait');
      expect(find.textContaining('de 1 à 100'), findsOneWidget);
      await t.enterText(find.byType(TextField).at(0), '10');
      await t.enterText(find.byType(TextField).at(1), '31/02/2090');
      await _tap(t, 'Vérifier le forfait');
      expect(find.textContaining('Vérifiez les dates'), findsOneWidget);
      expect(api.calls, isEmpty);
      await t.enterText(find.byType(TextField).at(1), '01/03/2090');
      await t.enterText(find.byType(TextField).at(2), '31/03/2090');
      api.refuse = true;
      await _tap(t, 'Vérifier le forfait');
      await _tap(t, 'Créer le forfait');
      expect(find.textContaining('Un forfait couvre déjà'), findsOneWidget);
      expect(find.text('10'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Restitution, annulation et arrêt confirmé sans modification des cours',
    (t) async {
      final api = await _open(t, existing: true, scale: 2);
      expect(find.text('Unités restituées · 1'), findsOneWidget);
      await _tap(t, 'Arrêter le suivi');
      await _tap(t, 'Annuler');
      expect(api.calls, isEmpty);
      await _tap(t, 'Arrêter le suivi');
      await _tap(t, 'Confirmer l’arrêt');
      expect(api.calls, ['me/packages/a/close']);
      expect(api.sent, isEmpty);
      expect(find.text('Arrêté'), findsOneWidget);
      expect(find.text('Arrêter le suivi'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('Sans élève, aucune création possible', (t) async {
    final api = await _open(t, child: false);
    expect(find.text('Nouveau forfait'), findsNothing);
    expect(find.textContaining('Ajoutez un enfant'), findsOneWidget);
    expect(api.calls, isEmpty);
  });
}
