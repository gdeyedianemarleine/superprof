import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/homework_desk.dart';
import 'package:minprof/network.dart';
import 'package:minprof/ui.dart';

class _Api extends Api {
  Data? submission;
  bool fail = false;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (fail) throw 'Réseau interrompu';
    if (body != null) {
      submission = body;
      return {'version': 2};
    }
    return <String, dynamic>{
      'page': 1,
      'pages': 1,
      'updated': '2026-01-01T10:00:00Z',
      'today': '2026-01-01',
      'items': [
        <String, dynamic>{
          'id': 'a',
          'version': 1,
          'subject': 'Mathématiques',
          'learner': 'Élève',
          'start': '2025-12-30T09:00:00Z',
          'exercise': 'Tracer un cercle',
          'due': '2025-12-31',
          'state': 'pending',
          'late': true,
        },
      ],
    };
  }
}

void main() {
  for (final width in [360.0, 768.0, 1440.0]) {
    testWidgets('P168 R105 · remise et devoir en retard à $width', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 920);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final api = _Api()..fail = true;
      final parent = width != 768;
      await t.pumpWidget(
        MaterialApp(
          theme: theme(),
          home: Scaffold(
            body: HomeworkDesk(api: api, parent: parent),
          ),
        ),
      );
      await t.pumpAndSettle();
      api.fail = false;
      await t.tap(find.text('Réessayer'));
      await t.pumpAndSettle();
      expect(find.text('En retard'), findsNWidgets(2));
      expect(find.text('Corriger'), findsNothing);
      final button = find.text(
        parent ? 'Marquer comme fait' : 'Modifier le devoir',
      );
      await t.ensureVisible(button);
      await t.tap(button);
      await t.pumpAndSettle();
      await t.enterText(
        find.byType(TextFormField),
        'Cercle de rayon cinq centimètres',
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Envoyer'));
      await t.pumpAndSettle();
      expect(api.submission!['action'], parent ? 'done' : 'assign');
      expect(api.submission!['version'], 1);
      if (!parent) expect(api.submission!['due'], '2026-01-01');
      expect(t.takeException(), isNull);
    });
  }
}
