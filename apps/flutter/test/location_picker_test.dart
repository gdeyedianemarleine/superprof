import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/location_picker.dart';
import 'package:minprof/network.dart';

void main() {
  Data? result;
  Future<void> tap(WidgetTester t, String label) async {
    await t.ensureVisible(find.text(label));
    await t.pumpAndSettle();
    await t.tap(find.text(label));
    await t.pumpAndSettle();
  }

  Future<void> open(WidgetTester t, {List places = const []}) async {
    result = null;
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await pickHome(ctx, places: places);
              },
              child: const Text('Lieu'),
            ),
          ),
        ),
      ),
    );
    await tap(t, 'Lieu');
  }

  testWidgets('Centre approximatif sans permission ni coordonnées', (t) async {
    await open(t);
    await tap(t, 'Enregistrer le quartier');
    expect(result, {
      'label': 'Maison',
      'area': 'Cocody',
      'confirmed': false,
      'instructions': '',
    });
  });
  testWidgets('Changement de quartier oublie le repère précédent', (t) async {
    await open(t);
    await tap(t, 'Repère fictif');
    await tap(t, 'Marché du quartier');
    await tap(t, 'Angré');
    expect(find.text('Enregistrer le quartier'), findsOneWidget);
    await tap(t, 'Repère fictif');
    await tap(t, 'Place du quartier');
    await tap(t, 'Confirmer ce point à Angré');
    expect(result?['landmark'], 'angre-place');
    expect(result?['confirmed'], true);
    expect(result!.containsKey('lat'), false);
  });
  testWidgets('Un repère public reste une zone approximative', (t) async {
    await open(
      t,
      places: [
        {
          'id': 'public-test',
          'label': 'Place de test',
          'source': 'Source de test',
        },
      ],
    );
    await tap(t, 'Repère public');
    await tap(t, 'Place de test');
    await tap(t, 'Enregistrer cette zone');
    expect(result, {
      'label': 'Près de Place de test',
      'near': 'public-test',
      'area': 'Cocody',
      'confirmed': false,
      'instructions': '',
    });
  });
  testWidgets('Saisie manuelle en décimales françaises', (t) async {
    await open(t);
    await tap(t, 'Point manuel');
    for (final entry in ['5,35', '-3,99', 'Portail de test'].asMap().entries) {
      await t.enterText(
        find.byType(TextFormField).at(entry.key + 1),
        entry.value,
      );
    }
    await tap(t, 'Confirmer ce point à Cocody');
    expect(result?['lat'], 5.35);
    expect(result?['lon'], -3.99);
  });
}
