import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/library_desk.dart';
import 'package:minprof/network.dart';

class LibraryApi extends Api {
  Data? saved;
  bool modified = false;
  final summary = <String, dynamic>{
    'kind': 'QCM',
    'title': 'Fractions',
    'subject': 'Mathématiques',
    'grade': '3e',
    'id': 'a',
    'version': 1,
  };
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (body != null) {
      saved = body;
      return {...summary, 'version': 2};
    }
    if (route.startsWith('me/library?'))
      return {
        'items': [summary],
        'more': false,
      };
    return <String, dynamic>{
      ...summary,
      'body': modified ? 'Nouveau support' : 'Consigne',
      'questions': [
        <String, dynamic>{
          'prompt': 'Question',
          'choices': ['A', 'B'],
        },
      ],
      if (route.endsWith('answers=1')) ...{
        'answers': [1],
        'correction': 'Explication secrète',
      },
    };
  }
}

void main() {
  testWidgets(
    'Copie volontaire, sans réponse ni identifiant, révocation sur modification',
    (t) async {
      final api = LibraryApi();
      final downloads = <String>[];
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LibraryDesk(
              api: api,
              download: (value) async {
                downloads.add(value);
              },
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      Future<void> tap(String label) async {
        final button = find.text(label).last;
        if (button.evaluate().isEmpty) {
          await t.scrollUntilVisible(
            button,
            160,
            scrollable: find.byType(Scrollable).first,
          );
        }
        await t.ensureVisible(button);
        await t.pumpAndSettle();
        await t.tap(button);
        await t.pumpAndSettle();
      }

      await tap('Fractions');
      await tap('Voir le corrigé privé');
      await tap('Enregistrer hors connexion');
      await tap('Annuler');
      expect(downloads, isEmpty);
      await tap('Enregistrer hors connexion');
      await tap('J’ai vérifié le texte');
      expect(
        downloads.single,
        'Fractions\nQCM · Mathématiques · 3e\n\nConsigne\n\n1. Question\n• A\n• B\n',
      );
      api.modified = true;
      await tap('Enregistrer hors connexion');
      await tap('J’ai vérifié le texte');
      expect(downloads.length, 1);
      expect(find.textContaining('Le support a changé'), findsOneWidget);
    },
  );
  for (final width in [360.0, 1024.0]) {
    testWidgets('Corrigé privé et édition QCM $width', (t) async {
      await t.binding.setSurfaceSize(Size(width, 820));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final api = LibraryApi();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: LibraryDesk(api: api)),
        ),
      );
      await t.pumpAndSettle();
      Future<void> click(String label) async {
        final target = find.text(label);
        await t.scrollUntilVisible(
          target,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await t.tap(target);
        await t.pumpAndSettle();
      }

      await click('Fractions');
      expect(find.text('Explication secrète'), findsNothing);
      await click('Voir le corrigé privé');
      expect(find.text('Explication secrète'), findsOneWidget);
      await click('Masquer le corrigé');
      expect(find.text('Explication secrète'), findsNothing);
      await click('Modifier');
      await click('Enregistrer');
      expect(api.saved?['version'], 1);
      expect(api.saved?['questions'][0]['answer'], 1);
      expect(find.text('Explication secrète'), findsNothing);
      expect(t.takeException(), isNull);
    });
  }
}
