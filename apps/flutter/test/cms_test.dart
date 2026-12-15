import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/cms_desk.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  final writes = <Data>[];
  bool failure = false;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (failure) {
      failure = false;
      throw 'Connexion interrompue';
    }
    if (body != null) {
      writes.add(body);
      return {};
    }
    return <String, dynamic>{
      'page': 1,
      'updated': '2026-10-01T12:00:00Z',
      'more': false,
      'items': [
        <String, dynamic>{
          'kind': 'faq',
          'id': 'id',
          'slug': 'aide',
          'title': 'Comment réserver ?',
          'description': 'Premiers pas',
          'body': 'Choisir un cours.',
          'number': 2,
          'version': 4,
          'published': 1,
          'published_at': '2026-09-10T12:00:00Z',
        },
      ],
    };
  }
}

void main() {
  for (final width in [360, 768, 1440]) {
    testWidgets('P208 · FAQ en lecture seule à $width', (t) async {
      final api = _Api()..failure = true;
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width.toDouble(), 840);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CmsDesk(api: api, public: true, category: 'faq'),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Réessayer'));
      await t.tap(find.text('Réessayer'));
      await t.pumpAndSettle();
      expect(find.text('Modifier'), findsNothing);
      await t.ensureVisible(find.text('Comment réserver ?'));
      await t.tap(find.text('Comment réserver ?'));
      await t.pumpAndSettle();
      expect(find.text('Choisir un cours.'), findsOneWidget);
      expect(api.writes, isEmpty);
    });
  }
  testWidgets('A249 A250 · publication uniquement après confirmation', (
    t,
  ) async {
    final api = _Api();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: CmsDesk(api: api)),
      ),
    );
    await t.pumpAndSettle();
    for (final label in ['Annuler', 'Publier']) {
      await t.ensureVisible(find.text('Prévisualiser et publier'));
      await t.pumpAndSettle();
      await t.tap(find.text('Prévisualiser et publier'));
      await t.pumpAndSettle();
      expect(api.writes, isEmpty);
      expect(find.text('Choisir un cours.'), findsOneWidget);
      await t.tap(find.text(label));
      await t.pumpAndSettle();
    }
    expect(api.writes.single, {'action': 'publish', 'number': 2, 'version': 4});
  });
}
