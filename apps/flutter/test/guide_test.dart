import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/guide.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';

class _Staff extends Api {
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async => {
    'name': 'Admin',
    'role': 'admin',
  };
}

void main() {
  for (final (role, first, second, tab) in [
    ('parent', 'Préparer le cours', 'Trouver un répétiteur', 0),
    ('teacher', 'Préparer mon dossier', 'Annoncer ma disponibilité', 0),
    ('admin', 'Vérifier les accès', 'Contrôler les paiements', 0),
    ('verifier', 'Ouvrir mes dossiers', 'Motiver ma décision', 0),
  ]) {
    testWidgets('Guide animé $role', (t) async {
      int? opened;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  opened = await Navigator.push<int>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => Scaffold(
                        body: SingleChildScrollView(
                          child: GuidedTour(role: role, english: false),
                        ),
                      ),
                    ),
                  );
                },
                child: const Text('Guide'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Guide'));
      await t.pumpAndSettle();
      expect(find.text(first), findsOneWidget);
      await t.tap(find.text('Suivant'));
      await t.pump(const Duration(milliseconds: 170));
      expect(find.byIcon(Icons.touch_app_rounded), findsOneWidget);
      await t.pumpAndSettle();
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
      expect(find.text(second), findsOneWidget);
      await t.tap(find.text('Précédent'));
      await t.pumpAndSettle();
      expect(find.text(first), findsOneWidget);
      await t.tap(find.text('Suivant'));
      await t.pumpAndSettle();
      await t.tap(
        find.text(
          role == 'admin' ? 'Ouvrir l’administration' : 'Ouvrir cette rubrique',
        ),
      );
      await t.pumpAndSettle();
      expect(opened, tab);
    });
  }
  testWidgets('Session interne refusée sur mobile', (t) async {
    await t.pumpWidget(
      ProviderScope(
        overrides: [transport.overrideWithValue(_Staff())],
        child: const Minprof(),
      ),
    );
    await t.pumpAndSettle();
    expect(
      find.text('Espace du personnel disponible sur le Web uniquement.'),
      findsOneWidget,
    );
    expect(find.text('Espace du personnel'), findsNothing);
    await t.tap(find.text('Démo locale'));
    await t.pumpAndSettle();
    expect(find.textContaining('Répétitrice'), findsOneWidget);
    expect(find.textContaining('Administration'), findsNothing);
    expect(find.textContaining('Vérificateur'), findsNothing);
  });
}
