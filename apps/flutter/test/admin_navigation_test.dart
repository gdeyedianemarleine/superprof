import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/operations.dart';
import 'package:minprof/network.dart';

class _NavigationApi extends Api {
  final requests = <String>[];
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    requests.add(route);
    if (route == 'admin/subjects') return [];
    if (route == 'admin/finance?page=1')
      return <String, dynamic>{
        'start': '2026-03-01',
        'end': '2026-03-30',
        'fixture': false,
        'overview': <String, dynamic>{},
      };
    throw 'Indisponible';
  }
}

void main() {
  Future<_NavigationApi> open(
    WidgetTester t,
    double width, {
    double scale = 1,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 880);
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final api = _NavigationApi();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: OperationsPanel(api: api)),
      ),
    );
    await t.pumpAndSettle();
    return api;
  }

  for (final item in const {
    'Supervision financière': 'admin/finance-monitor',
    'Reversements et commissions': 'admin/payouts?page=1',
  }.entries) {
    testWidgets('Pilotage · ${item.key}', (t) async {
      final api = await open(t, 1440);
      final button = find.text(item.key);
      await t.ensureVisible(button);
      await t.pumpAndSettle();
      await t.tap(button);
      await t.pumpAndSettle();
      expect(api.requests.last, item.value);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }

  for (final width in [360.0, 768.0, 1440.0]) {
    testWidgets('Recherche, raccourcis et navigation à $width px', (t) async {
      final api = await open(t, width);
      expect(find.byTooltip('Autres outils'), findsOneWidget);
      if (width >= 1040) {
        expect(find.text('Recrutement'), findsOneWidget);
        expect(find.text('Contenus'), findsOneWidget);
        expect(
          t.getTopLeft(find.text('Pilotage')).dx,
          lessThan(t.getTopLeft(find.text('Activité des séances')).dx),
        );
      }
      await t.tap(
        width < 680
            ? find.byTooltip('Chercher un outil')
            : find.text('Chercher un outil'),
      );
      await t.pumpAndSettle();
      final field = find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(TextField),
      );
      await t.enterText(field, 'introuvable');
      await t.pumpAndSettle();
      expect(find.textContaining('Aucun outil trouvé'), findsOneWidget);
      await t.enterText(field, ' MATIERES ');
      await t.pumpAndSettle();
      expect(api.requests.length, 2);
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      expect(api.requests.last, 'admin/subjects');
      expect(find.text('Ajouter une matière'), findsOneWidget);
      await t.tap(find.text('Synthèse'));
      await t.pumpAndSettle();
      final shortcut = find.text('Calendrier des cours');
      await t.scrollUntilVisible(
        shortcut,
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      await t.tap(shortcut);
      await t.pumpAndSettle();
      expect(api.requests.last, 'admin/reservations?page=1');
      expect(t.takeException(), isNull);
    });
  }
  testWidgets('Accès aux campagnes et aux formules depuis le menu mobile', (
    t,
  ) async {
    final api = await open(t, 360);
    for (final entry in const {
      'Formules': 'admin/plans',
      'Campagnes': 'admin/campaigns',
    }.entries) {
      await t.tap(find.byTooltip('Autres outils'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text(entry.key));
      await t.pumpAndSettle();
      await t.tap(find.text(entry.key));
      await t.pumpAndSettle();
      expect(api.requests.last, startsWith(entry.value));
      await t.pageBack();
      await t.pumpAndSettle();
    }
  });
  testWidgets('Recherche en texte agrandi et changement de session', (t) async {
    final api = await open(t, 360, scale: 2);
    await t.tap(find.byTooltip('Chercher un outil'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'calendrier');
    await t.pumpAndSettle();
    api.sessionId = 'suivante';
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
    expect(api.requests.length, 2);
    expect(t.takeException(), isNull);
  });
}
