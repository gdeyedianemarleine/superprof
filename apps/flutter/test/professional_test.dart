import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/professional_desk.dart';
import 'package:minprof/network.dart';
import 'package:minprof/ui.dart';

class _Api extends Api {
  Data? sent;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    expect(route, 'me/professional');
    if (body != null) {
      expect(method, 'PUT');
      sent = body;
    }
    return <String, dynamic>{
      'approved': true,
      'published': sent != null,
      'completion': 44,
      'version': 1,
      'stats': {'offers': 1, 'lessons': 2},
      'fields':
          sent?['fields'] ??
          {
            'title': 'Sciences',
            'methods': 'Observation',
            'presentation': 'Cours',
            'years': 0,
          },
    };
  }
}

void main() {
  for (final width in [360.0, 768.0, 1440.0]) {
    testWidgets('R031 · aperçu et accord explicite à $width', (t) async {
      t.view.physicalSize = Size(width, 820);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final api = _Api();
      await t.pumpWidget(
        MaterialApp(
          theme: theme(),
          home: Scaffold(body: ProfessionalDesk(api: api)),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Fiche privée'), findsOneWidget);
      final button = find.text('Prévisualiser avant publication');
      await t.ensureVisible(button);
      await t.pumpAndSettle();
      await t.tap(button);
      await t.pumpAndSettle();
      expect(api.sent, isNull);
      expect(find.byType(ProfessionalCard), findsOneWidget);
      await t.tap(find.text('Publier'));
      await t.pumpAndSettle();
      expect(api.sent?['version'], 1);
      expect(api.sent?['published'], true);
      expect(api.sent?['fields']['years'], 0);
      expect(t.takeException(), isNull);
    });
  }
}
