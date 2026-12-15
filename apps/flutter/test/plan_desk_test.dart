import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/plan_desk.dart';
import 'package:minprof/network.dart';

class PlanApi extends Api {
  Data? payload;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (body != null) payload = body;
    return <String, dynamic>{
      'items': [
        <String, dynamic>{
          'name': 'Soutien',
          'tier': 'Premium',
          'trial': 7,
          'price': 5000,
          'hours': 10,
          'children': 2,
          'sponsor': '',
          'discount': 10,
          'days': 30,
          'id': 'p',
          'eligible': true,
          'version': 1,
          'published': true,
        },
      ],
      'more': false,
      'stats': {'free': 0, 'trial': 0, 'quotes': 0},
    };
  }
}

void main() {
  for (final admin in [true, false]) {
    testWidgets('Formules administrateur $admin', (t) async {
      final api = PlanApi();
      await t.binding.setSurfaceSize(Size(admin ? 1024 : 360, 850));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlanDesk(api: api, admin: admin),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Soutien'), findsOneWidget);
      if (admin) {
        await t.tap(find.text('Modifier'));
        await t.pumpAndSettle();
        expect(find.text('Nouvelle version de la formule'), findsOneWidget);
        expect(find.text('Essayer 7 jours'), findsNothing);
      } else {
        expect(find.text('Modifier'), findsNothing);
        await t.tap(find.text('Essayer 7 jours'));
        await t.pumpAndSettle();
        expect(api.payload, isNull);
        await t.tap(find.text('Commencer l’essai'));
        await t.pumpAndSettle();
        expect(api.payload, {
          'plan': 'p',
          'mode': 'trial',
          'version': 1,
          'coupon': '',
        });
      }
      expect(t.takeException(), isNull);
    });
  }
}
