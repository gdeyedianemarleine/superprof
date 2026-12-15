import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/lesson_clock.dart';

import 'package:minprof/network.dart';

class _Api extends Api {
  final writes = <Data>[];
  int reads = 0;
  bool fail = false;
  Data value = {'state': 'none', 'version': 0, 'minutes': 0};
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    expect(route, 'bookings/a/extension');
    if (body == null) {
      reads++;
      return value;
    }
    writes.add(body);
    if (fail) throw 'Conflit de version';
    value = {
      'state': const {
        'propose': 'pending',
        'accept': 'accepted',
        'decline': 'declined',
        'withdraw': 'withdrawn',
      }[body['action']],
      'version': body['version'] + 1,
      'minutes': body['minutes'] ?? value['minutes'],
    };
    return value;
  }
}

Future<void> tap(WidgetTester t, String text) async {
  final target = find.text(text).last;
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  late Duration now;
  late LessonClocks store;
  setUp(() {
    now = Duration.zero;
    store = LessonClocks(read: () => now);
  });

  Future<void> open(
    WidgetTester t, {
    String lesson = 'a',
    int generation = 1,
  }) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: LessonClock(
              store: store,
              generation: generation,
              lesson: lesson,
              minutes: 60,
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> advance(WidgetTester t, Duration elapsed) async {
    now += elapsed;
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
  }

  testWidgets('Temps de cours à 320 px, pause et reprise sans dérive', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(320, 650));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await open(t);
    await tap(t, 'Démarrer le chronomètre');
    await advance(t, const Duration(minutes: 20));
    await tap(t, 'Faire une pause');
    await advance(t, const Duration(minutes: 10));
    expect(find.text('00:20:00'), findsOneWidget);
    expect(find.text('Pauses (1) · 00:10:00'), findsOneWidget);
    await tap(t, 'Reprendre');
    await advance(t, const Duration(minutes: 42));
    expect(find.text('Dépassement · 00:02:00'), findsOneWidget);
    expect(find.text('01:02:00'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });

  Future<void> extension(
    WidgetTester t,
    _Api api, {
    bool parent = false,
  }) async {
    await t.binding.setSurfaceSize(const Size(320, 690));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                if (!parent)
                  LessonClock(
                    store: store,
                    generation: 1,
                    lesson: 'a',
                    minutes: 60,
                  ),
                LessonExtension(
                  api: api,
                  lesson: 'a',
                  parent: parent,
                  store: store,
                  generation: 1,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> refresh(WidgetTester t) async {
    final target = find.byTooltip('Actualiser la prolongation');
    await t.ensureVisible(target);
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pumpAndSettle();
  }

  testWidgets(
    'Proposition et accord serveur requis pour ajuster le chronomètre à 320 px',
    (t) async {
      final api = _Api();
      await extension(t, api);
      expect(api.reads, 0);
      await tap(t, 'Démarrer le chronomètre');
      await advance(t, const Duration(minutes: 55));
      await tap(t, 'Prolongation sans frais');
      await tap(t, '+10 min');
      await tap(t, 'Proposer 10 min');
      expect(api.writes.single, {
        'action': 'propose',
        'minutes': 10,
        'version': 0,
      });
      expect(find.text('Temps restant · 00:05:00'), findsOneWidget);
      expect(find.text('Accepter'), findsNothing);
      api.value = {'state': 'accepted', 'minutes': 10, 'version': 2};
      await refresh(t);
      expect(find.text('Temps restant · 00:15:00'), findsOneWidget);
      expect(find.textContaining('Durée facturée · 60 min'), findsOneWidget);
      expect(find.textContaining('Proposer '), findsNothing);
      await tap(t, 'Remettre à zéro');
      await tap(t, 'Annuler');
      expect(find.text('Temps restant · 00:15:00'), findsOneWidget);
      await tap(t, 'Remettre à zéro');
      await tap(t, 'Réinitialiser');
      await tap(t, 'Démarrer le chronomètre');
      expect(find.text('Temps restant · 01:10:00'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Parent, annulation puis accord explicite, sans saisie de durée',
    (t) async {
      final api = _Api()
        ..value = {'state': 'pending', 'version': 1, 'minutes': 15};
      await extension(t, api, parent: true);
      await tap(t, 'Prolongation sans frais');
      expect(find.text('Retirer la proposition'), findsNothing);
      await tap(t, 'Accepter');
      await tap(t, 'Annuler');
      expect(api.writes, isEmpty);
      await tap(t, 'Accepter');
      await tap(t, 'Je donne mon accord');
      expect(api.writes.single, {'action': 'accept', 'version': 1});
      expect(
        find.text('Accord du parent enregistré · +15 min'),
        findsOneWidget,
      );
    },
  );

  testWidgets('Refus, retrait et relecture après conflit sans accord fictif', (
    t,
  ) async {
    final api = _Api()
      ..value = {'state': 'pending', 'version': 1, 'minutes': 15};
    await extension(t, api, parent: true);
    await tap(t, 'Prolongation sans frais');
    api.fail = true;
    await tap(t, 'Accepter');
    await tap(t, 'Je donne mon accord');
    expect(find.textContaining('enregistré'), findsNothing);
    expect(find.text('Conflit de version'), findsOneWidget);
    api.fail = false;
    await refresh(t);
    await tap(t, 'Refuser');
    expect(api.writes.last, {'action': 'decline', 'version': 1});
    await extension(t, api);
    await tap(t, 'Prolongation sans frais');
    await tap(t, 'Proposer 5 min');
    await tap(t, 'Retirer la proposition');
    expect(api.writes.last, {'action': 'withdraw', 'version': 3});
    expect(find.text('Proposition retirée'), findsOneWidget);
    api.value = {'state': 'accepted', 'version': 5, 'minutes': 60};
    await refresh(t);
    expect(find.textContaining('Impossible de vérifier'), findsOneWidget);
  });

  testWidgets(
    'Changement de séance et de session, démontage et retour à l’écran',
    (t) async {
      await open(t);
      await tap(t, 'Démarrer le chronomètre');
      await t.pumpWidget(const SizedBox());
      await advance(t, const Duration(minutes: 1));
      await open(t);
      expect(find.text('00:01:00'), findsOneWidget);
      await open(t, lesson: 'b');
      expect(find.text('Démarrer le chronomètre'), findsOneWidget);
      await open(t);
      expect(find.text('00:01:00'), findsOneWidget);
      await open(t, generation: 2);
      expect(find.text('Démarrer le chronomètre'), findsOneWidget);
    },
  );
}
