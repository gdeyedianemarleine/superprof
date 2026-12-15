import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/curriculum_desk.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  final calls = <String>[];
  Data? posted;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    calls.add(route);
    if (body != null) posted = body;
    return <String, dynamic>{
      'page': 1,
      'pages': 1,
      'subjects': ['Chimie'],
      'items': [
        {
          'id': 'entry',
          'title': 'Calcul',
          'version': 1,
          'kind': 'program',
          'year': '2025-2026',
          'published': true,
          'details': <String, dynamic>{
            'partner': false,
            'grade': '3e',
            'cycle': 'Collège',
            'subject': 'Chimie',
            'series': '',
            'competency': 'Calculer',
            'objective': 'Déduire une masse',
            'issuer': 'Organisme',
            'source': 'Référence',
            'documentDate': '2025-03-02',
          },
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

  for (final admin in [false, true]) {
    testWidgets('Référentiel pédagogique · administration $admin', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(admin ? 1024 : 320, 960);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      final api = _Api();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CurriculumDesk(api: api, admin: admin),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('Déduire une masse'), findsOneWidget);
      if (admin) {
        await tap(t, 'Réviser');
        final publish = find.widgetWithText(FilledButton, 'Publier');
        expect(t.widget<FilledButton>(publish).onPressed, isNull);
        await tap(t, 'J’ai contrôlé la source et le contenu.');
        await tap(t, 'Publier');
        expect(api.posted!['version'], 1);
        expect(api.posted!['checked'], true);
        expect(api.posted!['details']['source'], 'Référence');
        await tap(t, 'Historique');
        expect(api.calls.last, 'admin/curriculum/entry?page=1');
        expect(find.text('Retirer'), findsNothing);
        await tap(t, 'Retour au catalogue');
        await tap(t, 'Retirer');
        await tap(t, 'Confirmer');
        expect(api.posted, {'withdraw': true, 'version': 1});
      } else {
        expect(find.text('Réviser'), findsNothing);
        expect(find.text('Ajouter une fiche'), findsNothing);
        await t.enterText(find.byType(TextField).first, 'Calcul');
        await tap(t, 'Filtrer');
        expect(api.calls.last, 'me/curriculum?page=1&kind=program&q=Calcul');
        expect(api.posted, isNull);
      }
      expect(t.takeException(), isNull);
    });
  }
}
