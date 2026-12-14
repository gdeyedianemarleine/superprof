import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  bool logged = false;
  Data? auth, privacy;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    switch (route) {
      case 'me':
        if (!logged) throw 'Connexion nécessaire';
        return {
          'role': 'parent',
          'name': 'Mariam K.',
          'subjects': ['Français'],
        };
      case 'auth/challenges':
      case 'me/privacy/challenge':
        return {'delivery': 'sms'};
      case 'auth/verify':
        auth = body;
        logged = true;
        return {};
      case 'me/privacy':
        if (body == null)
          return {'retention': 'Durée de conservation', 'requests': []};
        privacy = body;
        return {'id': 'receipt'};
      default:
        return [];
    }
  }
}

void main() {
  testWidgets(
    'Connexion et export par SMS sans révéler le code dans l’interface',
    (t) async {
      final api = _Api();
      await t.pumpWidget(
        ProviderScope(
          overrides: [transport.overrideWithValue(api)],
          child: const Minprof(),
        ),
      );
      await t.pumpAndSettle();
      Future<void> tap(String label) async {
        await t.ensureVisible(find.text(label).first);
        await t.pumpAndSettle();
        await t.tap(find.text(label).first);
        await t.pumpAndSettle();
      }

      Future<void> pin() async {
        expect(find.textContaining('reçu par SMS'), findsOneWidget);
        expect(find.textContaining('null'), findsNothing);
        expect(t.widget<TextField>(find.byType(TextField)).obscureText, isTrue);
        await t.enterText(find.byType(TextFormField), '012345');
      }

      await tap('Trouver un répétiteur');
      await t.enterText(find.byType(TextFormField), '+2250700000000');
      await tap('Demander un code');
      await pin();
      await tap('Continuer');
      expect(api.auth?['code'], '012345');
      final state = t.state<AppState>(find.byType(Shell));
      final done = state.privacyPanel();
      await t.pumpAndSettle();
      await tap('Demander un export');
      await pin();
      await tap('Transmettre à l’assistance');
      expect(api.privacy, {'kind': 'export', 'code': '012345'});
      await t.tap(find.byTooltip('Fermer'));
      await t.pumpAndSettle();
      await done;
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
}
