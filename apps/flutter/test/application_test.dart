import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/application.dart';
import 'package:minprof/network.dart';
import 'package:minprof/ui.dart';

class DraftApi extends Api {
  Data draft = {'version': 0};
  bool expired = false, loseAnswer = false;
  final submissions = <Data>[];
  int puts = 0;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (expired) throw SessionExpired();
    if (route == 'tutors/applications') {
      submissions.add(body!);
      return <String, dynamic>{};
    }
    expect(route, 'me/application-draft');
    if (body != null) {
      expect(method, 'PUT');
      if (body['version'] != draft['version']) throw 'Brouillon modifié.';
      puts++;
      draft = {...body, 'version': draft['version'] + 1};
      if (loseAnswer) {
        loseAnswer = false;
        throw Exception('offline');
      }
    }
    return draft;
  }
}

const me = {
  'name': 'Awa K.',
  'bio': 'Expérience initiale',
  'language': 'Français',
};
Future<void> open(WidgetTester t, DraftApi api) async {
  await t.pumpWidget(
    MaterialApp(
      theme: theme(),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              final response = await showModalBottomSheet<String>(
                context: context,
                isScrollControlled: true,
                builder: (_) => SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: ApplicationForm(api: api, me: me),
                ),
              );
              if (context.mounted)
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(response ?? 'closed')));
            },
            child: const Text('Dossier'),
          ),
        ),
      ),
    ),
  );
  await press(t, 'Dossier');
}

Future<void> press(WidgetTester t, String label) async {
  final target = find.text(label);
  t.testTextInput.hide();
  await t.pumpAndSettle();
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('Enregistrer en privé puis relire avant tout envoi', (t) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final api = DraftApi();
    await open(t, api);
    expect(find.text('Awa K.'), findsOneWidget);
    await t.enterText(
      find.byKey(const ValueKey('language')),
      'Français et anglais',
    );
    await press(t, 'Enregistrer et continuer');
    expect(api.draft['language'], 'Français et anglais');
    await t.enterText(find.byKey(const ValueKey('bio')), 'Méthode active');
    await press(t, 'Enregistrer et relire');
    expect(api.submissions, isEmpty);
    expect(find.text('Méthode active'), findsOneWidget);
    expect(api.puts, 2);
    await press(t, 'Confirmer et envoyer');
    expect(api.submissions.single, {
      ...me,
      'bio': 'Méthode active',
      'language': 'Français et anglais',
      'draft_version': 2,
    });
    expect(find.text('sent'), findsOneWidget);
  });
  testWidgets(
    'Reprise d’un brouillon et refus de remplacer une autre version',
    (t) async {
      final api = DraftApi()
        ..draft = {...me, 'version': 2, 'bio': 'Brouillon privé'};
      await open(t, api);
      expect(find.text('Brouillon privé'), findsOneWidget);
      api.draft = {...me, 'version': 3, 'bio': 'Version distante'};
      await t.enterText(find.byKey(const ValueKey('bio')), 'Locale');
      await press(t, 'Enregistrer le brouillon');
      expect(find.text('Locale'), findsOneWidget);
      await press(t, 'Recharger le brouillon');
      expect(find.text('Version distante'), findsOneWidget);
      expect(api.submissions, isEmpty);
    },
  );
  testWidgets('Après perte de l’accusé, un seul PUT et aucune soumission', (
    t,
  ) async {
    final api = DraftApi()..loseAnswer = true;
    await open(t, api);
    await t.enterText(find.byKey(const ValueKey('name')), 'M. K.');
    await press(t, 'Enregistrer et continuer');
    expect(find.text('M. K.'), findsOneWidget);
    await press(t, 'Enregistrer et continuer');
    expect(find.text('2 sur 3 · Expérience'), findsOneWidget);
    expect(api.puts, 1);
    expect(api.submissions, isEmpty);
  });
  testWidgets(
    'La session expirée ferme le formulaire avec un signal explicite',
    (t) async {
      final api = DraftApi()..expired = true;
      await open(t, api);
      expect(find.text('expired'), findsOneWidget);
    },
  );
}
