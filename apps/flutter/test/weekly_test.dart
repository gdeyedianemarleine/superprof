import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';
import 'package:minprof/ui.dart';

const price = {'duration': 90, 'travel': 500, 'total': 5000};
const booking = <String, dynamic>{
  'id': 'base',
  'tutor': 'Awa K.',
  'nickname': 'Aya',
  'area': 'Cocody',
  'subject': 'Sciences',
  'price': price,
  'objective': 'Objectif privé',
};
const slots = [
  '2030-01-07T10:00:00+00:00',
  '2030-01-14T10:00:00+00:00',
  '2030-01-21T10:00:00+00:00',
  '2030-01-28T10:00:00+00:00',
];

class _Api extends Api {
  int loads = 0;
  final sent = <Data>[];
  Object? error;
  bool changed = false;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    expect(route, 'bookings/base/weekly');
    if (body == null) {
      loads++;
      return {
        'version': loads,
        'price': {...price, if (changed) 'total': 6500},
        'items': [
          for (final start in slots)
            {
              'start': start,
              'available': start != slots[1],
              'reason': start == slots[1] ? 'Conflit avec un autre cours.' : '',
            },
        ],
      };
    }
    sent.add(body);
    if (error != null) throw error!;
    return {
      'total': body['total'],
      'items': [
        for (final start in body['starts'])
          {
            'id': 'item-$start',
            'start': start,
            'deadline': '2030-01-01T12:00:00Z',
          },
      ],
    };
  }
}

Future<void> _load(WidgetTester t, _Api api, {bool scaled = false}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(360, 800);
  addTearDown(t.view.resetDevicePixelRatio);
  addTearDown(t.view.resetPhysicalSize);
  if (scaled) {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  }
  await t.pumpWidget(
    MaterialApp(
      theme: theme(),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: WeeklyForm(api: api, booking: booking),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'Dates au choix, conflits, devis et envoi des seules dates confirmées',
    (t) async {
      final api = _Api();
      await _load(t, api, scaled: true);
      final choices = find.byType(CheckboxListTile);
      expect(choices, findsNWidgets(4));
      expect(
        t.widgetList<CheckboxListTile>(choices).every((c) => c.value == false),
        isTrue,
      );
      expect(t.widget<CheckboxListTile>(choices.at(1)).onChanged, isNull);
      expect(find.text('Conflit avec un autre cours.'), findsOneWidget);
      await tap(t, choices.at(2));
      await tap(t, choices.at(0));
      expect(find.text('10 000 F CFA'), findsOneWidget);
      await tap(t, find.text('Vérifier la sélection'));
      expect(api.sent, isEmpty);
      expect(find.text('Objectif privé'), findsNothing);
      await tap(t, find.text('Modifier les dates'));
      expect(t.widget<CheckboxListTile>(choices.first).value, isTrue);
      await tap(t, find.text('Vérifier la sélection'));
      await tap(t, find.text('Envoyer les demandes'));
      expect(api.sent.single, {
        'version': 1,
        'starts': [slots[0], slots[2]],
        'total': 10000,
      });
      expect(find.text('Demandes envoyées'), findsOneWidget);
      expect(find.textContaining('Réponse avant le'), findsNWidgets(2));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('Conflit tardif, actualisation obligatoire et choix effacés', (
    t,
  ) async {
    final api = _Api()..error = 'Créneau modifié.';
    await _load(t, api);
    await tap(t, find.byType(CheckboxListTile).first);
    await tap(t, find.text('Vérifier la sélection'));
    await tap(t, find.text('Envoyer la demande'));
    expect(find.text('Créneau modifié.'), findsOneWidget);
    expect(find.text('Envoyer la demande'), findsNothing);
    api.error = null;
    await tap(t, find.text('Actualiser les dates'));
    expect(api.loads, 2);
    expect(
      t
          .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
          .every((c) => c.value == false),
      isTrue,
    );
    expect(api.sent.length, 1);
  });

  testWidgets('Envoi incertain, nouvelle tentative à charge identique', (
    t,
  ) async {
    final api = _Api()..error = TimeoutException('test');
    await _load(t, api);
    await tap(t, find.byType(CheckboxListTile).first);
    await tap(t, find.text('Vérifier la sélection'));
    await tap(t, find.text('Envoyer la demande'));
    expect(find.text('Modifier les dates'), findsNothing);
    api.error = null;
    await tap(t, find.text('Réessayer le même envoi'));
    expect(api.sent.length, 2);
    expect(api.sent.last, api.sent.first);
    expect(find.text('Demandes envoyées'), findsOneWidget);
  });

  testWidgets('Un tarif différent interdit la répétition', (t) async {
    final api = _Api()..changed = true;
    await _load(t, api);
    expect(find.textContaining('Tarif modifié'), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(api.sent, isEmpty);
  });
}
