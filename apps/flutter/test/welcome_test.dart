import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';

class _RecoveringApi extends Api {
  int calls = 0;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    expect(route, 'me');
    if (++calls == 1) throw 'unavailable';
    throw SessionExpired();
  }
}

void main() {
  testWidgets('Réessayer après une interruption sans envoyer de SMS', (
    t,
  ) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final api = _RecoveringApi();
    await t.pumpWidget(
      ProviderScope(
        overrides: [transport.overrideWithValue(api)],
        child: const Minprof(),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Trouver un répétiteur'), findsNothing);
    await t.ensureVisible(find.text('Vérifier la disponibilité'));
    await t.pumpAndSettle();
    await t.tap(find.text('Vérifier la disponibilité'));
    await t.pumpAndSettle();
    expect(find.text('Trouver un répétiteur'), findsOneWidget);
    expect(find.text('Donner des cours'), findsOneWidget);
    expect(api.calls, 2);
  });
}
