import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/quality_insights.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  String? last;
  bool fail = false;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    last = route;
    if (fail) throw 'Accès refusé';
    return <String, dynamic>{
      'minimum': 5,
      'items': [
        for (final n in [3, 2, 1])
          <String, dynamic>{
            'month': '2026-0$n',
            'reviews': n == 1
                ? null
                : <String, dynamic>{'high': n == 3 ? 15 : 5, 'other': 5},
            'reports': n == 3
                ? <String, dynamic>{
                    'independent': 10,
                    'guided': 5,
                    'retry': 5,
                    'unknown': 5,
                  }
                : null,
          },
      ],
    };
  }
}

void main() {
  for (final width in [320.0, 1280.0]) {
    testWidgets('Tendances et suppression des groupes rares à $width', (
      t,
    ) async {
      await t.binding.setSurfaceSize(Size(width, 920));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final api = _Api();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: QualityInsights(api: api)),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('75 %'), findsOneWidget);
      expect(find.textContaining('Hausse de 25 points'), findsOneWidget);
      await t.tap(find.text('Bilans de cours'));
      await t.pumpAndSettle();
      expect(find.text('40 %'), findsOneWidget);
      expect(
        find.textContaining('Comparaison avec le mois précédent indisponible.'),
        findsOneWidget,
      );
      api.fail = true;
      await t.tap(find.text('12 mois'));
      await t.pumpAndSettle();
      expect(api.last, 'admin/quality-insights?months=12');
      expect(find.text('40 %'), findsNothing);
      expect(find.text('Accès refusé'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
