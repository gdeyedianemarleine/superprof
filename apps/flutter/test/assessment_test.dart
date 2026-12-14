import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';
import 'package:minprof/ui.dart';

Data row(int day, num score, int scale, String comment, [num? delta]) => {
  'date': '2026-01-${day.toString().padLeft(2, "0")}T08:00:00Z',
  'score': score,
  'scale': scale,
  'comment': comment,
  'delta': delta,
};
final first = row(1, 10, 20, 'Fractions à reprendre');
final other = row(2, 8, 10, 'Addition réussie');
final latest = row(3, 12.5, 20, 'Bon raisonnement', 2.5);
Data model({bool record = false}) => {
  'subject': 'Mathématiques',
  'can_record': record,
  'version': 5,
  'current': record ? null : latest,
  'history': [first, other, if (!record) latest],
};

Future<void> render(
  WidgetTester t,
  Data initial, {
  bool teacher = false,
  Future<Data> Function(Data?)? request,
}) async {
  t.view.physicalSize = const Size(360, 760);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    MaterialApp(
      theme: theme(),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: AssessmentPanel(
            initial: initial,
            teacher: teacher,
            start: latest['date'],
            request: request ?? (_) => throw StateError('Aucun envoi attendu'),
          ),
        ),
      ),
    ),
  );
}

Future<void> tap(WidgetTester t, String label) async {
  final target = find.text(label);
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('Parent en lecture, dates et écarts comparables par barème', (
    t,
  ) async {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await render(t, model());
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Mathématiques'), findsOneWidget);
    expect(find.text('03/01/2026 à 08 h 00'), findsOneWidget);
    expect(find.text('12,5 / 20'), findsOneWidget);
    expect(find.text('10 / 20'), findsOneWidget);
    expect(find.textContaining('+2,5 points'), findsOneWidget);
    expect(find.text('Addition réussie'), findsNothing);
    await tap(t, 'Sur 10');
    expect(find.text('Fractions à reprendre'), findsNothing);
    expect(find.text('Addition réussie'), findsOneWidget);
    expect(find.textContaining('Première note sur 10'), findsOneWidget);
  });
  testWidgets(
    'Un parent ne peut saisir une note même si le drapeau est actif',
    (t) async {
      await render(t, model(record: true));
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Aucune évaluation pour cette séance.'), findsOneWidget);
    },
  );
  testWidgets(
    'Validation de la note et du commentaire avant confirmation et relecture',
    (t) async {
      final calls = <Data?>[];
      await render(
        t,
        model(record: true),
        teacher: true,
        request: (body) async {
          calls.add(body);
          return body == null ? model() : {'recorded': true, 'version': 6};
        },
      );
      await tap(t, 'Sur 20');
      for (final value in ['-1', '21', '12,345', 'NaN']) {
        await t.enterText(find.byType(TextField).first, value);
        await tap(t, 'Vérifier avant enregistrement');
        expect(find.textContaining('Indiquez une note'), findsOneWidget);
      }
      await t.enterText(find.byType(TextField).first, '12,50');
      await tap(t, 'Vérifier avant enregistrement');
      expect(find.textContaining('Ajoutez un commentaire'), findsOneWidget);
      await t.enterText(find.byType(TextField).last, ' Bon raisonnement ');
      await tap(t, 'Vérifier avant enregistrement');
      expect(calls, isEmpty);
      await tap(t, 'Modifier');
      await tap(t, 'Vérifier avant enregistrement');
      await tap(t, 'Confirmer la note');
      expect(calls, [
        {
          'score': 12.5,
          'scale': 20,
          'comment': 'Bon raisonnement',
          'version': 5,
        },
        null,
      ]);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Évaluation enregistrée.'), findsOneWidget);
    },
  );
  testWidgets(
    'Relecture interrompue après enregistrement, aucune double saisie',
    (t) async {
      var posts = 0, reads = 0;
      await render(
        t,
        model(record: true),
        teacher: true,
        request: (body) async {
          if (body != null) {
            posts++;
            return {'recorded': true, 'version': 6};
          }
          if (reads++ == 0) throw 'Connexion interrompue';
          return model();
        },
      );
      await t.enterText(find.byType(TextField).first, '0');
      await t.enterText(find.byType(TextField).last, 'À reprendre.');
      await tap(t, 'Vérifier avant enregistrement');
      await tap(t, 'Confirmer la note');
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Confirmer la note'), findsNothing);
      await tap(t, 'Actualiser les évaluations');
      expect(posts, 1);
      expect(reads, 2);
      expect(find.text('Bon raisonnement'), findsOneWidget);
    },
  );
}
