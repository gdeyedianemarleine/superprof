import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/booking/quick_replies.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';

class _ChatApi extends Api {
  final writes = <Data>[];
  int reads = 0;

  @override
  Future<dynamic> call(String path, [Data? body, String? method]) async {
    if (body != null) writes.add({'route': path, ...body});
    if (path == 'me') {
      return {
        'role': 'parent',
        'name': 'Parent',
        'subjects': ['Français'],
      };
    }
    if (path == 'bookings/lesson/messages') reads++;
    return [];
  }
}

Future<void> tap(WidgetTester t, String label) async {
  final target = find.text(label);
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

Future<void> open(
  WidgetTester t, {
  bool parent = true,
  bool english = false,
  String state = 'Confirmée',
  required Future<void> Function(String) send,
  void Function(String?)? onClose,
}) async {
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              final result = await showModalBottomSheet<String>(
                isScrollControlled: true,
                context: context,
                builder: (_) => SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: QuickMessageForm(
                    parent: parent,
                    english: english,
                    state: state,
                    send: send,
                  ),
                ),
              );
              onClose?.call(result);
            },
            child: const Text('Écrire'),
          ),
        ),
      ),
    ),
  );
  await tap(t, 'Écrire');
}

String draft(WidgetTester t) =>
    t.widget<TextFormField>(find.byType(TextFormField)).controller!.text;

void main() {
  testWidgets(
    'Discussion liée à la séance et envoi par API après confirmation',
    (t) async {
      final api = _ChatApi();
      await t.pumpWidget(
        ProviderScope(
          overrides: [transport.overrideWithValue(api)],
          child: const Minprof(),
        ),
      );
      await t.pumpAndSettle();
      final app = t.state<AppState>(find.byType(Shell));
      final lesson = <String, dynamic>{
        'id': 'lesson',
        'version': 3,
        'state': 'En attente',
      };
      await app.act({...lesson, 'blocked': true}, 'chat');
      await app.act({...lesson, 'state': 'En revue'}, 'message');
      expect(api.reads, 0);
      expect(find.byType(QuickMessageForm), findsNothing);
      final flow = app.act(lesson, 'chat');
      await t.pumpAndSettle();
      expect(api.reads, 1);
      await tap(t, 'Écrire');
      const question = 'Le créneau proposé vous convient-il ?';
      await tap(t, question);
      expect(api.writes, isEmpty);
      await tap(t, 'Envoyer');
      await flow;
      expect(api.writes, [
        {
          'route': 'bookings/lesson/actions',
          'action': 'message',
          'text': question,
          'version': 3,
        },
      ]);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('Le parent prépare et modifie sa réponse avant un envoi unique', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final delivered = <String>[];
    final pending = Completer<void>();
    String? outcome;
    await open(
      t,
      send: (message) {
        delivered.add(message);
        return pending.future;
      },
      onClose: (result) => outcome = result,
    );
    expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    const choice = 'Quel matériel faut-il préparer ?';
    await t.enterText(find.byType(TextFormField), 'Bonjour.');
    await tap(t, choice);
    expect(draft(t), 'Bonjour. $choice');
    await tap(t, 'Merci pour votre message.');
    expect(draft(t), 'Bonjour. $choice Merci pour votre message.');
    expect(delivered, isEmpty);
    await t.enterText(
      find.byType(TextFormField),
      '  Bonjour, faut-il un cahier ? ',
    );
    final submit = find.text('Envoyer');
    await t.ensureVisible(submit);
    await t.pumpAndSettle();
    await t.tap(submit);
    await t.tap(submit);
    await t.pump();
    expect(delivered, ['Bonjour, faut-il un cahier ?']);
    expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    pending.complete();
    await t.pumpAndSettle();
    expect(find.byType(QuickMessageForm), findsNothing);
    expect(outcome, 'sent');
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'Le répétiteur conserve son brouillon en cas de refus et le perd à la fermeture',
    (t) async {
      final delivered = <String>[];
      await open(
        t,
        parent: false,
        send: (message) async {
          delivered.add(message);
          throw 'Envoi refusé.';
        },
      );
      const choice = 'Merci de préparer le cahier et les exercices récents.';
      await tap(t, choice);
      expect(delivered, isEmpty);
      await tap(t, 'Envoyer');
      expect(delivered, [choice]);
      expect(find.text('Envoi refusé.'), findsOneWidget);
      expect(draft(t), choice);
      Navigator.pop(t.element(find.byType(QuickMessageForm)));
      await t.pumpAndSettle();
      await tap(t, 'Écrire');
      expect(draft(t), isEmpty);
      expect(delivered, [choice]);
    },
  );

  testWidgets(
    'Les coordonnées sont refusées et une suggestion trop longue préserve le brouillon',
    (t) async {
      final delivered = <String>[];
      await open(
        t,
        state: 'Terminée',
        send: (message) async => delivered.add(message),
      );
      for (final text in [
        '01 23 45 67 89',
        'test@example.org',
        'https://example.org',
      ]) {
        await t.enterText(find.byType(TextFormField), text);
        await tap(t, 'Envoyer');
        expect(find.textContaining('retirez les coordonnées'), findsOneWidget);
      }
      final full = 'a' * 1500;
      await t.enterText(find.byType(TextFormField), full);
      await tap(t, 'Que faut-il revoir avant la prochaine séance ?');
      expect(draft(t), full);
      expect(find.textContaining('dépasse'), findsOneWidget);
      expect(delivered, isEmpty);
    },
  );

  testWidgets('La discussion suspendue ne permet aucun envoi', (t) async {
    await open(
      t,
      state: 'En revue',
      send: (_) async => fail('Discussion suspendue'),
    );
    expect(find.byType(TextFormField), findsNothing);
    expect(find.byType(OutlinedButton), findsNothing);
    expect(find.text('Envoyer'), findsNothing);
  });

  testWidgets(
    'Réponse en anglais adaptée au trajet et remontée de session expirée',
    (t) async {
      String? outcome;
      await open(
        t,
        english: true,
        state: 'En route',
        send: (_) async => throw SessionExpired(),
        onClose: (result) => outcome = result,
      );
      await tap(t, 'When do you expect to arrive?');
      await tap(t, 'Send');
      expect(outcome, 'expired');
      expect(find.byType(QuickMessageForm), findsNothing);
    },
  );
}
