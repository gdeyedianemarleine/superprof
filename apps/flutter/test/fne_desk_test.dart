import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/fne_desk.dart';
import 'package:minprof/network.dart';

const row = <String, dynamic>{
  'number': 'R-AAAAAAAAAAAAAAAAAAAAAAAA',
  'amount': 10000,
  'source': 'lesson',
  'kind': 'receipt',
  'original': '',
};
const url = 'https://fne.dgi.gouv.ci/verification/token';

class _Api extends Api {
  final routes = <Uri>[];
  final writes = <Data>[];

  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    routes.add(Uri.parse(route));
    if (body != null) writes.add(body);

    return {
      ...row,
      'originalReference': '',
      'linked': writes.isNotEmpty,
      'url': writes.isEmpty ? '' : url,
      'reference': writes.isEmpty ? '' : 'REF-1234',
    };
  }
}

void main() {
  test('Seuls les liens DGI directs sont autorisés', () {
    expect(officialFneLink(url), isNotNull);
    for (final unsafe in [
      'https://fne.dgi.gouv.ci.fake.org/verification',
      'http://fne.dgi.gouv.ci/token',
      'https://fne.dgi.gouv.ci:8080/token',
      'https://fne.dgi.gouv.ci@fake.org/token',
      'https://fne.dgi.gouv.ci/',
      '$url#test',
      '$url?forward=test',
      '$url?token=a&token=b',
      '$url/%2E%2E/token',
      '$url?redirect=https://fake.org',
    ]) {
      expect(officialFneLink(unsafe), isNull);
    }
  });
  for (final admin in [true, false]) {
    testWidgets('FNE · accès et confirmation · admin $admin', (t) async {
      t.view.physicalSize = Size(admin ? 360 : 320, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final api = _Api();
      await t.pumpWidget(
        MaterialApp(
          home: FneDesk(
            api: api,
            admin: admin,
            month: '2026-01',
            document: row,
            session: api.sessionId,
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(api.routes.single.path, admin ? 'admin/fne' : 'me/fne');
      expect(api.routes.single.queryParameters, {
        'month': '2026-01',
        'number': row['number'],
      });
      if (!admin) {
        expect(find.text('Pièce en attente'), findsOneWidget);
        expect(find.byType(TextFormField), findsNothing);
        expect(api.writes, isEmpty);
        return;
      }
      Future<void> click(Finder f) async {
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      final fields = find.byType(TextFormField);
      await t.enterText(fields.first, 'REF-1234');
      await t.enterText(fields.last, url);
      await click(find.byType(Checkbox));
      await click(find.text('Rattacher la pièce'));
      await click(find.text('Annuler'));
      expect(api.writes, isEmpty);
      await click(find.text('Rattacher la pièce'));
      await click(find.text('Confirmer'));
      expect(api.writes.single, {
        'number': row['number'],
        'month': '2026-01',
        'amount': 10000,
        'reference': 'REF-1234',
        'url': url,
        'checked': true,
      });
      expect(find.text('Pièce rattachée'), findsOneWidget);
      expect(fields, findsNothing);
      expect(t.takeException(), isNull);
    });
  }
}
