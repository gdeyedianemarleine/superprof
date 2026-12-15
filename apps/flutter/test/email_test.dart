import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/email.dart';
import 'package:minprof/network.dart';
import 'package:minprof/ui.dart';

const status = <String, dynamic>{
  'email': null,
  'verified_at': null,
  'available': true,
  'local': false,
};

class _Api extends Api {
  final calls = <Data>[];
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    calls.add({'route': route, 'method': method, ...?body});
    switch (route) {
      case 'me/email/challenge':
        return {'id': 'c', 'expires': '2026-12-14T09:00:00Z'};
      case 'me/email/verify':
        if (body!['code'] != '012345') throw 'Code invalide ou expiré.';
        return {
          'email': 'prive@example.org',
          'available': true,
          'verified_at': '2026-12-14T08:56:00Z',
        };
      case 'me/email':
        expect(method, 'DELETE');
        return status;
      default:
        throw StateError('Unexpected route');
    }
  }
}

void main() {
  Future<_Api> setup(WidgetTester t, {bool available = true}) async {
    t.view.physicalSize = const Size(360, 760);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final api = _Api();
    await t.pumpWidget(
      MaterialApp(
        theme: theme(),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: EmailPanel(
              api: api,
              initial: {...status, 'available': available},
            ),
          ),
        ),
      ),
    );
    return api;
  }

  Future<void> tap(WidgetTester t, String title) async {
    await t.ensureVisible(find.text(title));
    await t.pumpAndSettle();
    await t.tap(find.text(title));
    await t.pumpAndSettle();
  }

  testWidgets(
    'Adresse privée, refus du code erroné, vérification et retrait confirmé',
    (t) async {
      final api = await setup(t);
      await t.enterText(find.byType(TextField), 'parent');
      await tap(t, 'Envoyer le code');
      expect(api.calls, isEmpty);
      await t.enterText(find.byType(TextField), 'prive@example.org');
      await tap(t, 'Envoyer le code');
      expect(api.calls.single['email'], 'prive@example.org');
      expect(find.textContaining('Mailpit'), findsNothing);
      expect(find.textContaining('boîte de réception'), findsOneWidget);
      expect(find.textContaining('Nouvel envoi dans'), findsOneWidget);
      await t.enterText(find.byType(TextField), '111111');
      await tap(t, 'Vérifier l’adresse');
      expect(find.text('Code invalide ou expiré.'), findsOneWidget);
      await t.enterText(find.byType(TextField), '012345');
      await tap(t, 'Vérifier l’adresse');
      expect(api.calls.last, {
        'route': 'me/email/verify',
        'method': null,
        'id': 'c',
        'code': '012345',
      });
      expect(find.text('Adresse vérifiée.'), findsOneWidget);
      await tap(t, 'Retirer l’adresse');
      await tap(t, 'Annuler');
      expect(api.calls.length, 3);
      await tap(t, 'Retirer l’adresse');
      await tap(t, 'Confirmer le retrait');
      expect(api.calls.last['method'], 'DELETE');
      expect(find.text('Adresse retirée.'), findsOneWidget);
      expect(find.text('prive@example.org'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('Aucun envoi quand le serveur est désactivé', (t) async {
    final api = await setup(t, available: false);
    expect(find.textContaining('Envoi indisponible'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(api.calls, isEmpty);
  });
}
