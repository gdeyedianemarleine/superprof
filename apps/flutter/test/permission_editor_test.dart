import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/operations.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  final changes = <Data>[];
  bool stale = false;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (route.startsWith('admin/accounts?'))
      return {
        'total': 2,
        'page': 1,
        'pages': 1,
        'items': [
          {
            'id': 'abcde123',
            'roles': ['support', 'verifier'],
            'active': true,
            'sessions': 1,
            'version': 1,
          },
          {
            'id': 'ffffffff',
            'roles': ['parent'],
            'active': true,
            'sessions': 1,
            'version': 3,
          },
        ],
      };
    if (route != 'admin/accounts/abcde123/permissions')
      throw 'Route inattendue';
    if (body != null) {
      changes.add(body);
      if (stale) throw 'Compte modifié. Actualisez la liste.';
    }
    return {
      'roles': ['support', 'verifier'],
      'version': 4,
      'denied': ['documents'],
      'capabilities': [
        {'key': 'tickets', 'role': 'support', 'label': 'Traiter les tickets'},
        {
          'key': 'documents',
          'role': 'verifier',
          'label': 'Consulter les documents',
        },
      ],
    };
  }
}

Future<void> tap(WidgetTester t, String label) async {
  final target = find.text(label);
  if (target.evaluate().isEmpty)
    await t.scrollUntilVisible(
      target,
      250,
      scrollable: find.byType(Scrollable).first,
    );
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

Future<_Api> _open(WidgetTester t, {double width = 360}) async {
  t.view.physicalSize = Size(width, 850);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final api = _Api();
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: OperationsPanel(api: api, initialSection: 'users'),
      ),
    ),
  );
  await t.pumpAndSettle();
  await tap(t, 'Gérer les permissions');
  return api;
}

void main() {
  testWidgets(
    'Droits des agents sur téléphone, motif obligatoire et version de la dernière lecture',
    (t) async {
      final api = await _open(t);
      expect(
        t
            .widget<CheckboxListTile>(find.byKey(const ValueKey('documents')))
            .value,
        isFalse,
      );
      await tap(t, 'Traiter les tickets');
      await tap(t, 'Consulter les documents');
      await tap(t, 'Vérifier les changements');
      expect(find.text('Retirer · Traiter les tickets'), findsOneWidget);
      expect(find.text('Rétablir · Consulter les documents'), findsOneWidget);
      await tap(t, 'Confirmer');
      expect(api.changes, isEmpty);
      await t.enterText(find.byType(TextFormField), '  Nouvelle affectation  ');
      await tap(t, 'Confirmer');
      expect(api.changes, [
        {
          'version': 4,
          'denied': ['tickets'],
          'reason': 'Nouvelle affectation',
        },
      ]);
      expect(find.textContaining('Permissions enregistrées'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('Annulation sans envoi et refus de modification concurrente', (
    t,
  ) async {
    final api = await _open(t, width: 1200);
    await tap(t, 'Traiter les tickets');
    await tap(t, 'Vérifier les changements');
    await tap(t, 'Annuler');
    expect(api.changes, isEmpty);
    api.stale = true;
    await tap(t, 'Vérifier les changements');
    await t.enterText(find.byType(TextFormField), 'Changement de mission');
    await tap(t, 'Confirmer');
    expect(find.text('Compte modifié. Actualisez la liste.'), findsOneWidget);
    expect(api.changes.single['denied'], ['documents', 'tickets']);
    expect(find.textContaining('Permissions enregistrées'), findsNothing);
  });
}
