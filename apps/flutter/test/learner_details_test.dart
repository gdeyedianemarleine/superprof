import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  final writes = <Data>[];
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (body != null) {
      expect(method, 'PUT');
      expect(route, 'household/learners/a/details');
      writes.add(body);
      if (writes.length == 1) throw 'Réseau indisponible';
      return {};
    }
    return <String, dynamic>{
      'version': 5,
      'fields': <String, dynamic>{'age': 9},
      'page': 1,
      'pages': 1,
      'history': [],
    };
  }
}

void main() {
  testWidgets(
    'Fiche privée : validation et conservation des saisies après erreur',
    (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = _Api();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: LearnerDetailsPanel(
                api: api,
                learner: const {'id': 'a', 'nickname': 'A', 'grade': 'CM2'},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final age = find.byKey(const ValueKey('age'));
      final school = find.byKey(const ValueKey('school'));
      await tester.enterText(school, 'Établissement');
      await tester.enterText(age, '0');
      Future<void> submit() async {
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        final save = find.text('Enregistrer la fiche privée');
        await tester.ensureVisible(save);
        await tester.pumpAndSettle();
        await tester.tap(save);
        await tester.pumpAndSettle();
      }

      await submit();
      expect(api.writes, isEmpty);
      await tester.ensureVisible(age);
      await tester.enterText(age, '11');
      await submit();
      expect(find.text('Réseau indisponible'), findsOneWidget);
      expect(find.text('Établissement'), findsWidgets);
      expect(api.writes.single['version'], 5);
      expect(api.writes.single['fields']['school'], 'Établissement');
      expect(api.writes.single['fields']['age'], 11);
    },
  );
}
