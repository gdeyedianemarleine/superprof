import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/library_desk.dart';
import 'package:minprof/network.dart';

class LibraryApi extends Api {
  Data? saved;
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
      'body': 'Consigne',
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
