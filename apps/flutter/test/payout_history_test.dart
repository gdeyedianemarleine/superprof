import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/payout_history.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  bool fail = false;
  bool rotate = false;
  final requests = <Uri>[];
  @override
  Future<dynamic> call(String path, [Data? body, String? method]) async {
    final uri = Uri.parse(path);
    requests.add(uri);
    expect(body, isNull);
    if (fail) throw 'Erreur';
    final q = uri.queryParameters;
    if (q['export'] != null) {
      if (rotate) sessionId = 'changed';
      return <String, dynamic>{
        'csv': 'Brut;Net',
        'data': base64Encode(ascii.encode('%PDF-1.4')),
      };
    }
    return <String, dynamic>{
      'start': '2026-05-01',
      'end': '2026-05-31',
      'page': int.parse(q['page']!),
      'more': q['page'] == '1',
      'currency': 'XOF',
      'totals': <String, dynamic>{
        'paid': 4350,
        'commission': 650,
        'gross': 5000,
        'count': 2,
      },
      'items': [
        <String, dynamic>{
          'paid': 4000,
          'commission': 500,
          'gross': 4500,
          'travel': 500,
          'number': 'V-12345678901234567890123456789012',
          'created': '2026-05-06T15:00:00Z',
          'lesson': '2026-05-06T13:00:00Z',
        },
      ],
    };
  }
}

Future<void> tap(WidgetTester t, String label) async {
  final f = find.text(label);
  if (f.evaluate().isEmpty) await t.scrollUntilVisible(f, 200);
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  for (final admin in [false, true]) {
    testWidgets('Relevé filtré et export limité au rôle · admin $admin', (
      t,
    ) async {
      t.view.physicalSize = Size(admin ? 1200 : 320, 840);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final api = _Api();
      final files = <String>[];
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PayoutHistory(
              admin: admin,
              api: api,
              save: (name, bytes) async => files.add(name),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(
        api.requests.single.path,
        admin ? 'admin/payout-history' : 'me/payout-history',
      );
      expect(api.requests.single.queryParameters['period'], 'month');
      expect(find.text('4 350 F CFA'), findsOneWidget);
      final today = api.requests.single.queryParameters['date'];
      await t.tap(find.byTooltip('Période précédente'));
      await t.pumpAndSettle();
      expect(api.requests.last.queryParameters['date'], isNot(today));
      await tap(t, 'Semaine');
      expect(api.requests.last.queryParameters['period'], 'week');
      await tap(t, 'Exporter la période en CSV');
      await tap(t, 'Annuler');
      expect(files, isEmpty);
      await tap(t, 'Exporter la période en CSV');
      await tap(t, 'Télécharger le CSV');
      expect(api.requests.last.queryParameters['export'], 'csv');
      expect(api.requests.last.queryParameters.containsKey('page'), isFalse);
      expect(files.single, endsWith('.csv'));
      await tap(t, 'Justificatif PDF');
      await tap(t, 'Télécharger le PDF');
      expect(files.last, endsWith('.pdf'));
      await tap(t, 'Suivant');
      expect(api.requests.last.queryParameters['page'], '2');
      await tap(t, 'Précédent');
      expect(api.requests.last.queryParameters['page'], '1');
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('Le changement de session annule le téléchargement', (t) async {
    final api = _Api()..rotate = true;
    bool saved = false;
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<bool>(
                  builder: (_) => Scaffold(
                    body: PayoutHistory(
                      api: api,
                      admin: false,
                      save: (name, bytes) async {
                        saved = true;
                      },
                    ),
                  ),
                ),
              ),
              child: const Text('Ouvrir'),
            ),
          ),
        ),
      ),
    );
    await tap(t, 'Ouvrir');
    await tap(t, 'Exporter la période en CSV');
    await tap(t, 'Télécharger le CSV');
    expect(find.text('Ouvrir'), findsOneWidget);
    expect(saved, isFalse);
    expect(t.takeException(), isNull);
  });

  testWidgets('Une erreur retire les anciens montants', (t) async {
    final api = _Api();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PayoutHistory(api: api, admin: true)),
      ),
    );
    await t.pumpAndSettle();
    api.fail = true;
    await t.tap(find.byTooltip('Actualiser'));
    await t.pumpAndSettle();
    expect(find.text('4 350 F CFA'), findsNothing);
    api.fail = false;
    await tap(t, 'Réessayer');
    expect(find.text('4 350 F CFA'), findsOneWidget);
  });
}
