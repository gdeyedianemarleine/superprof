import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/study_goals.dart';
import 'package:minprof/network.dart';
import 'package:minprof/ui.dart';

class _Api extends Api {
  bool shared = false, fail = false;
  String extra = 'none';
  Data? last, fields;
  String? path;
  int version = 0;

  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (fail) throw 'Accès retiré';
    if (body != null) {
      path = route;
      last = body;
      switch (body['action']) {
        case 'share':
          shared = true;
        case 'revoke':
          shared = false;
        case 'ask':
          extra = 'pending';
        case 'accept':
          extra = 'accepted';
        case 'update':
          fields = body;
      }
      return <String, dynamic>{'version': ++version};
    }
    return <String, dynamic>{
      'month': '2026-01',
      'months': ['2026-01', '2026-02'],
      'editable': true,
      'page': 1,
      'pages': 1,
      'items': [
        <String, dynamic>{
          'lesson': 'cours',
          'subject': 'Mathématiques',
          'learner': 'Élève',
          'tutor': 'Prof',
          'shared': shared,
          'exportAllowed': false,
          'canExport': false,
          'extra': extra,
          'version': version,
          'fields': fields,
        },
      ],
    };
  }
}

Future<void> tap(WidgetTester t, String text) async {
  final findText = find.text(text);
  await t.ensureVisible(findText);
  await t.pumpAndSettle();
  await t.tap(findText);
  await t.pumpAndSettle();
}

Future<void> _showScreen(
  WidgetTester t,
  _Api api,
  bool parent,
  double width,
) async {
  await t.binding.setSurfaceSize(Size(width, 910));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(
    MaterialApp(
      theme: theme(),
      home: Scaffold(
        body: StudyGoals(api: api, parent: parent),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  testWidgets('Accord et retrait sans autorisation d’export implicite', (
    t,
  ) async {
    final api = _Api();
    await _showScreen(t, api, true, 320);
    await tap(t, 'Partager ce mois');
    await tap(t, 'Annuler');
    expect(api.last, isNull);
    await tap(t, 'Partager ce mois');
    await tap(t, 'Confirmer');
    expect(api.path, 'me/study-goals/cours');
    expect(api.last, {
      'month': '2026-01',
      'version': 0,
      'action': 'share',
      'allowExport': false,
    });
    await tap(t, 'Retirer le partage');
    await tap(t, 'Confirmer');
    expect(api.last, {'month': '2026-01', 'version': 1, 'action': 'revoke'});
    expect(find.text('Partager ce mois'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  for (final width in [320.0, 1024.0]) {
    testWidgets('Édition et acceptation sans export à $width', (t) async {
      final api = _Api()..shared = true;
      await _showScreen(t, api, false, width);
      await tap(t, 'Créer le bilan');
      await tap(t, 'Enregistrer');
      expect(api.last, isNull);
      final inputs = find.byType(TextFormField);
      for (var i = 0; i < 3; i++) {
        await t.enterText(inputs.at(i), ['Calcul', 'Mesures', 'Convertir'][i]);
      }
      api.extra = 'pending';
      await tap(t, 'Enregistrer');
      expect(api.last, {
        'month': '2026-01',
        'action': 'update',
        'version': 0,
        'objective': 'Calcul',
        'chapter': 'Mesures',
        'skill': 'Convertir',
        'level': 'À travailler',
        'exam': 'Aucun',
      });
      expect(find.text('Exporter le bilan CSV'), findsNothing);
      expect(find.text('Retirer le partage'), findsNothing);
      await tap(t, 'Accepter la demande');
      await tap(t, 'Confirmer');
      expect(api.last?['action'], 'accept');
      expect(
        find.textContaining('La réservation reste à faire'),
        findsOneWidget,
      );
      api.fail = true;
      await tap(t, '02/2026');
      expect(find.text('Accès retiré'), findsOneWidget);
      expect(find.text('Convertir'), findsNothing);
      expect(t.takeException(), isNull);
    });
  }
}
