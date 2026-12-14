import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';

final _future = DateTime.now().toUtc().year + 2;

Data _lesson({String? author, bool reply = false}) => {
  'state': 'Confirmée',
  'subject': 'Français',
  'version': 6,
  'start': DateTime.utc(_future, 3, 4, 12).toIso8601String(),
  'price': {'total': 6000, 'duration': 90},
  if (author != null)
    'reschedule': {
      'start': DateTime.utc(_future, 3, 7, 16).toIso8601String(),
      'author': author,
      'can_reply': reply,
    },
};

Future<void> _tap(WidgetTester t, String text) async {
  final target = find.text(text);
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

Future<void> _open(
  WidgetTester t,
  String action,
  Future<void> Function(Data) submit,
) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(360, 800);
  t.platformDispatcher.textScaleFactorTestValue = 2;
  addTearDown(t.view.resetDevicePixelRatio);
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (ctx) => TextButton(
            onPressed: () => showModalBottomSheet<String>(
              context: ctx,
              isScrollControlled: true,
              builder: (_) => RescheduleForm(
                booking: _lesson(
                  author: action == 'propose' ? null : 'parent',
                  reply: action != 'withdraw',
                ),
                action: action,
                submit: submit,
              ),
            ),
            child: const Text('Ouvrir'),
          ),
        ),
      ),
    ),
  );
  await _tap(t, 'Ouvrir');
}

void main() {
  testWidgets(
    'Seul le destinataire répond, seul l’auteur retire, séance bloquée protégée',
    (t) async {
      final state = AppState();
      Future<void> render(String role, Data b) async {
        state.me = {'role': role};
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(body: Column(children: state.rescheduleControls(b))),
          ),
        );
      }

      for (final role in ['parent', 'teacher']) {
        await render(role, _lesson());
        expect(find.text('Proposer un report'), findsOneWidget);
        await render(role, _lesson(author: role));
        expect(find.text('Retirer ma proposition'), findsOneWidget);
        expect(find.text('Accepter le report'), findsNothing);
        await render(
          role,
          _lesson(author: role == 'parent' ? 'teacher' : 'parent', reply: true),
        );
        expect(find.text('Retirer ma proposition'), findsNothing);
        expect(find.text('Accepter le report'), findsOneWidget);
        expect(find.text('Refuser le report'), findsOneWidget);
        expect(find.textContaining('04/03/$_future à 12:00'), findsWidgets);
      }
      expect(
        state.rescheduleControls({..._lesson(), 'blocked': true}),
        isEmpty,
      );
      expect(
        state.rescheduleControls({..._lesson(), 'state': 'En route'}),
        isEmpty,
      );
      expect(
        state.rescheduleControls({
          ..._lesson(),
          'start': '2000-01-01T12:00:00Z',
        }),
        isEmpty,
      );
      final expired = _lesson(author: 'teacher');
      expired['reschedule']['start'] = '2000-01-01T12:00:00Z';
      await render('parent', expired);
      expect(find.text('Proposer un report'), findsOneWidget);
      await render('support', _lesson());
      expect(find.text('Proposer un report'), findsNothing);
    },
  );

  testWidgets('UTC Abidjan, validation, maintien de la saisie après conflit', (
    t,
  ) async {
    final posts = <Data>[];
    await _open(t, 'propose', (data) async {
      posts.add(data);
      throw 'Créneau indisponible.';
    });
    const send = 'Envoyer la proposition';
    await t.enterText(find.byType(TextField).last, '12:00');
    await _tap(t, send);
    expect(find.textContaining('horaire futur différent'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, '30/02/$_future');
    await _tap(t, send);
    expect(posts, isEmpty);
    await t.enterText(find.byType(TextField).first, '06/03/$_future');
    await t.enterText(find.byType(TextField).last, '17:15');
    await _tap(t, send);
    expect(posts.single, {
      'action': 'propose',
      'version': 6,
      'start': DateTime.utc(_future, 3, 6, 17, 15).toIso8601String(),
    });
    expect(find.text('Créneau indisponible.'), findsOneWidget);
    expect(find.text('17:15'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  for (final action in ['accept', 'decline', 'withdraw']) {
    testWidgets('Confirmation explicite avant $action sans date transmise', (
      t,
    ) async {
      final posts = <Data>[];
      await _open(t, action, (data) async => posts.add(data));
      expect(find.textContaining('07/03/$_future à 16:00'), findsOneWidget);
      expect(find.textContaining('04/03/$_future à 12:00'), findsOneWidget);
      expect(posts, isEmpty);
      await _tap(t, 'Confirmer');
      expect(posts.single, {'version': 6, 'action': action});
      expect(find.byType(RescheduleForm), findsNothing);
    });
  }
}
