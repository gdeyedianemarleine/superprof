import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/guardian_desk.dart';
import 'package:minprof/network.dart';
import 'package:minprof/ui.dart';

class FamilyApi extends Api {
  Data? input;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    expect(route, 'me/guardians');
    if (body != null) {
      input = body;
      return {'code': 'ABCDEF12345678', 'id': 'a12345678'};
    }
    return <String, dynamic>{
      'children': [
        {'id': 'c', 'nickname': 'Élève', 'grade': 'CM1'},
      ],
      'items': [],
    };
  }
}

void main() {
  for (final width in [360.0, 768.0, 1440.0]) {
    testWidgets('P033 invitation explicite et code éphémère $width', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 850);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final api = FamilyApi();
      await t.pumpWidget(
        MaterialApp(
          theme: theme(),
          home: Scaffold(body: GuardianDesk(api: api)),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Élève · CM1'));
      await t.pumpAndSettle();
      expect(api.input, isNull);
      await t.enterText(find.byType(TextField), '0700000000');
      await t.tap(find.text('Créer le code'));
      await t.pumpAndSettle();
      expect(api.input, {'phone': '0700000000', 'child': 'c'});
      expect(find.text('ABCDEF12345678'), findsOneWidget);
      await t.tap(find.text('Fermer'));
      await t.pumpAndSettle();
      expect(find.text('ABCDEF12345678'), findsNothing);
    });
  }
}
