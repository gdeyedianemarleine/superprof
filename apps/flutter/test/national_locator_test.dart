import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:minprof/features/discovery/national.dart';
import 'package:minprof/network.dart';

const town = {'name': 'Grand-Lahou', 'kind': 'ville', 'region': 'Grands-Ponts'};

class LocationApi extends Api {
  final calls = <String>[];
  Data? sent;
  Completer<Data>? delay;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    calls.add(route);
    sent = body;
    if (delay != null) return delay!.future;
    return body == null
        ? {
            'items': [town],
          }
        : {
            ...town,
            'distance_m': 36,
            'boundary': 'Grand-Lahou',
            'boundary_id': 19619172,
            'boundary_uncertain': true,
          };
  }
}

Position fix({double accuracy = 12, double latitude = 5.13825}) => Position(
  longitude: -5.02123,
  latitude: latitude,
  timestamp: DateTime.now(),
  accuracy: accuracy,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

void main() {
  late LocationApi api;
  late StreamController<Position> stream;
  Future<void> mount(WidgetTester tester) async {
    api = LocationApi();
    stream = StreamController<Position>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: NationalLocator(
              api: api,
              city: 'Abidjan',
              areas: const ['Cocody'],
              allowAddress: true,
              watch: () => stream.stream,
            ),
          ),
        ),
      ),
    );
    expect(stream.hasListener, isFalse);
    expect(api.calls, isEmpty);
  }

  Future<void> start(WidgetTester tester) async {
    await mount(tester);
    await tester.tap(find.text('Accepter et me localiser'));
    await tester.pump();
    expect(stream.hasListener, isTrue);
  }

  testWidgets(
    'La recherche nationale fonctionne sans GPS ni modification du domicile',
    (tester) async {
      await mount(tester);
      await tester.enterText(find.byType(TextField), 'grand');
      await tester.enterText(find.byType(TextField), 'grand-lahou');
      await tester.pump(const Duration(milliseconds: 360));
      await tester.pump();
      expect(api.calls, ['locations?q=grand-lahou']);
      expect(stream.hasListener, isFalse);
      expect(find.text('Grand-Lahou'), findsOneWidget);
      expect(find.text('Préparer un lieu de cours ici'), findsNothing);
    },
  );
  testWidgets(
    'Consentement, coordonnées arrondies, limitation des appels et arrêt',
    (tester) async {
      await start(tester);
      stream.add(fix());
      await tester.pump();
      expect(api.calls, ['locations/reverse']);
      expect(api.sent, {'lat': 5.138, 'lon': -5.021, 'consent': true});
      expect(find.text('Grand-Lahou'), findsOneWidget);
      expect(find.text('Zone indicative · Grand-Lahou'), findsOneWidget);
      expect(find.text('Limites à confirmer sur place.'), findsOneWidget);
      stream.add(fix(latitude: 5.139));
      stream.add(fix(latitude: 5.140));
      await tester.pump();
      expect(api.calls.length, 1);
      await tester.pump(const Duration(seconds: 2));
      expect(api.sent!['lat'], 5.14);
      expect(api.calls.length, 2);
      await tester.tap(find.text('Arrêter la localisation'));
      await tester.pump();
      expect(stream.hasListener, isFalse);
      expect(find.text('Grand-Lahou'), findsNothing);
    },
  );
  testWidgets('Les sources divergentes restent indicatives', (tester) async {
    await start(tester);
    api.delay = Completer<Data>();
    stream.add(fix());
    await tester.pump();
    api.delay!.complete({
      ...town,
      'boundary': 'Lahou-Kpanda',
      'boundary_uncertain': true,
      'distance_m': 38,
    });
    await tester.pump();
    expect(find.text('Grand-Lahou'), findsOneWidget);
    expect(find.text('Zone indicative · Lahou-Kpanda'), findsOneWidget);
    expect(find.textContaining('Vérifiez la commune'), findsOneWidget);
    await tester.tap(find.text('Arrêter la localisation'));
    await tester.pump();
  });
  testWidgets('Une réponse tardive après mise en arrière-plan reste ignorée', (
    tester,
  ) async {
    await start(tester);
    api.delay = Completer<Data>();
    stream.add(fix());
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(stream.hasListener, isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    api.delay!.complete({...town, 'distance_m': 8});
    await tester.pump();
    expect(find.text('Grand-Lahou'), findsNothing);
  });
  testWidgets('Aucune position imprécise ou étrangère transmise', (
    tester,
  ) async {
    await start(tester);
    stream.add(fix(accuracy: 700));
    await tester.pump();
    expect(find.textContaining('Signal imprécis'), findsOneWidget);
    stream.add(fix(latitude: 14));
    await tester.pump();
    expect(stream.hasListener, isFalse);
    expect(api.calls, isEmpty);
  });
  testWidgets('Arrêt automatique de la localisation', (tester) async {
    await start(tester);
    stream.add(fix());
    await tester.pump();
    await tester.pump(const Duration(minutes: 5));
    expect(stream.hasListener, isFalse);
  });
}
