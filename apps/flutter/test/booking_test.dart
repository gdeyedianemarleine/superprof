import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';

final lesson = <String, dynamic>{
  'subject': 'Mathématiques',
  'objective': 'Additionner deux fractions',
  'price': {'duration': 90},
  'exercise': '1/3 + 1/3',
};
Future<void> openForm(
  WidgetTester tester,
  String action,
  Future<void> Function(Data d) submit,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (ctx) => TextButton(
            onPressed: () => showModalBottomSheet<bool>(
              context: ctx,
              isScrollControlled: true,
              builder: (_) => SingleChildScrollView(
                child: LessonForm(
                  action: action,
                  booking: lesson,
                  submit: submit,
                ),
              ),
            ),
            child: const Text('Ouvrir'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Ouvrir'));
  await tester.pumpAndSettle();
}

Future<void> press(WidgetTester tester, String title) async {
  final target = find.text(title);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Séance en revue, dossier visible et commandes masquées', (
    t,
  ) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final state = AppState()..me = {'role': 'parent'};
    final b = <String, dynamic>{
      ...lesson,
      'state': 'En revue',
      'nickname': 'Jean',
      'tutor': 'Awa K.',
      'start': '2026-01-01T10:00:00Z',
      'price': {'duration': 90, 'total': 5000},
      'tickets': [
        {'id': '123', 'state': 'Ouvert'},
      ],
    };
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: state.lessonCard(b, false)),
        ),
      ),
    );
    expect(find.text('Dossier 123'), findsOneWidget);
    expect(find.text('Ouvrir la discussion'), findsNothing);
    expect(find.text('Bloquer et signaler'), findsNothing);
    expect(find.text('Contester'), findsNothing);
    expect(
      state.possible({...b, 'state': 'Terminée', 'blocked': true}),
      isEmpty,
    );
  });

  testWidgets('Signaler immédiatement sans motif imposé', (t) async {
    Data? sent;
    await openForm(t, 'block', (d) async {
      sent = d;
    });
    await press(t, 'Bloquer et signaler maintenant');
    expect(sent?['reason'], isNotEmpty);
  });
  testWidgets('Consentement au rappel désactivé au départ', (t) async {
    Data? sent;
    await openForm(t, 'finish', (d) async {
      sent = d;
    });
    await press(t, 'Valider la séance');
    expect(sent, {'reminder': false});
  });
  testWidgets('Observation, exercice et correction groupés dans le bilan', (
    t,
  ) async {
    Data? sent;
    await openForm(t, 'report', (d) async {
      sent = d;
    });
    expect(find.text(lesson['objective']), findsOneWidget);
    for (int i = 0; i < 4; i++) {
      await t.enterText(find.byType(TextFormField).at(i), 'Bilan $i');
    }
    await press(t, 'Préparer un exercice à J+7');
    await press(t, 'Envoyer');
    expect(sent, isNull);
    await t.enterText(find.byType(TextFormField).at(5), 'Un tiers + un tiers');
    await t.enterText(find.byType(TextFormField).at(6), 'Deux tiers');
    await press(t, 'Réussi avec un indice');
    await press(t, 'Envoyer');
    expect(sent?['observation'], 'avec_indice');
    expect(sent?['correction'], 'Deux tiers');
    expect(sent?['durée'], '90');
  });
  testWidgets('Retour facultatif après perte du réseau, choix préservé', (
    t,
  ) async {
    int n = 0;
    Data? sent;
    await openForm(t, 'followup', (d) async {
      if (n++ == 0) throw 'Réseau perdu';
      sent = d;
    });
    await press(t, 'Réussi sans aide');
    await press(t, 'Envoyer');
    expect(find.text('Réseau perdu'), findsOneWidget);
    await press(t, 'Envoyer');
    expect(sent, {'result': 'seul'});
  });
  testWidgets('Historique par enfant, mois et état', (t) async {
    final bookings = [
      {
        'id': 'a',
        'child': '1',
        'nickname': 'Aya',
        'state': 'Annulée',
        'start': '2026-04-28T18:00:00Z',
      },
      {
        'id': 'b',
        'child': '2',
        'nickname': 'Jo',
        'state': 'Terminée',
        'start': '2026-04-02T18:00:00Z',
      },
      {
        'id': 'c',
        'child': '1',
        'nickname': 'Aya',
        'state': 'Terminée',
        'start': '2026-05-02T18:00:00Z',
      },
    ];
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LessonHistory(
            bookings: bookings,
            chat: false,
            parent: true,
            open: () {},
            buildCard: (b) => Text('Séance ${b['id']}'),
          ),
        ),
      ),
    );
    await press(t, 'Enfant');
    await press(t, 'Aya');
    expect(find.text('Séance b'), findsNothing);
    await press(t, 'Mois');
    await press(t, 'avril 2026');
    expect(find.text('Séance c'), findsNothing);
    await press(t, 'État');
    await press(t, 'Terminée');
    expect(
      find.text('Aucune séance ne correspond aux filtres.'),
      findsOneWidget,
    );
    await press(t, 'Réinitialiser');
    expect(find.textContaining('Séance '), findsNWidgets(3));
  });
}
