import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/campaign_desk.dart';
import 'package:minprof/features/account/marketing_optouts.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  final writes = <Data>[];
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (body != null) writes.add(body);
    if (route == 'admin/marketing-optouts') {
      return <String, dynamic>{
        'subscribed': 12,
        'announcement': 8,
        'newsletter': 10,
        'pending': writes.isEmpty ? 1 : 0,
        'items': <Data>[
          if (writes.isEmpty)
            {'id': 'private', 'created': '2026-01-04T16:00:00Z'},
        ],
      };
    }
    if (route == 'me/marketing-optout-request')
      return <String, dynamic>{'granted': false};
    return <String, dynamic>{
      'items': [],
      'more': false,
      'preferences': <String, dynamic>{
        'announcement': writes.isEmpty,
        'newsletter': false,
        'granted': writes.isEmpty,
        'version': 'consent',
        'city': null,
        'city_name': '',
      },
    };
  }
}

Future<void> _tap(WidgetTester t, String label) async {
  final target = find.text(label);
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('A205 · assistance sur demande et confirmation explicite', (
    t,
  ) async {
    final api = _Api();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: CampaignDesk(api: api, admin: false)),
      ),
    );
    await t.pumpAndSettle();
    await _tap(t, 'Me désabonner avec vérification administrative');
    expect(api.writes, isEmpty);
    await _tap(t, 'Me désabonner et demander le contrôle');
    expect(api.writes.single, {'version': 'consent'});
    expect(find.text('Me désabonner de tout'), findsNothing);
  });
  for (final width in [320.0, 1200.0]) {
    testWidgets(
      'E047 · seules les demandes en attente sont actionnables à $width',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = Size(width, 760);
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final api = _Api();
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(body: MarketingOptouts(api: api)),
          ),
        );
        await t.pumpAndSettle();
        expect(find.text('12 abonné(s)'), findsOneWidget);
        expect(find.textContaining('private'), findsNothing);
        await _tap(t, 'Contrôler le retrait');
        expect(api.writes, isEmpty);
        await _tap(t, 'Vérifier et clôturer');
        expect(api.writes.single, {'request': 'private'});
        expect(find.text('Aucune demande en attente.'), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  }
}
