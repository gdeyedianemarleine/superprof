import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/cost_ledger.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  final calls = <Data>[];
  bool fail = false;
  final day = DateTime.now().toUtc().toIso8601String().substring(0, 10);
  @override
  Future<dynamic> call(String path, [Data? body, String? method]) async {
    if (fail) throw 'Accès refusé';
    final route = Uri.parse(path);
    expect(route.path, 'admin/cost-ledger');
    final month = body?['month'] ?? route.queryParameters['month'];
    if (body != null) calls.add(body);
    if (route.queryParameters['export'] == 'csv')
      return <String, dynamic>{'csv': 'Date;Référence'};
    return <String, dynamic>{
      'month': month,
      'today': day,
      'currency': 'XOF',
      'spent': 500,
      'net': -200,
      'earned': 300,
      'target': null,
      'planned': null,
      'projected': null,
      'version': 0,
      'page': 1,
      'more': false,
      'totals': {'expense': 500, 'tax': 0, 'charge': 0, 'count': 1},
      'items': [
        <String, dynamic>{
          'id': 'ref',
          'kind': 'expense',
          'amount': 500,
          'day': day,
          'reference': 'CI-01',
          'version': 1,
          'voided': null,
          'reason': '',
        },
      ],
    };
  }
}

Future<void> click(WidgetTester t, String label) async {
  final f = find.text(label);
  if (f.evaluate().isEmpty) await t.scrollUntilVisible(f, 200);
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  for (final size in [320.0, 1200.0]) {
    testWidgets('Journal à $size px, annulation, export et prévisions', (
      t,
    ) async {
      t.view.physicalSize = Size(size, 820);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final api = _Api();
      final files = <String>[];
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CostLedger(
              api: api,
              save: (name, bytes) async => files.add(name),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('-200 F CFA'), findsOneWidget);
      await click(t, 'Prévoir les dépenses');
      await t.enterText(find.byType(TextField), '0');
      await click(t, 'Enregistrer');
      expect(api.calls.single['action'], 'project');
      expect(api.calls.single['amount'], 0);
      await click(t, 'Ajouter une dépense');
      await click(t, 'Taxe versée');
      await t.enterText(find.byType(TextField).last, '2400');
      await click(t, 'Enregistrer');
      expect(api.calls.length, 1);
      await t.enterText(find.byType(TextField).first, 'ci-abc');
      await click(t, 'Enregistrer');
      expect(api.calls.last['kind'], 'tax');
      expect(api.calls.last['reference'], 'CI-ABC');
      expect(api.calls.last['amount'], 2400);
      await click(t, 'Exporter le CSV');
      await click(t, 'Annuler');
      expect(files, isEmpty);
      await click(t, 'Exporter le CSV');
      await click(t, 'Télécharger le CSV');
      expect(files.single, endsWith('.csv'));
      await click(t, 'Annuler l’écriture');
      await click(t, 'Doublon');
      expect(api.calls.last['reason'], 'duplicate');
      expect(api.calls.last['id'], 'ref');
      expect(t.takeException(), isNull);
    });
  }
  testWidgets('Purge du résultat après refus et reprise', (t) async {
    final api = _Api();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: CostLedger(api: api)),
      ),
    );
    await t.pumpAndSettle();
    api.fail = true;
    await t.tap(find.byTooltip('Actualiser'));
    await t.pumpAndSettle();
    expect(find.text('-200 F CFA'), findsNothing);
    api.fail = false;
    await click(t, 'Recharger le registre');
    expect(find.text('-200 F CFA'), findsOneWidget);
  });
}
