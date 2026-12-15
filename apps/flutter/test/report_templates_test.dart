import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/report_templates.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  final writes = <Data>[];
  final item = <String, dynamic>{
    'id': 'key',
    'version': 3,
    'title': 'Cours de sciences',
    'published': true,
    'created': '2026-01-01T14:00:00Z',
    'prompts': {
      'acquis': 'Quelles notions ?',
      'difficultés': 'Quels obstacles ?',
      'devoirs': 'Quels exercices ?',
      'suite': 'Quelle étape ?',
    },
  };
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (body != null) {
      writes.add(body);
      return item;
    }
    return <String, dynamic>{
      'page': 1,
      'pages': 1,
      'items': [item],
    };
  }
}

Future<void> tap(WidgetTester t, String title) async {
  final target = find.text(title).last;
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'Canevas personnalisé en mémoire uniquement, sans durée ni évaluation',
    (t) async {
      await t.binding.setSurfaceSize(const Size(320, 700));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final api = _Api();
      Map<String, String>? prompts;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TemplatePicker(api: api, onChanged: (v) => prompts = v),
          ),
        ),
      );
      await tap(t, 'Choisir un canevas');
      await tap(t, 'Utiliser ce canevas');
      expect(prompts?['acquis'], 'Quelles notions ?');
      expect(prompts!.containsKey('durée'), isFalse);
      await tap(t, 'Personnaliser');
      await t.enterText(
        find.byKey(const ValueKey('prompt-acquis')),
        'Que retenir ?',
      );
      await tap(t, 'Appliquer');
      expect(prompts?['acquis'], 'Que retenir ?');
      await tap(t, 'Retirer');
      expect(prompts, isEmpty);
      expect(api.writes, isEmpty);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('Publication versionnée et historique', (t) async {
    final api = _Api();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ReportTemplates(api: api)),
      ),
    );
    await t.pumpAndSettle();
    await tap(t, 'Modifier');
    await t.enterText(find.byKey(const ValueKey('prompt-title')), 'Sciences');
    await tap(t, 'Enregistrer');
    expect(api.writes.single['version'], 3);
    expect(api.writes.single['title'], 'Sciences');
    await tap(t, 'Historique');
    expect(find.text('Versions enregistrées'), findsOneWidget);
    expect(find.text('Modifier'), findsNothing);
  });

  testWidgets('Aucun modèle vide ne part au serveur', (t) async {
    final api = _Api();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ReportTemplates(api: api)),
      ),
    );
    await t.pumpAndSettle();
    await tap(t, 'Créer un modèle');
    await tap(t, 'Enregistrer');
    expect(find.text('Champ requis'), findsNWidgets(5));
    expect(api.writes, isEmpty);
  });
}
