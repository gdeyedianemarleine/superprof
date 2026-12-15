import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/coverage_map.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  String? last;
  int calls = 0;
  final Data data = {
    'threshold': 5,
    'start': '2026-01-01',
    'end': '2026-01-30',
    'asOf': '2026-01-30T12:00:00Z',
    'grid': [
      [-50, 51],
      [-40, 54],
    ],
    'items': [
      <String, dynamic>{
        'area': 'Grand-Lahou',
        'lat': 5.14,
        'lon': -5.02,
        'demand': 24,
        'empty': 8,
        'emptyRateBp': 3333,
        'priority': 1,
        'supply': null,
        'radiusMeters': null,
        'travelXof': null,
      },
      <String, dynamic>{
        'area': 'Cocody',
        'lat': 5.35,
        'lon': -3.99,
        'demand': null,
        'empty': null,
        'supply': 5,
        'radiusMeters': 3000,
        'travelXof': 0,
      },
    ],
  };
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    expect(body, isNull);
    calls++;
    last = route;
    return data;
  }
}

void main() {
  for (final width in [320.0, 1280.0]) {
    testWidgets('Carte et rapport sans groupe rare à $width', (t) async {
      await t.binding.setSurfaceSize(Size(width, 840));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final api = _Api();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: CoverageMapDesk(api: api)),
        ),
      );
      await t.pumpAndSettle();
      expect(api.last, 'admin/coverage-map?days=30');
      expect(find.text('24 demandes · 8 sans résultat'), findsOneWidget);
      await t.tap(find.text('Offre'));
      await t.pumpAndSettle();
      expect(find.text('Répétiteurs actifs · 5 à 9'), findsOneWidget);
      await t.tap(find.text('Rayon moyen'));
      await t.pumpAndSettle();
      expect(find.text('Rayon moyen · 3 à moins de 4 km'), findsOneWidget);
      await t.tap(find.text('Frais de déplacement'));
      await t.pumpAndSettle();
      expect(find.text('Frais moyens · Moins de 500 F CFA'), findsOneWidget);
      expect(find.text('Grand-Lahou'), findsNothing);
      await t.tap(find.text('7 jours'));
      await t.pumpAndSettle();
      expect(api.last, 'admin/coverage-map?days=7');
      await t.tap(find.text('Rapport'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.byType(TextField),
        80,
        scrollable: find.byType(Scrollable).first,
      );
      await t.enterText(find.byType(TextField), 'lahou');
      await t.pumpAndSettle();
      expect(find.text('Cocody'), findsNothing);
      expect(find.text('Grand-Lahou'), findsOneWidget);
      expect(find.text('Exporter le rapport complet en CSV'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
  testWidgets('Priorités et comparaison sans nouvelle collecte', (t) async {
    await t.binding.setSurfaceSize(const Size(360, 940));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final api = _Api();
    api.data['items'].add(<String, dynamic>{
      'area': 'Daloa',
      'lon': -6.4,
      'lat': 6.8,
      'empty': 0,
      'demand': 25,
      'emptyRateBp': 0,
      'priority': null,
    });
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CoverageMapDesk(api: api, initialLayer: 'priority'),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('33,33 % sans résultat · Rang 1'), findsOneWidget);
    await t.ensureVisible(find.text('Comparer avec'));
    await t.pumpAndSettle();
    await t.tap(find.text('Comparer avec'));
    await t.pumpAndSettle();
    expect(find.text('Cocody'), findsNothing);
    await t.tap(find.text('Daloa').last);
    await t.pumpAndSettle();
    expect(
      find.text('8 demandes sans résultat · 33,33 points de pourcentage'),
      findsOneWidget,
    );
    expect(api.calls, 1);
    expect(t.takeException(), isNull);
  });
  test('Rapport agrégé sans coordonnées et protection tableur', () {
    final data = _Api().data;
    data['items'][0]['area'] = '=2+2';
    final csv = coverageCsv(data);
    expect(csv, contains("'=2+2"));
    expect(csv, contains('5 à 9'));
    expect(csv, contains('Non publié'));
    expect(csv, contains('Rang de priorité'));
    expect(csv, contains('"33,33";"1"'));
    expect(csv, contains('3 à moins de 4 km'));
    expect(csv, contains('Moins de 500 F CFA'));
    data['items'][1]['radiusMeters'] = 9000;
    data['items'][1]['travelXof'] = 99500;
    final top = coverageCsv(data);
    expect(top, contains('9 à 10 km inclus'));
    expect(top, contains('99 500 à 100 000 F CFA inclus'));
    expect(csv, isNot(contains('5.14')));
    expect(csv, isNot(contains('-3.99')));
  });
}
