import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/public_tutor.dart';
import 'package:minprof/features/account/cms_desk.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  @override
  String get origin => 'https://example.org';
  final calls = <String>[];
  final updates = <Data>[];
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    calls.add(route);
    if (route == 'me') throw SessionExpired();
    if (route.startsWith('public/cms?'))
      return <String, dynamic>{
        'page': 1,
        'updated': '2025-09-01T12:00:00Z',
        'more': false,
        'items': <Data>[
          {
            'title': 'Révisions',
            'body': 'Texte publié',
            'description': '',
            'kind': 'article',
            'slug': 'revisions',
          },
        ],
      };
    if (route == 'me/tutor-link' || route.startsWith('public/tutor?')) {
      if (body != null) updates.add(body);
      final active = updates.isNotEmpty && updates.last['publish'];
      return <String, dynamic>{
        'version': updates.length,
        'active': active,
        'key': active ? 'a' * 43 : '',
        'items': <Data>[
          {'subject': 'Français', 'grade': 'CM2'},
        ],
      };
    }
    throw StateError('Requête inattendue');
  }
}

Future<AppState> _start(WidgetTester t, _Api api) async {
  t.view.physicalSize = const Size(320, 720);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    ProviderScope(
      overrides: [transport.overrideWithValue(api)],
      child: const Minprof(),
    ),
  );
  await t.pumpAndSettle();
  return t.state<AppState>(find.byType(Shell));
}

Future<void> _tap(WidgetTester t, String label) async {
  final found = find.text(label).last;
  await t.ensureVisible(found);
  await t.pumpAndSettle();
  await t.tap(found);
  await t.pumpAndSettle();
}

void main() {
  for (final test in const {
    '/a-propos': 'Vos coordonnées restent privées',
    '/erreur-404': '404',
    '/inconnue': '404',
    '/mot-de-passe-oublie': 'Un code par SMS suffit',
    '/inscription': 'Créer mon compte',
    '/connexion': 'Me connecter',
    '/profil-public-repetiteur': 'Fiche indisponible',
    '/parent/compte/connexion': 'Accès par téléphone',
    '/repetiteur/inscription': 'Accès par téléphone',
  }.entries) {
    testWidgets('Lien public sans envoi · ${test.key}', (t) async {
      final api = _Api();
      final state = await _start(t, api);
      state.entryPath = test.key;
      state.change(state.openPublicPage);
      await t.pumpAndSettle();
      expect(find.text(test.value), findsWidgets);
      expect(api.calls, ['me']);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('Code déjà reçu, saisie sans envoi automatique', (t) async {
    final api = _Api();
    final state = await _start(t, api);
    state.entryPath = '/verification-otp';
    state.change(state.openPublicPage);
    await t.pumpAndSettle();
    await _tap(t, 'Parent d’élève');
    await t.enterText(find.byType(TextFormField), '0100000000');
    await _tap(t, 'Saisir mon code');
    expect(find.text('Code à 6 chiffres'), findsOneWidget);
    expect(api.calls, ['me']);
  });

  testWidgets('Article précis et développé depuis le CMS public', (t) async {
    final api = _Api();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CmsDesk(
            api: api,
            public: true,
            reader: true,
            category: 'article',
            slug: 'revisions',
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Texte publié'), findsOneWidget);
    expect(find.text('Copier le lien de l’article'), findsOneWidget);
    expect(Uri.parse(api.calls.single).queryParameters, {
      'page': '1',
      'kind': 'article',
      'slug': 'revisions',
    });
    expect(t.takeException(), isNull);
  });

  testWidgets('Partage distinct et révocable avec consentement', (t) async {
    final api = _Api();
    t.view.physicalSize = const Size(320, 720);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TutorLinkDesk(api: api)),
      ),
    );
    await t.pumpAndSettle();
    await _tap(t, 'Créer mon lien public');
    expect(api.updates, isEmpty);
    await _tap(t, 'Autoriser le partage');
    expect(api.updates.single, {'version': 0, 'publish': true});
    expect(find.text('Copier le lien'), findsOneWidget);
    await _tap(t, 'Désactiver le lien');
    await _tap(t, 'Désactiver');
    expect(api.updates.last, {'version': 1, 'publish': false});
    expect(find.text('Copier le lien'), findsNothing);
    expect(t.takeException(), isNull);
  });
  testWidgets('Catalogue partagé sans texte privé', (t) async {
    final api = _Api();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PublicTutor(api: api, token: 'a' * 43, browse: () {}),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Répétiteur validé'), findsOneWidget);
    expect(find.text('Français'), findsOneWidget);
    expect(find.text('CM2'), findsOneWidget);
    expect(api.calls.single, 'public/tutor?key=${'a' * 43}');
  });
}
