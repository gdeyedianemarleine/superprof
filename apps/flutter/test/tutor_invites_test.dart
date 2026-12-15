import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/tutor_invites.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  String? posted;
  Data? fields;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (body != null) {
      posted = route;
      fields = body;
    }
    return <String, dynamic>{
      'page': 1,
      'pages': 1,
      'languages': ['Dioula', 'Français'],
      'items': [
        {
          'id': 'invite',
          'account': 'ABCD1234',
          'kind': 'join',
          'language': 'Dioula',
          'expires': '2026-06-13T14:00:00Z',
          'version': 1,
          'state': posted == null ? 'pending' : 'accepted',
        },
      ],
    };
  }
}

void main() {
  Future<void> tap(WidgetTester t, String label) async {
    final target = find.text(label).last;
    await t.ensureVisible(target);
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pumpAndSettle();
  }

  for (final admin in [true, false]) {
    testWidgets('Invitation avec consentement explicite · admin $admin', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(admin ? 1024 : 320, 850);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      final api = _Api();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TutorInvites(api: api, admin: admin),
          ),
        ),
      );
      await t.pumpAndSettle();
      if (admin) {
        await tap(t, 'Modification');
        await t.enterText(find.byType(TextField), 'ABCDEF12');
        await t.tap(find.byType(DropdownButtonFormField<String>));
        await t.pumpAndSettle();
        await tap(t, 'Dioula');
        await tap(t, 'Proposer');
      } else {
        await tap(t, 'Accepter');
        await tap(t, 'Retour');
        await tap(t, 'Accepter');
      }
      expect(api.posted, isNull);
      await tap(t, 'Confirmer');
      expect(
        api.posted,
        admin ? 'admin/tutor-invites' : 'me/tutor-invites/invite/reply',
      );
      expect(
        api.fields,
        admin
            ? {'reference': 'ABCDEF12', 'language': 'Dioula', 'kind': 'edit'}
            : {'accept': true, 'version': 1},
      );
      if (!admin)
        expect(
          find.textContaining('Connectez-vous comme répétiteur'),
          findsOneWidget,
        );
      expect(t.takeException(), isNull);
    });
  }
}
