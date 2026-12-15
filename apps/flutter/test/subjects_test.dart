import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/operations.dart';
import 'package:minprof/network.dart';

class CatalogueApi extends Api {
  final List<Data> rows = [];
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (route == 'admin/subjects') {
      if (body != null) {
        if (rows.isNotEmpty) throw 'Cette matière existe déjà.';
        rows.add({...body, 'active': true, 'id': 'subject', 'version': 1});
        return rows.single;
      }
      return rows;
    }
    throw 'Données indisponibles';
  }
}

void main() {
  testWidgets('Catalogue vide, ajout confirmé et refus des doublons', (
    t,
  ) async {
    final api = CatalogueApi();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: OperationsPanel(api: api)),
      ),
    );
    await t.pumpAndSettle();
    Future<void> tap(String title) async {
      await t.ensureVisible(find.text(title).last);
      await t.tap(find.text(title).last);
      await t.pumpAndSettle();
    }

    await tap('Catalogue');
    expect(find.text('Aucune matière dans le catalogue.'), findsOneWidget);
    await tap('Ajouter une matière');
    await tap('Annuler');
    expect(api.rows, isEmpty);
    for (int i = 0; i < 2; i++) {
      await tap('Ajouter une matière');
      await t.enterText(
        find.widgetWithText(TextField, 'Nom de la matière'),
        '  Français ',
      );
      await t.pumpAndSettle();
      await tap('Publier');
      expect(api.rows.single['title'], 'Français');
      if (i == 0) expect(find.text('Français'), findsOneWidget);
    }
    expect(find.text('Cette matière existe déjà.'), findsOneWidget);
  });
}
