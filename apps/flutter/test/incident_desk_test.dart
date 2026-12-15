import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/incident_desk.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  final calls = <Data>[];
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (body != null) {
      calls.add(body);
      return <String, dynamic>{
        'detail': body['action'] == 'read' ? 'Faits confidentiels' : '',
      };
    }
    const date = '2026-05-03T15:00:00Z';
    final courses = route.contains('/courses');
    return <String, dynamic>{
      'page': 1,
      'pages': 1,
      'items': courses
          ? [
              {'id': 'lesson', 'start': date, 'subject': 'Chimie'},
            ]
          : [
              {
                'id': 'case',
                'course': date,
                'category': 'minor',
                'state': 'active',
                'version': 2,
                'created': date,
                'claimable': false,
                'mine': true,
                'mayWarn': true,
                'warned': false,
              },
            ],
    };
  }
}

void main() {
  Future<void> tap(WidgetTester t, String text) async {
    final target = find.text(text).last;
    await t.ensureVisible(target);
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pumpAndSettle();
  }

  for (final admin in [true, false]) {
    testWidgets('Signalement privé · admin $admin', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(admin ? 1024 : 320, 880);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      final api = _Api();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: IncidentDesk(api: api, admin: admin),
          ),
        ),
      );
      await t.pumpAndSettle();
      if (admin) {
        expect(find.text('Faits confidentiels'), findsNothing);
        await tap(t, 'Consulter les faits');
        expect(api.calls, isEmpty);
        await tap(t, 'Confirmer');
        expect(find.text('Faits confidentiels'), findsOneWidget);
        await tap(t, 'Masquer');
        await tap(t, 'Avertir le répétiteur');
        await tap(t, 'Retour');
        expect(api.calls.single, {'action': 'read', 'version': 2});
      } else {
        expect(find.text('Consulter les faits'), findsNothing);
        await tap(t, 'Signaler un incident');
        await tap(t, 'Choisir cette séance');
        await tap(t, 'Protection d’un mineur');
        await t.enterText(find.byType(TextField), 'Faits confidentiels');
        await t.pumpAndSettle();
        await tap(t, 'Envoyer à MINPROF');
        expect(api.calls.single, {
          'booking': 'lesson',
          'category': 'minor',
          'detail': 'Faits confidentiels',
        });
      }
      expect(find.text('Faits confidentiels'), findsNothing);
      expect(t.takeException(), isNull);
    });
  }
}
