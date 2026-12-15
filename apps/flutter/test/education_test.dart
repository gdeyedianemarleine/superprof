import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/education.dart';
import 'package:minprof/features/account/operations.dart';
import 'package:minprof/network.dart';

class _EducationApi extends Api {
  int reads = 0;
  bool fail = false;
  bool empty = false;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (route == 'admin/subjects') return [];
    if (route != 'admin/education') throw 'Route inattendue';
    reads++;
    if (fail) throw 'Erreur simulée';
    return {
      'country': 'CIV',
      'source': 'Source de test',
      'source_url': 'https://example.org',
      'retrieved_at': '2025-11-01',
      'cached': false,
      'indicators': empty
          ? []
          : [
              {
                'label': 'Primaire',
                'code': 'A',
                'year': 2022,
                'value': 101.25,
                'unit': '%',
                'url': 'https://example.org/a',
                'history': [
                  {'year': 2022, 'value': 101.25},
                  {'year': 2021, 'value': null},
                  {'year': 2020, 'value': 90.1},
                ],
              },
              {
                'label': 'Secondaire',
                'code': 'B',
                'year': 2024,
                'value': 64.21,
                'unit': '%',
                'url': 'https://example.org/b',
                'history': [
                  {'year': 2024, 'value': 64.21},
                ],
              },
            ],
    };
  }
}

void main() {
  for (final width in [360.0, 1200.0]) {
    testWidgets('Série CIV de scolarisation au secondaire à ${width}px', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 800);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final snapshot =
          jsonDecode(
                File(
                  '../services/api/core/education_civ.json',
                ).readAsStringSync(),
              )
              as Data;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: EducationView(snapshot: snapshot),
            ),
          ),
        ),
      );
      final label = find.text('Taux brut de scolarisation au secondaire');
      await t.ensureVisible(label);
      await t.pumpAndSettle();
      await t.tap(label);
      await t.pumpAndSettle();
      expect(find.text('SE.SEC.ENRR'), findsOneWidget);
      expect(find.text('65,3 %'), findsNWidgets(2));
      expect(find.textContaining('tous âges confondus'), findsOneWidget);
      expect(
        find.text(
          'https://data.worldbank.org/indicator/SE.SEC.ENRR?locations=CI',
        ),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
    });
  }

  Future<_EducationApi> open(
    WidgetTester t, {
    double width = 360,
    double scale = 1,
    bool fail = false,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 860);
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final api = _EducationApi()..fail = fail;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: OperationsPanel(api: api)),
      ),
    );
    await t.pumpAndSettle();
    expect(api.reads, 0);
    await t.ensureVisible(find.text('Éducation'));
    await t.pumpAndSettle();
    await t.tap(find.text('Éducation'));
    await t.pumpAndSettle();
    return api;
  }

  testWidgets('Historique lisible sur mobile et séries supérieures à 100 %', (
    t,
  ) async {
    final api = await open(t);
    expect(find.text('Relevé du 01/11/2025'), findsOneWidget);
    await t.ensureVisible(find.text('Pourcentage · échelle de 0 à 110 %'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text("2020"));
    await t.pumpAndSettle();
    expect(find.bySemanticsLabel('2020, 90,1 pour cent'), findsOneWidget);
    expect(find.text('2021'), findsNothing);
    await t.ensureVisible(find.text('Secondaire'));
    await t.pumpAndSettle();
    await t.tap(find.text('Secondaire'));
    await t.pumpAndSettle();
    expect(api.reads, 1);
    expect(find.text('64,2 %'), findsNWidgets(2));
    expect(find.text('https://example.org/b'), findsOneWidget);
  });
  testWidgets('Indicateurs sur écran large', (t) async {
    await open(t, width: 1200);
    expect(
      t.getTopLeft(find.text('Primaire').first).dy,
      t.getTopLeft(find.text('Secondaire')).dy,
    );
    expect(find.text('2024'), findsOneWidget);
  });
  testWidgets('Aucun indicateur, erreur et reprise en texte agrandi', (
    t,
  ) async {
    final api = await open(t, scale: 2, fail: true);
    api.fail = false;
    api.empty = true;
    await t.ensureVisible(find.text('Réessayer'));
    await t.tap(find.text('Réessayer'));
    await t.pumpAndSettle();
    expect(api.reads, 2);
    expect(
      find.text('Aucun indicateur disponible pour cette période.'),
      findsOneWidget,
    );
    expect(t.takeException(), isNull);
  });
}
