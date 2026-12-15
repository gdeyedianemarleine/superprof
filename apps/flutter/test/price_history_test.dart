import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/price_history.dart';
import 'package:minprof/ui.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  String path = '';
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    path = route;
    if (route.contains('q=')) return {'items': [], 'more': false};
    final Data terms = {
      'hourly': 2500,
      'travel': 500,
      'durations': [60, 90],
      'radius': 2000,
      'active': true,
    };
    return {
      'items': [
        <String, dynamic>{
          'kind': 'edited',
          'version': 3,
          'created': '2026-01-01T12:00:00Z',
          'subject': 'Français',
          'area': 'Angré',
          'grade': 'CM2',
          'before': terms,
          'after': <String, dynamic>{...terms, 'hourly': 3000},
        },
      ],
      'more': false,
    };
  }
}

void main() {
  for (final width in [360.0, 768.0, 1440.0]) {
    testWidgets('R050 · révision et filtre à $width', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 900);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final api = _Api();
      await t.pumpWidget(
        MaterialApp(
          theme: theme(),
          home: Scaffold(body: PriceHistory(api: api)),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('+500 F/h'), findsOneWidget);
      await t.tap(find.text('Comparer les conditions'));
      await t.pumpAndSettle();
      expect(find.text('Avant · 2 500 F'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'École');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      expect(Uri.parse(api.path).queryParameters['q'], 'École');
      expect(find.text('Aucune révision pour ces filtres.'), findsOneWidget);
      await t.tap(find.text('Réinitialiser'));
      await t.pumpAndSettle();
      expect(find.text('Français · CM2'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
