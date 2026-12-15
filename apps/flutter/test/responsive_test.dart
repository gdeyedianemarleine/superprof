import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class Fixture extends Api {
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    switch (route) {
      case 'me':
        return {
          'name': 'Mariam K.',
          'role': 'parent',
          'subjects': ['Physique-chimie'],
        };
      case 'household/learners':
        return [
          {'nickname': 'Koffi', 'grade': '3e', 'id': 'c'},
        ];
      case 'addresses':
        return [
          {'label': 'Maison', 'area': 'Cocody', 'confirmed': true, 'id': 'h'},
        ];
      case 'searches':
        return {
          'id': 's',
          'version': 1,
          'items': [
            {
              'name': 'Awa K.',
              'subject': 'Physique-chimie',
              'grade': '3e',
              'band': 'Moins de 1 km',
              'price': {'total': 5000},
              'age': 4,
            },
          ],
        };
      default:
        return [];
    }
  }

  @override
  WebSocketChannel subscribe(String id) => throw 'Réseau absent';
}

void main() {
  for (final size in [
    const Size(360, 800),
    const Size(390, 844),
    const Size(768, 1024),
    const Size(1024, 768),
    const Size(1152, 800),
    const Size(1320, 800),
    const Size(1440, 900),
    const Size(844, 390),
  ]) {
    testWidgets('Explorer à ${size.width} px', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      if (size.width == 360) {
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      }
      await tester.pumpWidget(
        ProviderScope(
          overrides: [transport.overrideWithValue(Fixture())],
          child: const Minprof(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.state<AppState>(find.byType(Shell)).visit(0);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Voir le profil'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('5 000 F'), findsWidgets);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
