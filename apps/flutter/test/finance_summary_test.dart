import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/reconciliation.dart';
import 'package:minprof/features/account/refund_requests.dart';
import 'package:minprof/network.dart';

class _History extends Api {
  final paths = <String>[];
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    expect(body, isNull);
    paths.add(route);
    final state = Uri.parse(route).queryParameters['state'] ?? 'pending';
    return {
      'total': 1,
      'pages': 1,
      'page': 1,
      'amount': 7500,
      'state': state,
      'items': [
        {
          'amount': 7500,
          'state': state,
          'created': '2026-01-20T10:00:00Z',
          'reference': 'MP-ref',
          'reason': 'Cours écourté',
          'decision': state == 'declined' ? 'Déjà traité' : '',
        },
      ],
    };
  }
}

void main() {
  final data = {
    'fixture': false,
    'currency': 'XOF',
    'start': '2026-01-01',
    'end': '2026-01-30',
    'totals': {
      for (final key in [
        'due',
        'confirmed',
        'declared',
        'pending',
        'review',
        'disputed',
        'jeko',
      ])
        key: {'amount': 500, 'count': 1},
    },
  };

  test('Synthèse sans référence ni formule, simulation bloquée', () {
    expect(periodSummaryCsv(data), contains('Confirmé par Jèko,1,500'));
    expect(periodSummaryCsv(data).trim().split('\n').length, 8);
    for (final bad in [
      {'fixture': true},
      {'currency': 'EUR'},
      {'end': '=123'},
    ]) {
      expect(() => periodSummaryCsv({...data, ...bad}), throwsFormatException);
    }
  });

  testWidgets('Le brut et les litiges incluent tous les statuts', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: FinanceSummary(data: data)),
      ),
    );
    expect(find.text('3 500 F'), findsOneWidget);
    expect(find.textContaining('1 000 F'), findsOneWidget);
  });

  testWidgets('Historique en lecture seule avec filtre transmis au serveur', (
    t,
  ) async {
    final api = _History();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: RefundRequests(api: api)),
      ),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('Montant cumulé · 7 500 F'), findsOneWidget);
    for (final name in ['Confirmées', 'Refusées']) {
      await t.tap(find.text(name));
      await t.pumpAndSettle();
      expect(find.text('Refuser la demande'), findsNothing);
    }
    expect(api.paths, [
      'admin/refunds?page=1',
      'admin/refunds?page=1&state=confirmed',
      'admin/refunds?page=1&state=declined',
    ]);
  });
}
