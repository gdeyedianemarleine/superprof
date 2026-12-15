import 'package:minprof/features/account/location_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/operations.dart';
import 'package:minprof/network.dart';

class ZoneApi extends Api {
  Data? change;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (route == 'locations?q=Grand')
      return {
        'items': [
          {
            'id': 2288105,
            'name': 'Grand-Lahou',
            'kind': 'ville',
            'region': 'Grands-Ponts',
            'lat': 5.13825,
            'lon': -5.02123,
          },
        ],
      };
    if (route == 'admin/zones') change = body;
    return {};
  }
}

void main() {
  testWidgets('Chercher dans 10 000 secteurs sans les afficher tous', (
    t,
  ) async {
    String choice = 'Centre';
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AreaSelector(
            areas: [
              choice,
              ...List.generate(10000, (i) => 'Secteur $i'),
              'Grand-Lahou',
            ],
            initial: choice,
            onSelected: (v) => choice = v,
          ),
        ),
      ),
    );
    await t.tap(find.text('Secteur · Centre'));
    await t.pumpAndSettle();
    expect(find.byType(ListTile).evaluate().length, lessThan(40));
    await t.enterText(find.byType(TextField), 'lahou');
    await t.pumpAndSettle();
    await t.tap(find.text('Grand-Lahou'));
    await t.pumpAndSettle();
    expect(choice, 'Grand-Lahou');
  });

  testWidgets('Ouvrir un secteur après recherche et confirmation', (t) async {
    final api = ZoneApi();
    var calls = 0;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ZoneManager(
              api: api,
              rows: const [],
              onRefresh: () => calls++,
            ),
          ),
        ),
      ),
    );
    Future<void> click(String name) async {
      await t.ensureVisible(find.text(name));
      await t.tap(find.text(name));
      await t.pump();
      await t.pump(const Duration(milliseconds: 450));
    }

    await t.enterText(find.byType(TextField), 'Grand');
    await t.pump();
    await click('Chercher le repère');
    await click('Grand-Lahou');
    await t.enterText(find.byType(TextField).at(1), 'Exemple');
    await t.pump();
    await click('Ouvrir le secteur');
    expect(api.change, isNull);
    await click('Confirmer');
    expect(calls, 1);
    expect(api.change, {'place': 2288105, 'district': 'Exemple', 'sector': ''});
  });
}
