import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/operations.dart';
import 'package:minprof/network.dart';

class _Admin extends Api {
  final commands = <Data>[];
  String path = '';
  bool refuse = false, fake = false;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    path = route;
    if (route == 'admin/subjects') return [];
    if (route.startsWith('admin/finance?'))
      return {
        'start': '2026-01-01',
        'end': '2026-01-30',
        'fixture': fake,
        'page': 1,
        'pages': 1,
        'count': 1,
        'alerts': ['worker', 'stream'],
        'overview': {'parents': 42, 'completed': 1},
        'totals': {
          for (final state in [
            'due',
            'declared',
            'confirmed',
            'jeko',
            'pending',
            'disputed',
            'review',
          ])
            state: {
              'amount': state == 'due' ? 5000 : 0,
              'count': state == 'due' ? 1 : 0,
            },
        },
        'items': [
          {
            'status': 'due',
            'amount': 5000,
            'date': '2026-01-01',
            'ref': 'A10B',
          },
        ],
      };
    if (route.startsWith('admin/accounts?'))
      return {
        'total': 2,
        'page': 1,
        'pages': 1,
        'items': [
          if (!route.contains('scope='))
            {
              'id': 'abcdef01-1234',
              'roles': ['parent'],
              'active': true,
              'sessions': 0,
              'version': 5,
            },
          {
            'id': 'abcdef02-1234',
            'roles': ['support', if (route.contains('scope=dual')) 'verifier'],
            'active': true,
            'sessions': 1,
            'version': 2,
          },
        ],
      };
    if (route.endsWith('/sessions'))
      return {
        'items': <Data>[
          {
            'reference': 'session-ref',
            'role': 'support',
            'created': '2026-01-24T11:30:00Z',
            'expires': '2026-01-25T11:30:00Z',
          },
        ],
        'more': false,
      };
    if (route.endsWith('/history')) {
      return [
        {
          'agent': 'Administration · abcdef09',
          'created': '2026-01-24T11:30:00Z',
          'operation': 'Accès vérification accordé',
        },
      ];
    }
    if (route.endsWith('/actions')) {
      commands.add({'path': route, ...body!});
      if (refuse) throw 'Compte modifié. Actualisez la liste.';
      return {};
    }
    throw 'Route inattendue';
  }
}

Future<_Admin> _open(
  WidgetTester t, {
  double scale = 1,
  double width = 360,
}) async {
  t.view.physicalSize = Size(width, 840);
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  final api = _Admin();
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(body: OperationsPanel(api: api)),
    ),
  );
  await t.pumpAndSettle();
  return api;
}

Future<void> tap(WidgetTester t, String label) async {
  final target = find.text(label);
  if (target.evaluate().isEmpty)
    await t.scrollUntilVisible(
      target,
      300,
      scrollable: find.byType(Scrollable).first,
    );
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('Équipe, cumul de rôles et historique en lecture seule', (
    t,
  ) async {
    final api = await _open(t);
    await tap(t, 'Équipe');
    expect(api.path, 'admin/accounts?page=1&scope=staff');
    await tap(t, 'Deux rôles');
    expect(api.path, 'admin/accounts?page=1&scope=dual');
    await tap(t, 'Historique des accès');
    expect(find.text('Accès vérification accordé'), findsOneWidget);
    expect(api.commands, isEmpty);
    await tap(t, 'Fermer');
  });
  testWidgets('Les statistiques de simulation restent invisibles', (t) async {
    final api = await _open(t);
    api.fake = true;
    await tap(t, 'Finances');
    expect(find.textContaining('Chargement impossible'), findsOneWidget);
    expect(find.textContaining('A10B'), findsNothing);
  });
  testWidgets('Synthèse et détail financier à 360 px, texte doublé', (t) async {
    final api = await _open(t, scale: 2);
    expect(api.path, 'admin/finance?page=1');
    await t.scrollUntilVisible(
      find.text('Alertes techniques'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('Aucune purge'), findsOneWidget);
    expect(find.textContaining('Interruption du flux'), findsOneWidget);
    await tap(t, 'Finances');
    expect(find.text('Règlements des séances terminées'), findsOneWidget);
    await t.scrollUntilVisible(
      find.textContaining('A10B'),
      350,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Reste à régler (1)'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'Attribution interne motivée et versionnée, sans promotion de parent',
    (t) async {
      final api = await _open(t, width: 1100);
      await tap(t, 'Utilisateurs');
      expect(api.path, 'admin/accounts?page=1');
      expect(find.text('Ajouter le rôle Vérification'), findsOneWidget);
      expect(find.text('Ajouter le rôle Assistance'), findsNothing);
      expect(find.textContaining('Retirer le rôle'), findsNothing);
      await tap(t, 'Ajouter le rôle Vérification');
      await tap(t, 'Confirmer');
      expect(api.commands, isEmpty);
      await t.enterText(
        find.byType(TextFormField),
        ' Mission de vérification ',
      );
      await tap(t, 'Confirmer');
      expect(api.commands, [
        {
          'path': 'admin/accounts/abcdef02-1234/actions',
          'reason': 'Mission de vérification',
          'action': 'grant',
          'role': 'verifier',
          'version': 2,
        },
      ]);
      expect(api.path, 'admin/accounts?page=1');
    },
  );
  testWidgets('Révocation individuelle motivée sans modifier les rôles', (
    t,
  ) async {
    final api = await _open(t, width: 1100);
    await tap(t, 'Utilisateurs');
    await tap(t, 'Sessions en cours');
    await tap(t, 'Fermer cette session');
    expect(find.textContaining('Seule cette session'), findsOneWidget);
    await t.enterText(find.byType(TextFormField), 'Appareil déclaré perdu');
    await tap(t, 'Confirmer');
    expect(api.commands.single, {
      'path': 'admin/accounts/abcdef02-1234/actions',
      'action': 'revoke_one',
      'version': 2,
      'session': 'session-ref',
      'reason': 'Appareil déclaré perdu',
    });
  });
  testWidgets('Recherche par référence et échec de révocation sur mobile', (
    t,
  ) async {
    final api = await _open(t);
    await tap(t, 'Utilisateurs');
    await t.enterText(find.byType(TextField), 'ABCD');
    await tap(t, 'Rechercher');
    expect(api.path, 'admin/accounts?page=1&q=abcd');
    await tap(t, 'Révoquer les sessions');
    api.refuse = true;
    await t.enterText(find.byType(TextFormField), 'Session inconnue');
    await tap(t, 'Confirmer');
    expect(find.text('Compte modifié. Actualisez la liste.'), findsOneWidget);
    expect(find.text('Session inconnue'), findsOneWidget);
    await tap(t, 'Annuler');
    expect(api.commands.single['action'], 'revoke');
  });
}
