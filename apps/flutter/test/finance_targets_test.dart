import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/finance_targets.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  bool stale = false;
  int amount = 700;
  final writes = <Data>[];
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    expect(route.startsWith('admin/finance-targets'), isTrue);
    if (body != null) {
      writes.add(body);
      if (stale) throw 'Budget modifié par une autre session.';
      amount = body['amount'];
    }
    final year = int.parse(Uri.parse(route).queryParameters['year'] ?? '2031');
    return <String, dynamic>{
      'asOf': '2031-06-01T00:00:00Z',
      'year': year,
      'earned': 500,
      'planned': amount,
      'items': [
        for (int i = 1; i <= 12; i++)
          <String, dynamic>{
            'month': '$year-${i.toString().padLeft(2, '0')}',
            'earned': i == 6 ? 500 : 0,
            'amount': i == 6 ? amount : 0,
            'version': i == 6 ? 1 : 0,
            'editable': year >= 2031 && i >= 6,
            'delta': i == 6 && amount > 0 ? 500 - amount : null,
            'count': i == 6 ? 1 : 0,
          },
      ],
    };
  }
}

Future<_Api> _open(WidgetTester t, double width) async {
  await t.binding.setSurfaceSize(Size(width, 840));
  addTearDown(() => t.binding.setSurfaceSize(null));
  final api = _Api();
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(body: FinanceTargets(api: api)),
    ),
  );
  await t.pumpAndSettle();
  return api;
}

Future<void> _tap(WidgetTester t, String text) async {
  final target = find.text(text);
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('Planification 320 px et protection des mois clôturés', (
    t,
  ) async {
    final api = await _open(t, 320);
    expect(find.text('200 F CFA sous l’objectif'), findsOneWidget);
    await _tap(t, 'Modifier l’objectif');
    await t.enterText(find.byType(TextFormField), '400');
    await t.pumpAndSettle();
    await _tap(t, 'Enregistrer');
    expect(api.writes.single, {
      'month': '2031-06',
      'version': 1,
      'amount': 400,
    });
    expect(find.text('100 F CFA au-dessus de l’objectif'), findsOneWidget);
    await _tap(t, 'Janvier');
    expect(find.text('Mois clôturé'), findsOneWidget);
    expect(find.text('Modifier l’objectif'), findsNothing);
  });

  testWidgets('Version périmée et navigation annuelle grand écran', (t) async {
    final api = await _open(t, 1200);
    api.stale = true;
    await _tap(t, 'Modifier l’objectif');
    await t.enterText(find.byType(TextFormField), '0');
    await t.pumpAndSettle();
    await _tap(t, 'Désactiver');
    expect(find.textContaining('autre session'), findsOneWidget);
    await _tap(t, 'Actualiser le budget');
    await t.tap(find.byTooltip('Année précédente'));
    await t.pumpAndSettle();
    expect(find.text('Juin 2030'), findsOneWidget);
    expect(find.text('Mois clôturé'), findsOneWidget);
    expect(api.writes.length, 1);
    expect(t.takeException(), isNull);
  });
}
