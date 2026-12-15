import 'package:flutter/services.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class _Sink extends Fake implements WebSocketSink {
  @override
  Future<void> close([int? closeCode, String? closeReason]) async {}
}

class _Channel extends Fake implements WebSocketChannel {
  @override
  final stream = StreamController<dynamic>().stream;
  @override
  final sink = _Sink();
  @override
  Future<void> get ready => Future.value();
}

class _Api extends Api {
  final List<Data> searches = [];
  bool grouped = false;
  Data? saved;
  Data? quote;
  @override
  WebSocketChannel subscribe(String id) => _Channel();
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    final start = DateTime.now()
        .toUtc()
        .add(const Duration(minutes: 45))
        .toIso8601String();
    final price = {
      'duration': 90,
      'hourly': 3000,
      'course': 4500,
      'travel': 500,
      'total': 5000,
    };
    switch (route) {
      case 'me':
        return {
          'name': 'Mariam K.',
          'role': 'parent',
          'subjects': ['Physique-chimie', 'Anglais'],
        };
      case 'household/learners':
        return [
          {
            'id': 'child',
            'grade': '3e',
            'nickname': 'Koffi',
            'goal': 'Objectif privé',
          },
        ];
      case 'addresses':
        return [
          {
            'id': 'home',
            'confirmed': true,
            'label': 'Maison',
            'area': 'Cocody',
          },
        ];
      case 'searches':
        searches.add(body!);
        if (body['subject'] == 'Anglais')
          throw 'Cette matière n’est pas proposée pour cette classe et cette durée. Modifiez votre sélection.';
        return {
          'id': 's',
          'version': 1,
          'zones': [
            if (grouped) ...[
              {'id': 'near', 'label': 'Moins de 2 km', 'count': 2},
              {'id': 'far', 'label': '2 à 5 km', 'count': 2},
            ],
          ],
          'items': [
            if (body['budget'] >= 5000)
              for (int i = 0; i < (grouped ? 4 : 1); i++)
                {
                  'zone': i < 2 ? 'near' : 'far',
                  'id': i == 0 ? 'offer' : 'offer$i',
                  'tutor': i == 0 ? 't' : 't$i',
                  'area': 'Cocody',
                  'name': i == 0 ? 'Awa K.' : 'Nom $i',
                  if (body['subjects'] != null)
                    'matches': [
                      {
                        'id': 'offer',
                        'subject': 'Physique-chimie',
                        'price': price,
                      },
                      {'id': 'en', 'subject': 'Anglais', 'price': price},
                    ],
                  'subject': 'Physique-chimie',
                  'grade': '3e',
                  'age': 3,
                  'start': start,
                  'band': 'Moins de 1 km',
                  'language': 'Français',
                  'bio': 'Cours à domicile',
                  'reviews': [],
                  'count': 0,
                  'price': price,
                },
          ],
        };
      case 'searches/s/profile?offer=offer':
        return {
          'offer': 'offer',
          'tutor': 't',
          'name': 'Awa K.',
          'language': 'Français',
          'bio': 'Apprendre en expérimentant',
          'badges': [
            {'label': 'Diplôme vérifié', 'scope': 'Document contrôlé'},
          ],
          'offers': [
            {
              'id': 'offer',
              'subject': 'Physique-chimie',
              'grade': '3e',
              'area': 'Cocody',
              'hourly': 3000,
              'travel': 500,
              'prices': [price],
            },
            {
              'id': 'other',
              'subject': 'Anglais',
              'grade': '4e',
              'area': 'Angré',
              'hourly': 4000,
              'travel': 500,
              'prices': [
                {'duration': 60, 'total': 4500},
              ],
            },
          ],
        };
      case 'me/favorites':
        if (body != null) {
          saved = body;
          return {'tutor': 't', 'saved': true};
        }
        return {
          'items': [
            if (saved != null)
              {
                'tutor': 't',
                'available': true,
                'name': 'Awa K.',
                'language': 'Français',
                'bio': 'Profil sans présence',
                'badges': [],
                'offers': [
                  {
                    'id': 'offer',
                    'area': 'Cocody',
                    'subject': 'Physique-chimie',
                    'grade': '3e',
                    'hourly': 3000,
                    'travel': 500,
                    'prices': [price],
                  },
                ],
              },
          ],
        };
      case 'me/favorites/t':
        if (method != 'DELETE') throw StateError('DELETE requis');
        saved = null;
        return {'tutor': 't', 'saved': false};
      case 'quotes':
        quote = body;
        return {
          'id': 'q',
          'objective': 'Objectif validé par le serveur',
          'price': price,
          'expires': start,
          'start': start,
        };
      default:
        return [];
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final font = FontLoader('Manrope')
      ..addFont(rootBundle.load('assets/manrope.ttf'));
    await font.load();
  });
  Future<void> tap(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).first);
    await tester.pumpAndSettle();
  }

  Future<_Api> setup(
    WidgetTester tester,
    Size size, {
    bool multi = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = _Api();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [transport.overrideWithValue(api)],
        child: const Minprof(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.state<AppState>(find.byType(Shell)).visit(0);
    await tester.pumpAndSettle();
    expect(api.searches, isEmpty);
    await tap(tester, 'Choisir les matières');
    await tap(tester, 'Physique-chimie');
    if (multi) await tap(tester, 'Anglais');
    await tap(tester, 'Rechercher');
    return api;
  }

  testWidgets('Classe, domicile, deux matières et choix du second devis', (
    tester,
  ) async {
    final api = await setup(tester, const Size(390, 900), multi: true);
    final criteria = api.searches.single;
    expect(criteria['subjects'], ['Physique-chimie', 'Anglais']);
    expect(criteria['home'], 'home');
    expect(criteria['grade'], '3e');
    expect(find.textContaining('2/2 matières'), findsOneWidget);
    expect(find.text('Le plus proche'), findsNothing);
    await tap(tester, 'Anglais · 5 000 F →');
    await tap(tester, 'Consulter le devis');
    await tap(tester, 'À préciser avec le répétiteur');
    expect(api.quote?['offer'], 'en');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'Enregistrement du profil et retrait depuis Favoris après expiration',
    (tester) async {
      final api = await setup(tester, const Size(360, 800));
      await tap(tester, 'Voir le profil');
      await tester.tap(find.byTooltip('Ajouter aux favoris'));
      await tester.pumpAndSettle();
      expect(api.saved, {'search': 's', 'offer': 'offer'});
      await tester.tap(find.byTooltip('Fermer'));
      await tester.pumpAndSettle();
      final feed = tester.state<AppState>(find.byType(Shell)).feed;
      feed.receive({'id': 's', 'version': 2, 'items': []});
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Favoris'));
      await tester.pumpAndSettle();
      expect(find.text('Profil sans présence'), findsOneWidget);
      expect(find.text('Consulter le devis'), findsNothing);
      await tap(tester, 'Matières et tarifs');
      expect(find.text('90 min · 5 000 F'), findsOneWidget);
      await tap(tester, 'Retirer des favoris');
      expect(api.saved, isNull);
      expect(find.text('Aucun favori'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('Trois offres maximum, même recherche et retrait en direct', (
    tester,
  ) async {
    final api = await setup(tester, const Size(390, 1000));
    api.grouped = true;
    await tap(tester, 'Maintenant');
    await tap(tester, 'Comparer');
    for (int i = 0; i < 4; i++) {
      await tester.tap(find.byType(CheckboxListTile).at(i));
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('3/3'), findsOneWidget);
    expect(
      tester
          .widget<CheckboxListTile>(find.byType(CheckboxListTile).last)
          .onChanged,
      isNull,
    );
    await tap(tester, 'Comparer la sélection');
    expect(find.text('Maison · Cocody · 90 min'), findsOneWidget);
    expect(find.text('Cours 4 500 F · Déplacement 500 F'), findsNWidgets(3));
    expect(find.text('Profil de Nom 3'), findsNothing);
    final feed = tester.state<AppState>(find.byType(Shell)).feed;
    feed.receive({
      'id': 's',
      'version': 2,
      'items': [
        feed.items[0],
        <String, dynamic>{...feed.items[1], 'area': 'Angré'},
        <String, dynamic>{
          ...feed.items[2],
          'price': <String, dynamic>{...feed.items[2]['price'], 'duration': 60},
        },
        feed.items[3],
      ],
    });
    await tester.pumpAndSettle();
    expect(find.byType(CheckboxListTile), findsNWidgets(2));
    expect(find.textContaining('1/3'), findsOneWidget);
    expect(find.textContaining('a été retirée'), findsOneWidget);
    expect(api.quote, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'Répartition et liste partagent la zone sans modifier le classement ni le budget',
    (tester) async {
      final api = await setup(tester, const Size(1280, 1500));
      api.grouped = true;
      await tap(tester, 'Maintenant');
      final n = api.searches.length;
      expect(find.bySemanticsLabel('Moins de 2 km, 2 fiches'), findsOneWidget);
      expect(find.text('Répartition des offres affichées'), findsOneWidget);
      expect(
        find.text('Les positions individuelles restent privées.'),
        findsOneWidget,
      );
      expect(find.text('Schéma indicatif · Positions masquées'), findsNothing);
      await tap(tester, '2 à 5 km');
      expect(find.text('Zone sélectionnée'), findsNWidgets(2));
      expect(find.text('2 à 5 km · 2 fiches en évidence'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Awa K.')).dy,
        lessThan(tester.getTopLeft(find.text('Nom 2')).dy),
      );
      await tester.tap(find.byTooltip('Retirer la sélection'));
      await tester.pumpAndSettle();
      expect(find.text('Zone sélectionnée'), findsNothing);
      expect(api.searches.length, n);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Reprise explicite par rayon puis matière sans relever le plafond',
    (tester) async {
      final api = await setup(tester, const Size(390, 1050));
      await tap(tester, 'Filtres');
      await tester.enterText(find.byType(TextFormField).first, '4900');
      await tester.pumpAndSettle();
      await tap(tester, 'Appliquer');
      final filters = api.searches.last;
      expect(find.text('Aucune offre compatible'), findsOneWidget);
      expect(find.text('Planifier une séance'), findsOneWidget);
      expect(find.text('Voir le profil'), findsNothing);
      await tap(tester, 'Élargir à 10 km');
      expect(api.searches.last, {...filters, 'radius': 10000});
      expect(find.text('Élargir à 10 km'), findsNothing);
      await tap(tester, 'Changer de matière');
      await tap(tester, 'Physique-chimie');
      await tap(tester, 'Anglais');
      await tap(tester, 'Rechercher');
      expect(api.searches.last, {
        ...filters,
        'radius': 10000,
        'subject': 'Anglais',
      });
      expect(find.text('Cours indisponible'), findsOneWidget);
      expect(find.text('Choisir une autre durée'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('Profil public et catalogue sans changer la sélection', (
    tester,
  ) async {
    final api = await setup(tester, const Size(360, 800));
    await tap(tester, 'Voir le profil');
    expect(find.text('Apprendre en expérimentant'), findsOneWidget);
    await tap(tester, 'Matières et tarifs');
    expect(find.text('Document contrôlé'), findsOneWidget);
    expect(find.text('Votre sélection'), findsOneWidget);
    expect(find.text('Anglais · 4e'), findsOneWidget);
    expect(find.text('60 min · 4 500 F'), findsOneWidget);
    expect(api.quote, isNull);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
    'La recherche compacte présente le tarif et son action sans défilement',
    (tester) async {
      await setup(tester, const Size(360, 800));
      expect(find.text('5 000 F').hitTestable(), findsOneWidget);
      expect(find.text('Voir le profil').hitTestable(), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'Aucun objectif privé transmis sans choix et devis renvoyé visible',
    (tester) async {
      final api = await setup(tester, const Size(390, 844));
      await tap(tester, 'Voir le profil');
      await tap(tester, 'Consulter le devis');
      expect(api.quote, isNull);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      await tap(tester, 'À préciser avec le répétiteur');
      expect(api.quote?['child'], 'child');
      expect(api.quote?['objective'], 'À préciser avec le répétiteur');
      expect(api.quote.toString(), isNot(contains('Objectif privé')));
      expect(find.text('Objectif validé par le serveur'), findsOneWidget);
      final before = api.quote.toString();
      await tap(tester, 'Simuler mon budget avec trajet');
      await tester.enterText(find.byKey(const Key('visitCount')), '3');
      await tester.pumpAndSettle();
      expect(find.text('15 000 F CFA'), findsOneWidget);
      await tap(tester, 'Fermer');
      expect(api.quote.toString(), before);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'La durée ne change que sur action, à plafond et rayon constants',
    (tester) async {
      final api = await setup(tester, const Size(390, 844));
      await tap(tester, 'Filtres');
      await tester.enterText(find.byType(TextFormField).first, '4 900');
      await tester.pumpAndSettle();
      await tap(tester, 'Appliquer');
      expect(api.searches.last['duration'], 90);
      expect(api.searches.last['budget'], 4900);
      final previous = api.searches.last;
      await tap(tester, 'Rechercher pour 60 min');
      expect(api.searches.last, {...previous, 'duration': 60});
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
