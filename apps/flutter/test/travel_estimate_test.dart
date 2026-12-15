import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/travel_estimate.dart';
import 'package:minprof/ui.dart';

void main() {
  Future<void> open(WidgetTester tester, TravelEstimate data) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme(),
        home: Scaffold(body: data),
      ),
    );
    await tester.tap(find.byIcon(Icons.calculate_outlined));
    await tester.pumpAndSettle();
  }

  testWidgets('Aucun taux supposé et transport hors commission', (t) async {
    await open(
      t,
      const TravelEstimate(course: 6000, travel: 500, teacher: true),
    );
    expect(find.text('Net avant frais personnels'), findsNothing);
    final rate = find.byKey(const Key('rateEstimate'));
    await t.enterText(rate, '15');
    await t.pumpAndSettle();
    expect(find.text('900 F CFA'), findsOneWidget);
    expect(find.text('5 600 F CFA'), findsOneWidget);
    expect(find.text('Reste après les trajets'), findsNothing);
    await t.enterText(find.byKey(const Key('tripCost')), '650');
    await t.pumpAndSettle();
    expect(find.text('4 950 F CFA'), findsOneWidget);
    expect(find.text('-150 F CFA'), findsOneWidget);
    await t.enterText(rate, '100');
    await t.pumpAndSettle();
    expect(find.text('Net avant frais personnels'), findsNothing);
    expect(find.text('Reste après les trajets'), findsNothing);
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'Arrondi de chaque séance au franc, taux du devis non modifiable',
    (t) async {
      await open(
        t,
        const TravelEstimate(
          course: 1500,
          travel: 0,
          count: 3,
          teacher: true,
          rateBps: 1250,
        ),
      );
      expect(find.byKey(const Key('rateEstimate')), findsNothing);
      expect(find.text('564 F CFA'), findsOneWidget);
      expect(find.text('3 936 F CFA'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('Famille, plusieurs trajets et nombre invalide', (t) async {
    await open(
      t,
      const TravelEstimate(course: 6000, travel: 500, teacher: false),
    );
    final count = find.byKey(const Key('visitCount'));
    await t.enterText(count, '4');
    await t.pumpAndSettle();
    expect(find.text('26 000 F CFA'), findsOneWidget);
    expect(find.text('2 000 F CFA'), findsOneWidget);
    await t.enterText(count, '0');
    await t.pumpAndSettle();
    expect(find.text('Total à prévoir'), findsNothing);
    expect(t.takeException(), isNull);
  });
}
