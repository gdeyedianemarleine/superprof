import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class _AgendaApi extends Api {
  final searches = <Data>[];
  int reads = 0;
  bool lost = false, empty = false, failed = false;
  final writes = <String>[];
  @override
  WebSocketChannel subscribe(String id) => throw 'Local';
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    switch (route) {
      case 'me':
        return {
          'role': 'parent',
          'name': 'Test',
          'subjects': ['Physique-chimie'],
        };
      case 'household/learners':
        return [
          {'nickname': 'Aya', 'grade': '3e', 'id': 'child'},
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
        final planned = body['start'] != null;
        return {
          'id': 's${searches.length}',
          'version': 1,
          'items': [
            for (final id in [
              if (planned) 'other',
              if (!planned || !lost) 'offer',
            ])
              {
                'id': id,
                'name': id == 'other' ? 'Jean M.' : 'Awa K.',
                'grade': '3e',
                'subject': 'Physique-chimie',
                'bio': 'Profil $id',
                'count': 0,
                'reviews': [],
                'language': 'Français',
                'start': body['start'] ?? '2027-04-12T10:00:00+00:00',
                if (!planned) ...{'band': 'Moins de 1 km', 'age': 3},
                'price': {
                  'duration': 90,
                  'hourly': 3000,
                  'course': 4500,
                  'travel': 500,
                  'total': 5000,
                },
              },
          ],
        };
      case 'searches/s1/slots?offer=offer':
        reads++;
        if (failed) throw 'Chargement impossible';
        return {
          'offer': 'offer',
          'duration': 90,
          'total': 5000,
          'timezone': 'Africa/Abidjan',
          'slots': [if (!empty) '2027-04-13T09:00:00+00:00'],
        };
      default:
        if (body != null && method != 'DELETE') writes.add(route);
        return [];
    }
  }
}

Future<void> _tap(WidgetTester tester, String label) async {
  final finder = find.text(label).first;
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<_AgendaApi> _open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final api = _AgendaApi();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [transport.overrideWithValue(api)],
      child: const Minprof(),
    ),
  );
  await tester.pumpAndSettle();
  await tester.state<AppState>(find.byType(Shell)).visit(0);
  await tester.pumpAndSettle();
  await _tap(tester, 'Voir le profil');
  expect(api.reads, 0);
  return api;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final f = FontLoader('Manrope')
      ..addFont(rootBundle.load('assets/manrope.ttf'));
    await f.load();
  });
  testWidgets('Les avis modérés disparaissent de la fiche ouverte', (t) async {
    await _open(t);
    final feed = t.state<AppState>(find.byType(Shell)).feed;
    final item = feed.items.first as Data;
    feed.receive({
      'id': feed.id,
      'version': 2,
      'items': [
        {
          ...item,
          'count': 1,
          'reviews': [
            {'review': 'Avis provisoire', 'rating': 4},
          ],
        },
      ],
    });
    await t.pump();
    expect(find.textContaining('Avis provisoire'), findsOneWidget);
    feed.receive({
      'id': feed.id,
      'version': 3,
      'items': [item],
    });
    await t.pump();
    expect(find.textContaining('Avis provisoire'), findsNothing);
    expect(find.text('0 avis'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
    'Choix planifié, même offre après changement de rang, aucun envoi automatique',
    (t) async {
      final api = await _open(t);
      await _tap(t, 'Voir les créneaux');
      expect(find.text('Mardi 13/04'), findsOneWidget);
      await _tap(t, '09 h 00');
      expect(api.reads, 1);
      expect(api.searches.last, {
        ...api.searches.first,
        'start': '2027-04-13T09:00:00.000Z',
      });
      expect(find.text('Profil offer'), findsOneWidget);
      expect(find.text('Profil other'), findsNothing);
      expect(find.text('Consulter le devis'), findsOneWidget);
      expect(api.writes, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets('Offre retirée, aucune substitution ni demande', (t) async {
    final api = await _open(t);
    api.lost = true;
    await _tap(t, 'Voir les créneaux');
    await _tap(t, '09 h 00');
    expect(api.searches.length, 2);
    expect(find.textContaining('Aucune demande envoyée'), findsOneWidget);
    expect(find.text('Profil du répétiteur'), findsNothing);
    expect(api.writes, isEmpty);
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('Erreur puis agenda vide, la consultation reste accessible', (
    t,
  ) async {
    final api = await _open(t);
    api.failed = true;
    await _tap(t, 'Voir les créneaux');
    expect(find.text('Chargement impossible'), findsOneWidget);
    api.failed = false;
    api.empty = true;
    await _tap(t, 'Réessayer');
    expect(find.textContaining('Aucun créneau compatible'), findsOneWidget);
    expect(api.searches.length, 1);
    expect(api.writes, isEmpty);
    await t.pumpWidget(const SizedBox.shrink());
  });
}
