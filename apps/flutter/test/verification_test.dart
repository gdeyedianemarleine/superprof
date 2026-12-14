import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';
import 'package:minprof/ui.dart';

class Verifier extends Api {
  final fetched = <String>[];
  final posts = <Data>[];
  final files = <String>[];
  bool stale = false, expired = false;
  String? result;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (expired) throw SessionExpired();
    if (body == null) {
      fetched.add(route);
      return {'data': 'JVBERi0='};
    }
    expect(route, 'admin/applications/u1/decision');
    if (stale) throw 'Dossier modifié.';
    posts.add(body);
    return {};
  }
}

Future<void> tap(WidgetTester t, String title) async {
  final target = find.text(title);
  await t.pumpAndSettle();
  t.testTextInput.hide();
  await t.pumpAndSettle();
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

Future<Verifier> open(
  WidgetTester t, {
  bool full = true,
  bool approved = false,
}) async {
  final api = Verifier();
  await t.pumpWidget(
    MaterialApp(
      theme: theme(),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              api.result = await showModalBottomSheet<String>(
                context: context,
                isScrollControlled: true,
                builder: (_) => SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: VerificationForm(
                    api: api,
                    item: {
                      'id': 'u1',
                      'name': 'Awa K.',
                      'bio': 'Cours de maths',
                      'language': 'Français',
                      'version': 3,
                      'approved': approved,
                      'docs': [
                        {
                          'id': 'a',
                          'kind': 'Identité',
                          'created': '2026-06-30T12:00:00Z',
                        },
                        if (full)
                          {
                            'id': 'b',
                            'kind': 'Diplôme',
                            'created': '2026-06-30T12:00:00Z',
                          },
                      ],
                    },
                    savePdf: (name, data) async {
                      api.files.add(name);
                    },
                  ),
                ),
              );
            },
            child: const Text('Ouvrir'),
          ),
        ),
      ),
    ),
  );
  await tap(t, 'Ouvrir');
  return api;
}

bool enabled(WidgetTester t) =>
    t
        .widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Valider le dossier'),
        )
        .onPressed !=
    null;

void main() {
  testWidgets(
    'Validation après consultation, trois contrôles, motif et confirmation',
    (t) async {
      t.view.physicalSize = const Size(360, 800);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final api = await open(t);
      expect(enabled(t), isFalse);
      await tap(t, 'J’ai vérifié la présentation et les langues.');
      await tap(t, 'Identité vérifiée');
      expect(
        t
            .widget<CheckboxListTile>(
              find.widgetWithText(CheckboxListTile, 'Identité vérifiée'),
            )
            .value,
        false,
      );
      await tap(t, 'Télécharger · Identité');
      await tap(t, 'Identité vérifiée');
      await tap(t, 'Télécharger · Diplôme');
      expect(enabled(t), isFalse);
      await tap(t, 'Diplôme vérifié');
      expect(enabled(t), isTrue);
      expect(api.fetched, ['documents/a', 'documents/b']);
      expect(api.files, ['identite.pdf', 'diplome.pdf']);
      await tap(t, 'Valider le dossier');
      expect(find.text('Un motif est obligatoire.'), findsOneWidget);
      await t.enterText(find.byType(TextFormField), ' Vérifié ');
      await tap(t, 'Valider le dossier');
      expect(api.posts, isEmpty);
      await tap(t, 'Confirmer');
      expect(api.posts.single, {
        'version': 3,
        'approve': true,
        'reason': 'Vérifié',
        'checks': {'identity': 'a', 'diploma': 'b', 'profile': true},
      });
      expect(api.result, 'saved');
    },
  );
  testWidgets('Refus d’un dossier incomplet avec motif', (t) async {
    final api = await open(t, full: false);
    expect(find.text('Diplôme · Pièce manquante'), findsOneWidget);
    expect(enabled(t), isFalse);
    await t.enterText(find.byType(TextFormField), 'Diplôme manquant');
    await tap(t, 'Refuser le dossier');
    await tap(t, 'Confirmer');
    expect(api.posts.single, {
      'version': 3,
      'approve': false,
      'reason': 'Diplôme manquant',
    });
  });
  testWidgets('La révocation sur version périmée impose une nouvelle lecture', (
    t,
  ) async {
    final api = await open(t, approved: true);
    api.stale = true;
    await t.enterText(find.byType(TextFormField), 'Nouvelle pièce requise');
    await tap(t, 'Révoquer la validation');
    await tap(t, 'Confirmer');
    expect(api.posts, isEmpty);
    expect(api.result, 'refresh');
  });
  testWidgets('Session expirée avant téléchargement', (t) async {
    final api = await open(t);
    api.expired = true;
    await tap(t, 'Télécharger · Identité');
    expect(api.files, isEmpty);
    expect(api.result, 'expired');
  });
}
