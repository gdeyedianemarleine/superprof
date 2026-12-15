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

  Future<void> open(
    WidgetTester t, {
    List places = const [],
    bool preferGps = false,
  }) async {
    result = null;
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await pickHome(
                  ctx,
                  places: places,
                  preferGps: preferGps,
                  areas: const ['Cocody', 'Angré'],
                );
              },
              child: const Text('Lieu'),
            ),
          ),
        ),
      ),
    );
    await tap(t, 'Lieu');
  }

  testWidgets(
    'Le raccourci GPS demande un geste avant de relever la position',
    (t) async {
      await open(t, preferGps: true);
      expect(find.text('Je suis sur le lieu du cours'), findsOneWidget);
      expect(find.text('Recherche en cours…'), findsNothing);
      expect(result, isNull);
      await tap(t, 'Quartier seul');
      await tap(t, 'Enregistrer le quartier');
      expect(result!['confirmed'], false);
      expect(result!.containsKey('lat'), false);
    },
  );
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
  testWidgets('Changement de quartier oublie le repère public précédent', (
    t,
  ) async {
    await open(
      t,
      places: const [
        {
          'id': 'chu-cocody',
          'label': 'CHU de Cocody',
          'source':
              'https://fr.wikipedia.org/wiki/Centre_hospitalier_universitaire_de_Cocody',
        },
      ],
    );
    expect(find.text('Repère fictif'), findsNothing);
    await tap(t, 'Repère public');
    await tap(t, 'CHU de Cocody');
    await tap(t, 'Angré');
    expect(find.text('Repère public'), findsNothing);
    await tap(t, 'Enregistrer le quartier');
    expect(result, {
      'area': 'Angré',
      'label': 'Maison',
      'confirmed': false,
      'instructions': '',
    });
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
