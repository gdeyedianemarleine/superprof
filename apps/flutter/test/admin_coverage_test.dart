import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/operations.dart';
import 'package:minprof/network.dart';

class _CoverageApi extends Api {
  final requests = <String>[];
  bool fail = false;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (route == 'admin/subjects') return [];
    if (route.startsWith('admin/finance'))
      return {
        'start': '2026-04-01',
        'end': '2026-04-30',
        'overview': <String, dynamic>{},
      };
    if (!route.startsWith('admin/coverage')) throw 'Route inattendue';
    requests.add(route);
    if (fail) throw 'Indisponible';
    final query = Uri.parse(route).queryParameters;
    final masked = query.containsKey('subject');
    return {
      'start': '2026-04-01',
      'end': '2026-04-30',
      'fixture': false,
      'areas': ['Cocody'],
      'subjects': ['Français', 'Chimie'],
      'threshold': 5,
      'totals': masked
          ? {'searches': 0, 'empty': 0, 'matched': 0, 'coverage': 0}
          : {'searches': 20, 'empty': 5, 'matched': 15, 'coverage': 75},
      'items': masked
          ? []
          : [
              {
                'area': 'Cocody',
                'subject': 'Chimie',
                'searches': 10,
                'empty': 1,
                'matched': 9,
                'coverage': 90,
              },
              {
                'area': 'Cocody',
                'subject': 'Français',
                'searches': 10,
                'empty': 4,
                'matched': 6,
                'coverage': 60,
              },
            ],
    };
  }
}

Future<_CoverageApi> _open(
  WidgetTester t, {
  double scale = 1,
  double width = 360,
}) async {
  t.view.physicalSize = Size(width, 850);
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  final api = _CoverageApi();
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(body: OperationsPanel(api: api)),
    ),
  );
  await t.pumpAndSettle();
  expect(api.requests, isEmpty);
  await _tap(t, find.text('Couverture'));
  return api;
}

Future<void> _tap(WidgetTester t, Finder target) async {
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('Couverture par commune et matière avec petits groupes masqués', (
    t,
  ) async {
    final api = await _open(t, width: 1120);
    expect(api.requests.single, 'admin/coverage');
    expect(find.text('75 % avec résultat'), findsOneWidget);
    expect(find.text('5 sans résultat'), findsOneWidget);
    final selectors = find.byType(DropdownButtonFormField<String>);
    await _tap(t, selectors.first);
    await t.tap(find.text('Cocody').last);
    await t.pumpAndSettle();
    expect(api.requests.last, 'admin/coverage?area=Cocody');
    await _tap(t, selectors.last);
    await t.tap(find.text('Français').last);
    await t.pumpAndSettle();
    expect(
      api.requests.last,
      'admin/coverage?area=Cocody&subject=Fran%C3%A7ais',
    );
    expect(find.text('Pas assez de données'), findsOneWidget);
    expect(find.text('0 % avec résultat'), findsNothing);
    await _tap(t, find.text('Toutes les communes et matières'));
    expect(api.requests.last, 'admin/coverage');
    expect(find.text('5 sans résultat'), findsOneWidget);
  });

  testWidgets('Groupes triés sur petit écran avec texte agrandi', (t) async {
    await _open(t, scale: 2);
    final first = find.text('Cocody · Français');
    await t.scrollUntilVisible(
      first,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await t.pumpAndSettle();
    expect(find.text('4 sans résultat'), findsOneWidget);
    expect(
      t.getTopLeft(first).dy,
      lessThan(t.getTopLeft(find.text('Cocody · Chimie')).dy),
    );
    expect(t.takeException(), isNull);
  });

  testWidgets('Réessai sans réafficher les chiffres précédents', (t) async {
    final api = await _open(t);
    api.fail = true;
    await _tap(t, find.byTooltip('Actualiser'));
    expect(find.text('5 sans résultat'), findsNothing);
    api.fail = false;
    await _tap(t, find.text('Réessayer'));
    expect(find.text('5 sans résultat'), findsOneWidget);
  });
}
