import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/recruitment_desk.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  List<Data> items = [];
  final writes = <Data>[];
  final calls = <Uri>[];
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    calls.add(Uri.parse(route));
    if (body != null) {
      writes.add(body);
      items = [];
      return <String, dynamic>{};
    }

    return <String, dynamic>{
      'page': 1,
      'pages': 1,
      'total': items.length,
      'subscribed': false,
      'items': items,
      'updated': '2026-10-01T12:00:00Z',
    };
  }
}

void main() {
  testWidgets('Publication soumise à confirmation', (tester) async {
    final api = _Api()
      ..items = [
        {
          'id': 'id',
          'title': 'Enseignement',
          'school': 'École',
          'subject': 'Anglais',
          'area': 'Bouaké',
          'qualification': 'Licence',
          'description': 'Cours',
          'deadline': '2027-07-31',
          'state': 'draft',
          'kind': 'job',
          'steps': 0,
        },
      ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: RecruitmentDesk(api: api)),
      ),
    );
    await tester.pumpAndSettle();
    final publish = find.text('Valider et publier');
    await tester.ensureVisible(publish);
    await tester.tap(publish);
    await tester.pumpAndSettle();
    expect(api.writes, isEmpty);
    await tester.tap(find.text('Valider'));
    await tester.pumpAndSettle();
    expect(api.calls[1].path, 'careers/id');
    expect(api.writes.single, {'action': 'publish'});
    expect(find.text('Aucun résultat pour cette sélection.'), findsOneWidget);
  });

  for (final width in [360, 768, 1440]) {
    for (final teacher in [true, false]) {
      testWidgets('Recrutement $width répétiteur $teacher', (tester) async {
        tester.view.physicalSize = Size(width.toDouble(), 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final api = _Api();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: RecruitmentDesk(api: api, teacher: teacher),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Nouvelle annonce'),
          teacher ? findsNothing : findsOneWidget,
        );
        expect(find.text('Favoris'), teacher ? findsOneWidget : findsNothing);
        await tester.tap(find.text('Formation'));
        await tester.pumpAndSettle();
        expect(api.calls.last.queryParameters['kind'], 'course');
        await tester.tap(find.text(teacher ? 'Favoris' : 'Candidatures'));
        await tester.pumpAndSettle();
        expect(
          api.calls.last.path,
          teacher ? 'careers' : 'career-applications',
        );
        if (teacher) expect(api.calls.last.queryParameters['favorites'], '1');
        expect(tester.takeException(), isNull);
      });
    }
  }
}
