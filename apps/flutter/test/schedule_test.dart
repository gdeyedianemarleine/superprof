import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/schedule.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  Data? body;
  bool conflict = false;
  @override
  Future<dynamic> call(String route, [Data? data, String? method]) async {
    if (route == 'me') return {'calendar': {}, 'calendar_version': 8};
    expect(route, 'me/calendar');
    expect(method, 'PUT');
    if (conflict) throw 'Agenda modifié.';
    body = data;
    return {'version': 8};
  }
}

void main() {
  Future<void> tap(WidgetTester t, String text) async {
    final target = find.text(text).first;
    await t.ensureVisible(target);
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pumpAndSettle();
  }

  Future<_Api> open(WidgetTester t, {int width = 360}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width.toDouble(), 844);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    final api = _Api();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => editSchedule(ctx, api, {
                'calendar_version': 7,
                'calendar': {
                  '0': [
                    [480, 600],
                  ],
                  '2027-03-02': [],
                },
              }),
              child: const Text('Ouvrir'),
            ),
          ),
        ),
      ),
    );
    await tap(t, 'Ouvrir');
    return api;
  }

  Future<void> input(WidgetTester t, String a, String b) async {
    await t.enterText(find.byType(TextFormField).first, a);
    await t.enterText(find.byType(TextFormField).last, b);
    await tap(t, 'Valider la plage');
  }

  testWidgets('Validation, chevauchement, fusion et pauses', (t) async {
    final api = await open(t);
    await tap(t, 'Ajouter une plage');
    await input(t, '09:00', '08:00');
    expect(find.textContaining('fin après'), findsOneWidget);
    await input(t, '09:00', '11:00');
    expect(find.textContaining('Chevauchement'), findsOneWidget);
    await input(t, '10:00', '12:00');
    await tap(t, 'Ajouter une plage');
    await input(t, '14:00', '17:00');
    await tap(t, 'Enregistrer l’agenda');
    expect(api.body, {
      'version': 7,
      'calendar': {
        '0': [
          [480, 720],
          [840, 1020],
        ],
        '2027-03-02': [],
      },
    });
  });
  testWidgets('Exception supprimée et jour fermé', (t) async {
    final api = await open(t, width: 1200);
    await tap(t, 'Fermer cette journée');
    await tap(t, 'Mardi 02/03/2027');
    await tap(t, 'Supprimer cette exception');
    await tap(t, 'Enregistrer l’agenda');
    expect(api.body?['calendar'], {'0': []});
  });
  testWidgets('Conflit puis rechargement explicite', (t) async {
    final api = await open(t);
    api.conflict = true;
    await tap(t, 'Fermer cette journée');
    await tap(t, 'Enregistrer l’agenda');
    expect(find.text('Agenda modifié.'), findsOneWidget);
    await tap(t, 'Recharger l’agenda');
    await tap(t, 'Abandonner');
    expect(find.text('Agenda modifié.'), findsNothing);
    expect(api.body, isNull);
  });
}
