import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  final requests = <Data?>[];
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    expect(route, 'me/home-locations');
    requests.add(body);
    return <String, dynamic>{
      'items': <Data>[
        {
          'id': 'a',
          'label': 'Maison',
          'area': 'Plateau',
          'favorite': body?['favorite'] ?? false,
          'confirmed': false,
          'version': requests.length - 1,
        },
      ],
      'zones': <Data>[
        {'area': 'Plateau', 'lat': 5.32, 'lon': -4.01},
        {'area': 'Marcory', 'lat': 5.30, 'lon': -3.99},
      ],
    };
  }
}

Future<void> _tap(WidgetTester t, String label) async {
  final target = find.text(label).first;
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  for (final width in [320.0, 1200.0]) {
    testWidgets(
      'E117 E118 E119 · adresses privées sans GPS automatique à $width',
      (t) async {
        t.view.physicalSize = Size(width, 740);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final api = _Api();
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: HomeLocations(api: api, city: 'Abidjan'),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(find.text('Maison'), findsOneWidget);
        await t.tap(find.byTooltip('Ajouter aux favoris'));
        await t.pumpAndSettle();
        expect(api.requests.last, {
          'home': 'a',
          'favorite': true,
          'version': 0,
        });
        await _tap(t, 'Favoris');
        expect(find.text('Maison'), findsOneWidget);
        await t.tap(find.byTooltip('Retirer des favoris'));
        await t.pumpAndSettle();
        expect(api.requests.last, {
          'home': 'a',
          'favorite': false,
          'version': 1,
        });
        expect(find.text('Maison'), findsNothing);
        await _tap(t, 'Carte');
        expect(find.byType(InteractiveViewer), findsOneWidget);
        expect(find.textContaining('5.32'), findsNothing);
        await _tap(t, 'Me situer ou chercher une ville');
        expect(find.text('Accepter et me localiser'), findsOneWidget);
        expect(find.text('Ville ou quartier'), findsOneWidget);
        expect(api.requests.length, 3);
        expect(t.takeException(), isNull);
      },
    );
  }
}
