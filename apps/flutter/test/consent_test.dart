import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/consent.dart';
import 'package:minprof/network.dart';
import 'package:minprof/ui.dart';

class ConsentApi extends Api {
  final events = <Data>[];
  final log = <String>[];
  bool fail = false;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    expect(route, 'consents');
    if (body == null) return events;
    log.add('${body['purpose']} ${body['granted']}');
    if (fail) throw 'offline';
    events.add({...body, 'created': '2026-12-15T10:00:00Z', 'version': 1});
    return {};
  }
}

Future<void> show(WidgetTester tester, ConsentApi api) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: theme(),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConsentPanel(
            api: api,
            onGpsRevoked: () async {
              api.log.add('stop');
            },
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> press(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Retrait GPS et historique isolé avec texte doublé', (t) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final api = ConsentApi();
    api.events.addAll([
      {
        'purpose': 'gps',
        'granted': true,
        'created': '2026-12-14T01:00:00+01:00',
        'version': 2,
      },
      {
        'purpose': 'marketing',
        'granted': false,
        'created': '2026-12-13T14:00:00Z',
        'version': 1,
      },
      {
        'purpose': 'gps',
        'granted': false,
        'created': '2026-11-11T00:00:00Z',
        'version': 1,
      },
    ]);
    await show(t, api);
    expect(find.text('Version 2 · 14/12/2026 à 00 h 00'), findsOneWidget);
    await press(t, find.text('Retirer mon accord'));
    expect(api.log, ['stop', 'gps false']);
    await press(t, find.text('Historique (3)'));
    expect(find.text('Version 2 · 14/12/2026 à 00 h 00'), findsOneWidget);
    expect(find.text('Version 1 · 13/12/2026 à 14 h 00'), findsOneWidget);
  });
  testWidgets('Choix explicites sans autorisation implicite', (t) async {
    final api = ConsentApi();
    await show(t, api);
    expect(api.log, isEmpty);
    expect(find.text('Aucun choix enregistré'), findsNWidgets(2));
    await press(t, find.text('Je refuse').first);
    await press(t, find.text('J’accepte').last);
    expect(api.log, ['stop', 'gps false', 'marketing true']);
  });
  testWidgets('Relecture après coupure, sans renvoi du choix', (t) async {
    final api = ConsentApi()..fail = true;
    await show(t, api);
    await press(t, find.text('J’accepte').last);
    expect(find.textContaining('pas confirmé'), findsOneWidget);
    await press(t, find.text('Actualiser'));
    expect(api.log, ['marketing true']);
    expect(find.text('Accord donné'), findsNothing);
  });
}
