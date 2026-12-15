import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/whiteboard.dart';

final surface = find.byKey(const ValueKey('board-surface'));
Finder marks(int count) => find.byWidgetPredicate(
  (w) =>
      w is Semantics && w.properties.label == 'Tableau blanc · $count tracés',
);
Future<void> open(WidgetTester t, Size size) async {
  await t.binding.setSurfaceSize(size);
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(const MaterialApp(home: Scaffold(body: Whiteboard())));
  await t.pumpAndSettle();
}

Future<void> tool(WidgetTester t, String name) async {
  await t.tap(find.byTooltip('Outil de tracé'));
  await t.pumpAndSettle();
  await t.tap(find.text(name).last);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('Dessins, formes, historique et effacement confirmé', (t) async {
    await open(t, const Size(1024, 700));
    await t.drag(surface, const Offset(60, 30));
    await t.pumpAndSettle();
    expect(marks(1), findsOneWidget);
    for (final label in [
      'Segment',
      'Rectangle',
      'Triangle rectangle',
      'Cercle',
      'Flèche',
    ]) {
      await tool(t, label);
      await t.drag(surface, const Offset(-70, 36));
      await t.pumpAndSettle();
    }
    expect(marks(6), findsOneWidget);
    await t.tap(find.byTooltip('Annuler le tracé'));
    await t.pumpAndSettle();
    expect(marks(5), findsOneWidget);
    await t.tap(find.byTooltip('Rétablir le tracé'));
    await t.pumpAndSettle();
    expect(marks(6), findsOneWidget);
    await t.tap(find.byTooltip('Effacer le tableau'));
    await t.pumpAndSettle();
    await t.tap(find.text('Annuler'));
    await t.pumpAndSettle();
    expect(marks(6), findsOneWidget);
    await t.tap(find.byTooltip('Effacer le tableau'));
    await t.pumpAndSettle();
    await t.tap(find.text('Tout effacer'));
    await t.pumpAndSettle();
    expect(marks(0), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('320 px, formule modifiable et fermeture sans enregistrement', (
    t,
  ) async {
    await open(t, const Size(320, 720));
    await tool(t, 'Formule');
    await t.tap(surface);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'x');
    await t.tap(find.text('²'));
    await t.pumpAndSettle();
    expect(find.text('x²'), findsOneWidget);
    await t.tap(find.text('Placer'));
    await t.pumpAndSettle();
    expect(marks(1), findsOneWidget);
    await t.binding.setSurfaceSize(const Size(720, 320));
    await t.pumpAndSettle();
    expect(marks(1), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Whiteboard())));
    expect(marks(0), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('Geste interrompu et deuxième doigt ignorés', (t) async {
    await open(t, const Size(360, 700));
    final point = t.getCenter(surface);
    final first = await t.startGesture(point);
    final second = await t.startGesture(point + const Offset(10, 10));
    await second.up();
    await first.cancel();
    await t.pumpAndSettle();
    expect(marks(0), findsOneWidget);
    await t.tap(surface);
    await t.pumpAndSettle();
    expect(marks(1), findsOneWidget);
  });
}
