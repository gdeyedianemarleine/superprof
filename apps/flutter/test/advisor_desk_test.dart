import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/advisor_desk.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  bool configured = true;
  bool fail = false;
  final writes = <Data>[];
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (body != null) writes.add(body);
    if (route == 'admin/advisor') {
      return <String, dynamic>{
        'days': 30,
        'configured': configured,
        'roles': [
          {
            'role': 'teacher',
            'enabled': body?['enabled'] ?? false,
            'version': 1,
            'calls': 3,
            'failures': 1,
            'tokens': 20,
          },
        ],
      };
    }
    expect(route, 'me/advisor');
    if (body != null) {
      if (fail) throw 'Service temporairement indisponible.';
      return <String, dynamic>{'draft': 'Proposition à vérifier'};
    }
    return <String, dynamic>{
      'configured': configured,
      'enabled': true,
      'role': 'teacher',
      'tasks': [
        <String, dynamic>{
          'key': 'report',
          'label': 'Rapport',
          'fields': ['level'],
        },
        <String, dynamic>{
          'key': 'planning',
          'label': 'Planning',
          'fields': ['level'],
        },
      ],
      'fields': [
        <String, dynamic>{
          'key': 'level',
          'label': 'Niveau',
          'choices': ['Primaire', 'Collège'],
        },
      ],
    };
  }
}

Future<void> _tap(WidgetTester t, Finder target) async {
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

Future<void> _open(WidgetTester t, _Api api, {bool manage = false}) async {
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: AdvisorDesk(api: api, manage: manage, initialTask: 'planning'),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  testWidgets('320 px · consentement, erreur, reprise et édition locale', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(320, 680));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final api = _Api()..fail = true;
    await _open(t, api);
    await _tap(t, find.byType(DropdownButtonFormField<String>));
    await _tap(t, find.text('Primaire').last);
    expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    await _tap(t, find.byType(Checkbox));
    await _tap(t, find.text('Préparer un brouillon'));
    expect(find.text('Service temporairement indisponible.'), findsOneWidget);
    expect(t.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);
    expect(api.writes.single, {
      'task': 'planning',
      'answers': {'level': 'Primaire'},
    });
    api.fail = false;
    await _tap(t, find.byType(Checkbox));
    await _tap(t, find.text('Préparer un brouillon'));
    expect(find.text('Proposition à vérifier'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'Une correction privée');
    await _tap(t, find.text('Nouvelle demande'));
    await _tap(t, find.text('Annuler'));
    expect(find.text('Une correction privée'), findsOneWidget);
    expect(api.writes.length, 2);
    expect(t.takeException(), isNull);
  });
  testWidgets('Aucune offre fictive si service absent', (t) async {
    final api = _Api()..configured = false;
    await _open(t, api);
    expect(find.text('Service à configurer'), findsOneWidget);
    expect(find.byType(Checkbox), findsNothing);
    expect(api.writes, isEmpty);
  });
  testWidgets('Activation explicite du rôle uniquement après confirmation', (
    t,
  ) async {
    final api = _Api();
    await _open(t, api, manage: true);
    await _tap(t, find.byType(Switch));
    expect(api.writes, isEmpty);
    await _tap(t, find.text('Activer'));
    expect(api.writes.single, {
      'role': 'teacher',
      'enabled': true,
      'version': 1,
    });
    expect(find.text('Jetons · 20'), findsOneWidget);
  });
}
