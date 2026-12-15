import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/alert_center.dart';
import 'package:minprof/features/account/inbox.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  bool expired = false;
  List<Data> events = [
    {
      'id': '1',
      'action': 'Séance validée',
      'resource': 'confidentiel',
      'created': '2026-04-02T00:15:00+02:00',
    },
    {'id': '2', 'action': 'Message', 'created': '2026-04-01T20:00:00Z'},
  ];
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    expect(route, 'alerts');
    expect(body, isNull);
    if (expired) throw SessionExpired();
    return events;
  }
}

void main() {
  testWidgets('Rappels et versements ouvrent uniquement les outils du rôle', (
    tester,
  ) async {
    final api = _Api();
    api.events[0]['action'] = 'Abonnement • Échéance dans 24 h';
    api.events[1]['action'] = 'Versement confirmé';
    final inbox = Inbox(api);
    addTearDown(inbox.dispose);
    await inbox.sync();
    var plans = 0, revenue = 0;
    Future<void> show(bool parent) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AlertCenter(
            inbox: inbox,
            actionLabel: (s) => s,
            onPlans: parent ? () => plans++ : null,
            onRevenue: parent ? null : () => revenue++,
          ),
        ),
      ),
    );
    await show(true);
    expect(find.text('Voir mes reversements'), findsNothing);
    await tester.tap(find.text('Voir mes formules'));
    await show(false);
    expect(find.text('Voir mes formules'), findsNothing);
    await tester.tap(find.text('Voir mes reversements'));
    expect([plans, revenue], [1, 1]);
  });
  testWidgets('Centre privé, recherche, lecture de session et actualisation', (
    tester,
  ) async {
    final api = _Api();
    final inbox = Inbox(api);
    addTearDown(inbox.dispose);
    await inbox.sync();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 320,
              child: AlertCenter(inbox: inbox, actionLabel: (s) => s),
            ),
          ),
        ),
      ),
    );
    expect(find.text('01/04/2026'), findsOneWidget);
    expect(find.text('22:15 GMT'), findsOneWidget);
    expect(find.textContaining('confidentiel'), findsNothing);
    await tester.enterText(find.byType(TextField), 'SEANCE');
    await tester.pumpAndSettle();
    expect(find.text('Séance validée'), findsOneWidget);
    expect(find.text('Message'), findsNothing);
    expect(find.text('Tout marquer comme lu'), findsNothing);
    await tester.tap(find.byTooltip('Effacer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tout marquer comme lu'));
    await tester.pumpAndSettle();
    expect(inbox.unread, 0);
    await tester.tap(find.text('Non lues (0)'));
    await tester.pumpAndSettle();
    expect(find.text('Tout est lu.'), findsOneWidget);
    api.events.insert(0, {'id': '3', 'action': 'Invitation'});
    await inbox.sync();
    await tester.pumpAndSettle();
    expect(find.text('Invitation'), findsOneWidget);
    expect(find.text('Message'), findsNothing);
    api.expired = true;
    await inbox.sync();
    await tester.pumpAndSettle();
    expect(find.text('Invitation'), findsNothing);
    expect(find.text('Actualisation impossible'), findsOneWidget);
  });
}
