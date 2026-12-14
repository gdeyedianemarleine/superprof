import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';

Data confirmed() => {
  'state': 'Confirmée',
  'subject': 'Français',
  'tutor': 'Awa K.',
  'area': 'Cocody',
  'start': DateTime.now()
      .toUtc()
      .add(const Duration(hours: 2))
      .toIso8601String(),
  'price': {'duration': 60, 'total': 5000},
  'can_contact': true,
  'can_request_online': true,
  'can_reply_online': false,
  'online_request': '',
};

Future<void> launch(
  WidgetTester t,
  Widget child, {
  void Function(bool?)? result,
}) async {
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (ctx) => TextButton(
            onPressed: () async {
              final value = await showModalBottomSheet<bool>(
                context: ctx,
                isScrollControlled: true,
                builder: (_) => SingleChildScrollView(child: child),
              );
              result?.call(value);
            },
            child: const Text('Consulter'),
          ),
        ),
      ),
    ),
  );
}

Future<void> tap(WidgetTester t, String label) async {
  await t.tap(find.text(label));
  await t.pumpAndSettle();
}

void main() {
  test(
    'Coordonnées et demande selon le rôle, la séance et les autorisations',
    () {
      final parent = AppState()..me = {'role': 'parent'};
      final teacher = AppState()..me = {'role': 'teacher'};
      final b = confirmed();
      expect(parent.possible(b), containsAll(['contact', 'online_request']));
      for (final state in ['En route', 'Sur place', 'En cours']) {
        final actions = parent.possible({...b, 'state': state});
        expect(actions, contains('contact'));
        expect(actions, isNot(contains('online_request')));
      }
      for (final invalid in [
        {...b, 'blocked': true},
        {...b, 'state': 'Annulée'},
        {...b, 'state': 'En revue'},
        {...b, 'can_contact': false, 'can_request_online': false},
      ]) {
        expect(parent.possible(invalid), isNot(contains('contact')));
        expect(parent.possible(invalid), isNot(contains('online_request')));
      }
      expect(teacher.possible(b), isNot(contains('contact')));
      expect(teacher.possible(b), isNot(contains('online_request')));
      b.addAll({
        'online_request': 'requested',
        'can_request_online': false,
        'can_reply_online': true,
      });
      expect(teacher.possible(b), contains('online_reply'));
      expect(parent.possible(b), isNot(contains('online_reply')));
      expect(parent.possible(b), contains('online_withdraw'));
      b['online_request'] = 'interested';
      expect(parent.possible(b), contains('online_withdraw'));
      expect(teacher.possible(b), isNot(contains('online_reply')));
      b['start'] = '2020-01-01T00:00:00Z';
      expect(parent.possible(b), isNot(contains('online_withdraw')));
    },
  );

  testWidgets('La séance reste à domicile après accord de principe', (t) async {
    final parent = AppState()..me = {'role': 'parent'};
    final b = confirmed()
      ..addAll({'online_request': 'interested', 'can_request_online': false});
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: parent.lessonCard(b, false)),
        ),
      ),
    );
    expect(find.text('À domicile'), findsOneWidget);
    expect(find.textContaining('Accord de principe'), findsOneWidget);
    expect(find.textContaining('visioconférence'), findsOneWidget);
    expect(find.text(actionName('online_withdraw')), findsOneWidget);
  });

  testWidgets('La réponse distingue refus, accord et abandon', (t) async {
    final values = <bool?>[];
    await launch(
      t,
      const OnlineRequestChoice(action: 'online_reply'),
      result: values.add,
    );
    for (final label in [
      'Refuser le cours en ligne',
      'Donner mon accord de principe',
      'Annuler',
    ]) {
      await tap(t, 'Consulter');
      await tap(t, label);
    }
    expect(values, [false, true, null]);
  });

  testWidgets(
    'Lecture explicite sans conservation, fermeture après une minute',
    (t) async {
      var reads = 0;
      await launch(
        t,
        TutorContact(
          load: () async {
            reads++;
            return {'name': 'Nom privé $reads', 'phone': 'Numéro privé'};
          },
        ),
      );
      expect(reads, 0);
      await tap(t, 'Consulter');
      expect(find.text('Nom privé 1'), findsOneWidget);
      await tap(t, 'Fermer les coordonnées');
      expect(find.text('Numéro privé', skipOffstage: false), findsNothing);
      await tap(t, 'Consulter');
      expect(find.text('Nom privé 2'), findsOneWidget);
      await t.pump(const Duration(minutes: 1));
      await t.pumpAndSettle();
      expect(find.text('Numéro privé', skipOffstage: false), findsNothing);
      await tap(t, 'Consulter');
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pumpAndSettle();
      expect(find.text('Numéro privé', skipOffstage: false), findsNothing);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    },
  );

  testWidgets('Session expirée signalée sans afficher de données', (t) async {
    final results = <bool?>[];
    await launch(
      t,
      TutorContact(load: () async => throw SessionExpired()),
      result: results.add,
    );
    await tap(t, 'Consulter');
    expect(results, [true]);
  });
}
