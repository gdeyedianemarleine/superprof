import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/allowance_desk.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  final writes = <Data>[];
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    expect(route, 'me/allowance');
    if (body != null) {
      writes.add(body);
      return {};
    }
    final used = writes.isEmpty ? 0 : 90;
    return <String, dynamic>{
      'active': true,
      'total': 120,
      'used': used,
      'remaining': 120 - used,
      'enrollment': 'e',
      'expires': '2026-07-01T00:00:00Z',
      'items': <Data>[
        {
          'booking': 'b',
          'version': 7,
          'learner': 'Aya',
          'subject': 'Français',
          'start': '2026-06-11T13:00:00Z',
          'minutes': 90,
          'applied': used > 0,
        },
      ],
    };
  }
}

void main() {
  testWidgets('A182 · consentement explicite et solde recalculé à 320 px', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final api = _Api();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AllowanceDesk(api: api)),
      ),
    );
    await t.pumpAndSettle();
    Future<void> tap(String text) async {
      await t.ensureVisible(find.text(text));
      await t.pumpAndSettle();
      await t.tap(find.text(text));
      await t.pumpAndSettle();
    }

    await tap('Utiliser mes heures');
    await tap('Annuler');
    expect(api.writes, isEmpty);
    await tap('Utiliser mes heures');
    await tap('Confirmer le décompte');
    expect(api.writes.single, {
      'booking': 'b',
      'enrollment': 'e',
      'version': 7,
      'minutes': 90,
    });
    expect(find.text('30 min disponibles'), findsOneWidget);
    expect(find.text('Utiliser mes heures'), findsNothing);
  });
}
