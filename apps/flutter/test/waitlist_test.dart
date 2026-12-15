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

class _Socket extends Fake implements WebSocketChannel {
  @override
  final stream = StreamController<dynamic>().stream;
  @override
  final sink = _Sink();
  @override
  Future<void> get ready => Future.value();
}

class _Api extends Api {
  @override
  WebSocketChannel subscribe(String id) => _Socket();
  final writes = <String>[];
  bool refuse = false, networkError = false;
  Data? created;
  final Data row = {
    'id': 'w',
    'area': 'Cocody',
    'subject': 'Français',
    'grade': '3e',
    'radius': 5000,
    'duration': 90,
    'budget': 4900,
    'language': 'Français',
    'start': '2027-01-10T12:00:00Z',
    'expires': '2027-01-09T12:00:00Z',
  };

  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (body != null) writes.add(route);
    switch (route) {
      case 'me':
        return {
          'name': 'Parent',
          'role': 'parent',
          'subjects': ['Français'],
        };
      case 'household/learners':
        return [
          {'id': 'child', 'grade': '3e', 'nickname': 'Enfant'},
        ];
      case 'addresses':
        return [
          {
            'id': 'home',
            'area': 'Cocody',
            'confirmed': true,
            'label': 'Maison',
          },
        ];
      case 'searches':
        if (networkError) throw 'Recherche interrompue.';
        return {'id': 'search', 'version': 1, 'items': []};
      case 'me/waitlist':
        if (body == null)
          return {
            'items': <Data>[if (created != null) row],
            'limit': 5,
          };
        if (refuse)
          throw 'Une offre est déjà disponible. Actualisez la recherche.';
        created = body;
        return row;
      case 'me/waitlist/w':
        expect(method, 'DELETE');
        if (refuse) throw 'Retrait indisponible';
        created = null;
        return {'removed': true};
      default:
        return [];
    }
  }
}

Future<void> _open(WidgetTester t, _Api api, {double scale = 1}) async {
  t.view.physicalSize = const Size(360, 860);
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  await t.pumpWidget(
    ProviderScope(
      overrides: [transport.overrideWithValue(api)],
      child: const Minprof(),
    ),
  );
  await t.pumpAndSettle();
  await t.state<AppState>(find.byType(Shell)).visit(0);
  await t.pumpAndSettle();
}

Future<void> tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'Alerte explicite, critères du serveur et retrait, sans demande de cours',
    (t) async {
      final api = _Api();
      await _open(t, api);
      await tap(t, find.text('Créer une alerte'));
      expect(api.created, isNull);
      await tap(t, find.text('Activer l’alerte'));
      expect(api.created, {'search': 'search'});
      await t.drag(find.text("Créer une alerte"), const Offset(0, 800));
      await t.pumpAndSettle();
      await tap(t, find.byTooltip('Mes alertes de disponibilité'));
      expect(find.textContaining('4 900'), findsOneWidget);
      expect(find.textContaining('Cours le 10/01 à 12 h 00'), findsOneWidget);
      await tap(t, find.text('Désactiver l’alerte'));
      expect(find.text('Aucune alerte active'), findsOneWidget);
      expect(api.writes, ['searches', 'me/waitlist', 'me/waitlist/w']);
    },
  );
  testWidgets('Échec de retrait réessayable à texte doublé', (t) async {
    final api = _Api()
      ..created = {}
      ..refuse = true;
    await _open(t, api, scale: 2);
    await tap(t, find.byTooltip('Mes alertes de disponibilité'));
    await tap(t, find.text('Désactiver l’alerte'));
    expect(find.text('Retrait indisponible'), findsOneWidget);
    api.refuse = false;
    await tap(t, find.text('Désactiver l’alerte'));
    expect(find.text('Aucune alerte active'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('Refus si une offre est redevenue disponible', (t) async {
    final api = _Api()..refuse = true;
    await _open(t, api);
    await tap(t, find.text('Créer une alerte'));
    await tap(t, find.text('Activer l’alerte'));
    expect(
      find.textContaining('Une offre est déjà disponible.'),
      findsOneWidget,
    );
    expect(api.created, isNull);
  });
  testWidgets('Aucune création à partir d’une recherche interrompue', (
    t,
  ) async {
    final api = _Api()..networkError = true;
    await _open(t, api);
    expect(find.text('Créer une alerte'), findsNothing);
    expect(find.text('Réessayer'), findsOneWidget);
  });
}
