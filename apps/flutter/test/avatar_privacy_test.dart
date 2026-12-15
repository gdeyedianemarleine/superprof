import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/ui.dart';

void main() {
  testWidgets('Aucune photo déduite du pseudonyme de l’utilisateur', (t) async {
    for (final label in ['Awa K.', 'Jean M.', ' Élodie ', '']) {
      await t.pumpWidget(MaterialApp(home: Scaffold(body: avatar(label))));
      final image = t.widget<CircleAvatar>(find.byType(CircleAvatar));
      expect(image.backgroundImage, isNull);
      expect(image.foregroundImage, isNull);
      expect(
        find.text(label.isEmpty ? '?' : label.trim().characters.first),
        findsOneWidget,
      );
    }
  });
}
