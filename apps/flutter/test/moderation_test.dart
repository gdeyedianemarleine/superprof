import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';

class _Reviews extends Api {
  String? status;
  bool fail = false;
  final posts = <Data>[];
  _Reviews(this.status);
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    final moderation = {
      'id': 'm1',
      'state': status,
      'version': 3,
      'decision': 'Décision de l’assistance',
    };
    if (body != null) {
      posts.add({'route': route, ...body});
      if (fail) throw 'Erreur de transmission';
      status = route.endsWith('report')
          ? 'Signalé'
          : route.endsWith('appeal')
          ? 'Réexamen'
          : body['hide'] == true
          ? 'Masquage confirmé'
          : 'Rétabli';
      return moderation;
    }
    if (route == 'admin/reviews')
      return [
        {
          ...moderation,
          'reason': 'Texte inadapté',
          'appeal': 'Demande du parent',
          'review': 'Cours du lundi',
          'rating': 4,
        },
      ];
    if (route == 'bookings')
      return [
        {'id': 'b0', 'rating': null, 'moderation': null},
        {
          'id': 'b1',
          'state': 'Terminée',
          'subject': 'Mathématiques',
          'tutor': 'Awa K.',
          'start': '2026-12-01T10:30:00Z',
          'version': 7,
          'rating': 4,
          'review': 'Cours du lundi',
          'moderation': status == null ? null : moderation,
        },
      ];
    throw 'Route inattendue';
  }
}

Future<void> _open(WidgetTester t, _Reviews api, String role) async {
  await t.pumpWidget(
    MaterialApp(
      home: ReviewPanel(api: api, role: role),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> press(WidgetTester t, String label) async {
  await t.pumpAndSettle();
  final target = find.text(label).last;
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

Future<void> reason(WidgetTester t) async {
  await t.enterText(find.byType(TextFormField), '  Motif de test  ');
  t.testTextInput.hide();
  await press(t, 'Confirmer');
}

void main() {
  testWidgets(
    'Signalement par enseignant sans exposition du motif ou du texte retiré',
    (t) async {
      final api = _Reviews(null);
      await _open(t, api, 'teacher');
      expect(find.text('1 avis publié'), findsOneWidget);
      await press(t, 'Signaler cet avis');
      await press(t, 'Confirmer');
      expect(api.posts, isEmpty);
      await reason(t);
      expect(api.posts.single, {
        'route': 'reviews/b1/report',
        'version': 7,
        'reason': 'Motif de test',
      });
      expect(find.text('Signalé'), findsOneWidget);
      expect(find.text('Cours du lundi'), findsNothing);
      expect(find.text('Décision de l’assistance'), findsNothing);
      expect(find.text('Signaler cet avis'), findsNothing);
    },
  );
  testWidgets('Parent, réexamen unique et motif conservé après erreur', (
    t,
  ) async {
    final api = _Reviews('Masqué')..fail = true;
    await _open(t, api, 'parent');
    expect(find.text('Décision de l’assistance'), findsOneWidget);
    await press(t, 'Demander un réexamen');
    await reason(t);
    expect(find.text('Erreur de transmission'), findsOneWidget);
    api.fail = false;
    await press(t, 'Confirmer');
    expect(api.posts.last, {
      'route': 'reviews/m1/appeal',
      'version': 3,
      'reason': 'Motif de test',
    });
    expect(find.text('Réexamen'), findsOneWidget);
    expect(find.text('Demander un réexamen'), findsNothing);
  });
  testWidgets('Assistance, masquage confirmé à 360 px et texte doublé', (
    t,
  ) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final api = _Reviews('Réexamen');
    await _open(t, api, 'support');
    await t.scrollUntilVisible(
      find.text('Demande du parent'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Demande du parent'), findsOneWidget);
    await press(t, 'Confirmer le masquage');
    await reason(t);
    expect(api.posts.single, {
      'route': 'admin/reviews/m1',
      'version': 3,
      'hide': true,
      'decision': 'Motif de test',
    });
    await t.scrollUntilVisible(
      find.text('Masquage confirmé'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Masquage confirmé'), findsOneWidget);
  });
  testWidgets('Assistance, rétablissement motivé', (t) async {
    final api = _Reviews('Signalé');
    await _open(t, api, 'support');
    await press(t, 'Rétablir l’avis');
    await reason(t);
    expect(api.posts.single['hide'], isFalse);
    expect(find.text('Rétabli'), findsOneWidget);
  });
}
