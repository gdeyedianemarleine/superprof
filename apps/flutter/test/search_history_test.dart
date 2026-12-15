import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';

class _HistoryApi extends Api {
  Data? replay;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    switch (route) {
      case 'me':
        return {
          'role': 'parent',
          'name': 'Parent',
          'subjects': ['Mathématiques', 'Français'],
        };
      case 'household/learners':
        return [
          {'id': 'learner', 'grade': '3e', 'nickname': 'Aya'},
        ];
      case 'addresses':
        return [
          {
            'id': 'place',
            'label': 'Maison',
            'area': 'Cocody',
            'confirmed': true,
          },
        ];
      case 'me/search-history':
        return {
          'items': [
            {
              'id': 'item',
              'created': '2026-02-01T10:30:00Z',
              'criteria': {
                'planned': false,
                'subjects': ['Mathématiques'],
                'grade': '3e',
                'budget': 5000,
                'radius': 2000,
                'duration': 60,
                'sort': 'price_asc',
              },
            },
          ],
        };
      case 'searches':
        replay = body;
        throw 'Service indisponible.';
      default:
        return [];
    }
  }
}

void main() {
  testWidgets('Relancer exige de confirmer à nouveau élève et adresse', (
    tester,
  ) async {
    final api = _HistoryApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [transport.overrideWithValue(api)],
        child: const Minprof(),
      ),
    );
    await tester.pumpAndSettle();
    final state = tester.state<AppState>(find.byType(Shell));
    state.feed.publicName = 'ancien';
    final flow = state.searchHistory();
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      final item = find.text(label).last;
      await tester.ensureVisible(item);
      await tester.pumpAndSettle();
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    await tap('Reprendre ces critères');
    await tap('Aya');
    expect(api.replay, isNull);
    await tap('Maison · Cocody');
    expect(api.replay, isNull);
    await tap('Rechercher maintenant');
    await flow;
    expect(api.replay, {
      'subject': 'Mathématiques',
      'grade': '3e',
      'home': 'place',
      'budget': 5000,
      'radius': 2000,
      'duration': 60,
      'sort': 'price_asc',
      'language': '',
      'start': null,
    });
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
