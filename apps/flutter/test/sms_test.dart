import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  bool logged = false, fixture = false;
  Data? auth, privacy;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    switch (route) {
      case 'me':
        if (!logged) throw SessionExpired();
        return {
          'role': 'parent',
          'name': 'Mariam K.',
          'fixture': fixture,
          'subjects': ['Français'],
        };
      case 'auth/logout':
        logged = false;
        return {};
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
  test('SMS obligatoire et aucune remontée des codes', () {
    requireSms({'delivery': 'sms'});
    for (final result in [
      null,
      {},
      {'localCode': '123456'},
      {'delivery': 'sms', 'localCode': '012345'},
      {'delivery': 'sms', 'oldCode': '123456'},
    ]) {
      expect(() => requireSms(result), throwsA(isA<String>()));
    }
  });
  testWidgets('Un ancien compte partagé ne peut pas ouvrir de session', (
    t,
  ) async {
    final api = _Api()
      ..logged = true
      ..fixture = true;
    await t.pumpWidget(
      ProviderScope(
        overrides: [transport.overrideWithValue(api)],
        child: const Minprof(),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Trouver un répétiteur'), findsOneWidget);
    expect(find.text('Mariam K.'), findsNothing);
    expect(t.state<AppState>(find.byType(Shell)).me, isNull);
  });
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

      expect(find.text('Démo locale'), findsNothing);
      expect(api.logged, isFalse);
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
      await state.signOut();
      await t.pumpAndSettle();
      expect(api.logged, isFalse);
      expect(find.text('Donner des cours'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
}
