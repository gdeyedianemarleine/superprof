import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  final calls = <String>[];
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    calls.add(route);
    if (route == 'me')
      return <String, dynamic>{
        'name': 'Parent',
        'role': 'parent',
        'subjects': [],
      };
    if (route.startsWith('public/cms?'))
      return <String, dynamic>{
        'page': 1,
        'items': [],
        'more': false,
        'updated': '2026-01-01T10:00:00Z',
      };
    return [];
  }
}

void main() {
  for (final width in [360.0, 768.0, 1440.0]) {
    testWidgets('E112, E155 · navigation parent et cloisonnement à $width px', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 850);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final api = _Api();
      await t.pumpWidget(
        ProviderScope(
          overrides: [transport.overrideWithValue(api)],
          child: const Minprof(),
        ),
      );
      await t.pumpAndSettle();
      final state = t.state<AppState>(find.byType(Shell));
      for (final path in [
        '/admin/cms',
        '/admin/recrutement',
        '/repetiteur/outils-pedagogiques',
      ]) {
        state.entryPath = path;
        state.change(state.openDestination);
        await t.pump();
        await t.pumpAndSettle();
        expect(state.tab, 5);
        expect(find.byType(AppBar), findsNothing);
      }
      expect(
        api.calls.where(
          (c) =>
              c.startsWith('admin/') ||
              c.startsWith('careers') ||
              c.startsWith('me/library'),
        ),
        isEmpty,
      );
      state.entryPath = '/parent/recherche';
      state.change(state.openDestination);
      await t.pump();
      await t.pumpAndSettle();
      expect(state.tab, 0);
      state.entryPath = '/faq';
      state.change(state.openDestination);
      await t.pump();
      await t.pumpAndSettle();
      expect(
        api.calls.any(
          (c) => c.startsWith('public/cms?') && c.contains('kind=faq'),
        ),
        isTrue,
      );
      expect(state.entryPath, '/');
      expect(state.busy, isFalse);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}
