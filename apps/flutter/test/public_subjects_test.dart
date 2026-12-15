import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/discovery/public_subjects.dart';
import 'package:minprof/network.dart';

class _Catalog extends Api {
  final slow = Completer<Data>();
  bool fail = true;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    final uri = Uri.parse(route);
    expect(uri.path, 'public/subjects');
    expect(body, isNull);
    if (fail) throw 'offline';
    if (uri.queryParameters['q'] == 'm') return slow.future;
    return {
      'areas': ['Yopougon'],
      'items': <Data>[],
      'more': false,
    };
  }
}

void main() {
  testWidgets(
    'Le catalogue ignore une réponse périmée après une nouvelle recherche',
    (tester) async {
      final api = _Catalog();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PublicSubjects(api: api)),
        ),
      );
      await tester.pumpAndSettle();
      api.fail = false;
      await tester.tap(find.text('Réessayer'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'm');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Réinitialiser'));
      await tester.pumpAndSettle();
      api.slow.complete({
        'areas': [],
        'items': <Data>[
          {'subject': 'Mathématiques'},
        ],
        'more': false,
      });
      await tester.pumpAndSettle();
      expect(find.text('Mathématiques'), findsNothing);
      expect(find.textContaining('Aucune offre'), findsOneWidget);
    },
  );
}
