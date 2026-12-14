import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';

Data lesson(String state) => {
  'subject': 'Français',
  'tutor': 'Awa K.',
  'area': 'Yopougon',
  'state': state,
  'start': DateTime.now()
      .toUtc()
      .subtract(const Duration(minutes: 16))
      .toIso8601String(),
  'price': {'duration': 60, 'total': 5000},
};

Future<void> tap(WidgetTester t, String label) async {
  final target = find.text(label);
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

Future<void> render(WidgetTester t, Widget child) async {
  t.view.physicalSize = const Size(360, 800);
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = 2;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
}

void main() {
  test('Absence après 15 minutes en état autorisé uniquement', () {
    final state = AppState()..me = {'role': 'parent'};
    for (final s in ['Confirmée', 'Sur place']) {
      final b = lesson(s);
      expect(state.possible(b), contains('absence'));
      b['start'] = DateTime.now()
          .toUtc()
          .subtract(const Duration(minutes: 14))
          .toIso8601String();
      expect(state.possible(b), isNot(contains('absence')));
    }
    expect(state.possible(lesson('En route')), isNot(contains('absence')));
    expect(state.possible(lesson('Annulée')), isNot(contains('absence')));
  });
  for (final (action, label) in [
    ('cancel', 'Confirmer l’annulation'),
    ('absence', 'Déclarer l’absence'),
    ('absence_reply', 'Envoyer ma réponse'),
  ]) {
    testWidgets('$action avec information financière et motif obligatoire', (
      t,
    ) async {
      final submits = <Data>[];
      await render(
        t,
        LessonForm(
          booking: lesson('Confirmée'),
          action: action,
          submit: (data) async {
            submits.add(data);
            throw 'Connexion interrompue';
          },
        ),
      );
      expect(
        find.text(
          action == 'cancel'
              ? 'Frais d’annulation · 0 F CFA'
              : 'Aucun débit automatique',
        ),
        findsOneWidget,
      );
      await tap(t, label);
      expect(submits, isEmpty);
      expect(find.text('Champ requis'), findsOneWidget);
      await t.enterText(find.byType(TextFormField), '  Trajet interrompu  ');
      await tap(t, label);
      expect(submits, [
        {'reason': 'Trajet interrompu'},
      ]);
      expect(find.text('Connexion interrompue'), findsOneWidget);
    });
  }

  testWidgets('Annulation visible, motif réservé à son auteur', (t) async {
    final state = AppState()..me = {'role': 'teacher'};
    final b = lesson('Annulée')
      ..addAll({'cancelled_by': 'teacher', 'cancel_reason': 'Indisponible'});
    await render(t, state.lessonCard(b, false));
    expect(find.text('Annulation par l’enseignant'), findsOneWidget);
    expect(find.text('Votre motif · Indisponible'), findsOneWidget);
    state.me = {'role': 'parent'};
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: state.lessonCard(b, false)),
        ),
      ),
    );
    expect(find.textContaining('Indisponible'), findsNothing);
  });
  testWidgets('Réponse unique et suspension du paiement jusqu’à clôture', (
    t,
  ) async {
    final state = AppState()..me = {'role': 'teacher'};
    final absence = {
      'author': 'parent',
      'state': 'Ouvert',
      'can_reply': true,
      'reason': 'Privé',
      'reply': '',
    };
    final b = lesson('Terminée')
      ..addAll({'absence': absence, 'payment': 'Déclaré payé'});
    await render(t, state.lessonCard(b, false));
    expect(find.text('Répondre à la déclaration'), findsOneWidget);
    expect(find.textContaining('Privé'), findsNothing);
    expect(state.possible(b), isNot(contains('received')));
    absence['can_reply'] = false;
    expect(state.possible(b), isNot(contains('absence_reply')));
    expect(
      state.possible({...b, 'state': 'Confirmée'}),
      isNot(contains('absence')),
    );
    absence['state'] = 'Clôturé';
    expect(state.possible(b), contains('received'));
    state.me = {'role': 'parent'};
    b['payment'] = '';
    expect(state.possible(b), contains('paid'));
    absence['state'] = 'Ouvert';
    expect(state.possible(b), isNot(contains('paid')));
  });
}
