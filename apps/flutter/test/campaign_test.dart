import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/campaign_desk.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  final writes = <Data>[];
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (body != null) writes.add(body);
    return <String, dynamic>{
      'items': [],
      'more': false,
      'preferences': <String, dynamic>{
        'announcement': writes.isEmpty,
        'newsletter': false,
        'granted': writes.isEmpty,
        'version': 'v1',
        'city': null,
        'city_name': '',
      },
    };
  }
}

void main() {
  testWidgets('A205 · désabonnement explicite et immédiat', (t) async {
    final api = _Api();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: CampaignDesk(api: api, admin: false)),
      ),
    );
    await t.pumpAndSettle();
    expect(api.writes, isEmpty);
    await t.tap(find.text('Me désabonner de tout'));
    await t.pumpAndSettle();
    expect(api.writes.single, {
      'version': 'v1',
      'newsletter': false,
      'announcement': false,
      'city': null,
    });
    expect(find.text('Me désabonner de tout'), findsNothing);
    await t.tap(find.text('Mes préférences'));
    await t.pumpAndSettle();
    expect(
      t
          .widgetList<Checkbox>(find.byType(Checkbox))
          .every((c) => c.value == false),
      isTrue,
    );
  });
  testWidgets('A190 · modèle non diffusé par défaut', (t) async {
    final api = _Api();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: CampaignDesk(api: api, admin: true)),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Nouvelle campagne'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).at(0), 'Lecture');
    await t.enterText(find.byType(TextField).at(1), 'Séance de lecture.');
    await t.pumpAndSettle();
    await t.tap(find.text('Enregistrer le modèle'));
    await t.pumpAndSettle();
    expect(api.writes.single['start'], isNull);
    expect(api.writes.single['end'], isNull);
    expect(api.writes.single['title'], 'Lecture');
  });
}
