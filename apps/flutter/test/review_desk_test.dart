import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/review_desk.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  String state = 'none';
  String route = '';
  Data? sent;
  @override
  Future<dynamic> call(String path, [Data? body, String? method]) async {
    if (body != null) {
      route = path;
      sent = body;
      state = body['publish'] == null ? 'pending' : 'done';
      return {};
    }
    return <String, dynamic>{
      'more': false,
      'items': [
        if (state != 'done')
          <String, dynamic>{
            'id': 'a',
            'at': '2026-08-01T14:00:00Z',
            'subject': 'Mathématiques',
            'version': 2,
            'rating': 4,
            'review': 'Cours clair',
            'state': state,
            'text': 'Merci pour cet avis.',
          },
      ],
    };
  }
}

void main() {
  Future<void> open(WidgetTester t, _Api api, String role, double width) async {
    await t.binding.setSurfaceSize(Size(width, 760));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReviewDesk(api: api, role: role),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, String text) async {
    await t.ensureVisible(find.text(text));
    await t.pumpAndSettle();
    await t.tap(find.text(text));
    await t.pumpAndSettle();
  }

  testWidgets('320 px · réponse unique après confirmation', (t) async {
    final api = _Api();
    await open(t, api, 'teacher', 320);
    await tap(t, 'Répondre');
    expect(api.sent, isNull);
    await t.enterText(find.byType(TextFormField), 'Merci pour cet avis.');
    await t.pumpAndSettle();
    await tap(t, 'Soumettre');
    expect(api.route, 'reviews/a/reply');
    expect(api.sent, {'version': 2, 'text': 'Merci pour cet avis.'});
    expect(find.text('En attente de relecture'), findsOneWidget);
    expect(find.text('Répondre'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('Lecture par le parent sans droit de décision', (t) async {
    final api = _Api()..state = 'published';
    await open(t, api, 'parent', 360);
    expect(find.text('Réponse publiée'), findsOneWidget);
    expect(find.text('Merci pour cet avis.'), findsOneWidget);
    expect(find.text('Publier'), findsNothing);
    expect(find.text('Répondre'), findsNothing);
  });

  for (final publish in [true, false]) {
    testWidgets('Assistance · publication $publish', (t) async {
      final api = _Api()..state = 'pending';
      await open(t, api, 'support', publish ? 1200 : 360);
      await tap(t, publish ? 'Publier' : 'Refuser');
      expect(api.sent, isNull);
      if (!publish) await tap(t, 'Confidentialité');
      await tap(t, 'Confirmer');
      expect(api.route, 'admin/review-replies/a');
      expect(api.sent, {
        'version': 2,
        'publish': publish,
        'reason': publish ? '' : 'Confidentialité',
      });
      expect(find.text('Aucune réponse à examiner.'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
