import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';

class BudgetApi extends Api {
  Data? saved;
  String route = '';
  @override
  Future<dynamic> call(String path, [Data? body, String? method]) async {
    route = path;
    if (method == 'PUT') saved = body;
    const when = '2026-02-01T00:00:00Z';
    return <String, dynamic>{
      'version': 1,
      'amount': 5000,
      'net': 5000,
      'gross': 5000,
      'refunded': 0,
      'alert': false,
      'updated': when,
      'pages': 1,
      'page': 1,
      'count': 1,
      'learners': [
        {'name': 'AB', 'amount': 5000},
      ],
      'subjects': [
        {'name': 'Mathématiques', 'amount': 5000},
      ],
      'items': [
        {
          'name': 'AB',
          'amount': 5000,
          'refunded': 0,
          'confirmed': when,
          'method': 'wave',
          'subject': 'Mathématiques',
          'receipt': true,
          'id': 'abc',
        },
      ],
      'planned': 0,
      'agenda': [],
    };
  }
}

void main() {
  for (final width in [360.0, 768.0, 1440.0]) {
    testWidgets('Budget, alerte, justificatif à largeur $width', (t) async {
      await t.binding.setSurfaceSize(Size(width, 800));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final api = BudgetApi();
      String? proof;
      await t.pumpWidget(
        MaterialApp(
          home: FamilyBudgetPage(
            api: api,
            receipt: (row) async {
              proof = row['id'];
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Budget atteint'), findsOneWidget);
      final first = api.route;
      await t.tap(find.byTooltip('Mois précédent'));
      await t.pumpAndSettle();
      expect(api.route, isNot(first));
      await t.enterText(find.byType(TextField), '7000');
      await t.ensureVisible(find.byType(SwitchListTile));
      await t.tap(find.byType(SwitchListTile));
      await t.pumpAndSettle();
      final save = find.text('Enregistrer le budget');
      await t.ensureVisible(save);
      await t.tap(save);
      await t.pumpAndSettle();
      expect(api.saved, {'amount': 7000, 'version': 1, 'alert': true});
      final receipt = find.text('Voir le reçu');
      await t.scrollUntilVisible(
        receipt,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(receipt);
      await t.pumpAndSettle();
      expect(proof, 'abc');
      expect(t.takeException(), isNull);
    });
  }
}
