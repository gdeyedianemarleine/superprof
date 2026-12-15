import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/payment_review.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  bool populated = false;
  String last = '';
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    last = route;
    final page = Uri.parse(route).queryParameters['page'];
    if (!populated && !route.contains('days=7')) throw 'secret';
    return <String, dynamic>{
      'updated': '2026-01-01T12:00:00Z',
      'items': [
        if (populated)
          <String, dynamic>{
            'created': '2026-01-01T10:30:00Z',
            'amount': 5000,
            'status': 'review',
            'method': 'wave',
            'reference': 'ref-$page',
            'reason': 'Confirmation à contrôler',
          },
      ],
      'more': populated && page == '1',
      'totals': {
        for (final key in [
          'gross',
          'commission',
          'transferred',
          'refunded',
          'pending',
          'paid',
          'review',
          'cancelled',
          'failed',
        ])
          key: populated && key == 'review' ? 21 : 0,
      },
    };
  }
}

void main() {
  testWidgets('Période et filtre Jèko sur écran étroit', (tester) async {
    tester.view.physicalSize = const Size(360, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = _Api();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PaymentReview(api: api)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Réessayer'), findsOneWidget);
    expect(find.text('secret'), findsNothing);
    await tester.tap(find.text('7 jours'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('À contrôler · 0'));
    await tester.pumpAndSettle();
    expect(api.last, 'admin/payment-review?days=7&status=review&page=1');
    expect(find.textContaining('Aucune demande'), findsOneWidget);
  });
  testWidgets(
    'Les anomalies restent visibles en changeant de page sans les compter comme des encaissements',
    (tester) async {
      final api = _Api()..populated = true;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PaymentReview(api: api)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('0 F'), findsNWidgets(4));
      await tester.scrollUntilVisible(
        find.text('Suivant'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Confirmation à contrôler'), findsOneWidget);
      expect(find.text('ref-1'), findsOneWidget);
      await tester.tap(find.text('Suivant'));
      await tester.pumpAndSettle();
      expect(api.last, 'admin/payment-review?days=30&status=all&page=2');
      await tester.scrollUntilVisible(
        find.text('Précédent'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('ref-2'), findsOneWidget);
      expect(find.text('Suivant'), findsNothing);
    },
  );
}
