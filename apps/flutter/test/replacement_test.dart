import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';

final cancelled = <String, dynamic>{
  'child': 'a',
  'state': 'Annulée',
  'id': 'past',
  'subject': 'Français',
  'grade': '3e',
  'price': {'duration': 60, 'total': 5000},
  'tutor': 'Ancien',
  'cancel_reason': 'Privé',
  'start': '2026-01-01T10:00:00Z',
};

class _Api extends Api {
  final writes = <String>[];
  Data? query;
  @override
  Future<dynamic> call(String path, [Data? body, String? method]) async {
    if (body != null) writes.add(path);
    switch (path) {
      case 'me':
        return {
          'role': 'parent',
          'name': 'Parent',
          'subjects': ['Mathématiques', 'Français'],
        };
      case 'household/learners':
        return [
          {'id': 'a', 'grade': '3e', 'nickname': 'Aya'},
          {'id': 'b', 'grade': '3e', 'nickname': 'Ali'},
        ];
      case 'addresses':
        return [
          {
            'id': 'zone',
            'label': 'Approximation',
            'area': 'Cocody',
            'confirmed': false,
          },
          {
            'id': 'point',
            'label': 'Maison',
            'area': 'Cocody',
            'confirmed': true,
          },
        ];
      case 'searches':
        query = body;
        throw 'Hors ligne';
      default:
        return [];
    }
  }
}

void main() {
  test('P126 seulement pour un parent et une séance annulée non bloquée', () {
    final state = AppState()..me = {'role': 'teacher'};
    expect(state.canReplace(cancelled), isFalse);
    state.me = {'role': 'parent'};
    expect(state.canReplace({...cancelled, 'blocked': true}), isFalse);
    expect(state.canReplace({...cancelled, 'state': 'Confirmée'}), isFalse);
    expect(state.canReplace(cancelled), isTrue);
  });
  testWidgets(
    'P126 confirmation explicite du lieu et aucun transfert du devis',
    (t) async {
      final api = _Api();
      await t.pumpWidget(
        ProviderScope(
          overrides: [transport.overrideWithValue(api)],
          child: const Minprof(),
        ),
      );
      await t.pumpAndSettle();
      final state = t.state<AppState>(find.byType(Shell));
      state.feed.publicName = 'Ancien';
      final flow = state.findReplacement(cancelled);
      await t.pumpAndSettle();
      Future<void> tap(String title) async {
        final findTitle = find.text(title).last;
        await t.ensureVisible(findTitle);
        await t.pumpAndSettle();
        await t.tap(findTitle);
        await t.pumpAndSettle();
      }

      expect(find.text('Ali'), findsNothing);
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.textContaining('Approximation'),
        ),
        findsNothing,
      );
      await tap('Aya');
      await tap('Maison · Cocody');
      expect(api.writes, isEmpty);
      await tap('Rechercher maintenant');
      await flow;
      expect(api.writes, ['searches']);
      expect(api.query, {
        'grade': '3e',
        'subject': 'Français',
        'duration': 60,
        'radius': 5000,
        'budget': 1000000,
        'language': '',
        'start': null,
        'home': 'point',
        'replacement': 'past',
      });
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
}
