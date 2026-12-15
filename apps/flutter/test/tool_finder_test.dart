import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';

class _RoleApi extends Api {
  final String role;
  _RoleApi(this.role);
  final calls = <String>[];
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    calls.add(route);
    if (route == 'me')
      return <String, dynamic>{
        'name': '',
        'role': role,
        'approved': true,
        'subjects': [],
      };
    if (route.startsWith('me/plans'))
      return <String, dynamic>{'items': [], 'history': [], 'more': false};
    return [];
  }
}

void main() {
  for (final width in [360.0, 768.0, 1440.0]) {
    for (final role in ['teacher', 'parent']) {
      testWidgets('Recherche locale par rôle, $role à $width', (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = Size(width, 860);
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final api = _RoleApi(role);
        await t.pumpWidget(
          ProviderScope(
            overrides: [transport.overrideWithValue(api)],
            child: const Minprof(),
          ),
        );
        await t.pumpAndSettle();
        final before = api.calls.length;
        if (width == 1440) {
          await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await t.sendKeyEvent(LogicalKeyboardKey.keyK);
          await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        } else {
          await t.tap(find.byTooltip('Chercher un outil'));
        }
        await t.pumpAndSettle();
        final field = find.descendant(
          of: find.byType(Dialog),
          matching: find.byType(TextField),
        );
        await t.enterText(
          field,
          role == 'teacher' ? 'abonnement devis' : 'bibliotheque',
        );
        await t.pumpAndSettle();
        expect(find.textContaining('Aucun outil trouvé'), findsOneWidget);
        await t.enterText(field, 'resultats');
        await t.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(Dialog),
            matching: find.text('Résultats scolaires'),
          ),
          findsOneWidget,
        );
        expect(api.calls.length, before);
        await t.enterText(field, 'parametres');
        await t.testTextInput.receiveAction(TextInputAction.search);
        await t.pumpAndSettle();
        expect(t.state<AppState>(find.byType(Shell)).tab, 3);
        expect(find.text('Annonces et préférences'), findsOneWidget);
        expect(
          find.text('Formules et abonnements'),
          role == 'parent' ? findsOneWidget : findsNothing,
        );
        await t.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}
