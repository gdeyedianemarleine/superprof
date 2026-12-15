import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/operations.dart';
import 'package:minprof/network.dart';

class _AdminApi extends Api {
  bool active = true;
  Data? change;
  String path = '';
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    path = route;
    if (route == 'admin/subjects/abc') {
      change = body!;
      active = change!['active'];
      return {};
    }
    if (route == 'admin/subjects')
      return [
        {'id': 'abc', 'active': active, 'title': 'Mathématiques', 'version': 6},
      ];
    if (route.startsWith('admin/audit')) {
      return {
        'items': [
          {
            'created': '2026-12-13T15:05:00Z',
            'agent': 'Aminata N.',
            'operation': 'Matière désactivée',
          },
        ],
        'agents': [
          {'id': 'a1', 'name': 'Aminata N.'},
        ],
        'operations': ['Matière désactivée'],
        'truncated': false,
      };
    }
    throw 'Route inattendue';
  }
}

void main() {
  Future<_AdminApi> launch(WidgetTester t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 800);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    final api = _AdminApi();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: OperationsPanel(api: api)),
      ),
    );
    await t.pumpAndSettle();
    return api;
  }

  Future<void> tap(WidgetTester t, String text) async {
    await t.tap(find.text(text).last);
    await t.pumpAndSettle();
  }

  testWidgets('Catalogue mobile · annulation et validation versionnée', (
    t,
  ) async {
    final api = await launch(t);
    await tap(t, 'Désactiver');
    await tap(t, 'Annuler');
    expect(api.change, isNull);
    await tap(t, 'Désactiver');
    await tap(t, 'Confirmer');
    expect(api.change, {'version': 6, 'active': false});
    expect(find.text('Réactiver'), findsOneWidget);
  });
  testWidgets('Recherche et état du catalogue sans mutation', (t) async {
    final api = await launch(t);
    await tap(t, 'Catalogue');
    await t.enterText(find.byType(TextFormField), 'PHYSIQUE');
    await t.pumpAndSettle();
    expect(find.text('Mathématiques'), findsNothing);
    await t.enterText(find.byType(TextFormField), 'Math');
    await t.pumpAndSettle();
    expect(find.text('Mathématiques'), findsOneWidget);
    await tap(t, 'Inactives');
    expect(find.text('Aucune matière pour ces critères.'), findsOneWidget);
    expect(api.change, isNull);
  });
  testWidgets('Journal mobile · filtrer par agent puis réinitialiser', (
    t,
  ) async {
    final api = await launch(t);
    await tap(t, 'Journal');
    expect(api.path, 'admin/audit');
    await t.tap(find.byType(DropdownButtonFormField<String>).first);
    await t.pumpAndSettle();
    await tap(t, 'Aminata N.');
    expect(api.path, 'admin/audit?agent=a1');
    await tap(t, 'Réinitialiser');
    expect(api.path, 'admin/audit');
  });
}
