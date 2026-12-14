import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';

void main() {
  test(
    'Seul le lien de paiement Jèko attendu peut sortir de l’application',
    () {
      const path = 'pay_request/pr/12345678-1234-1234-1234-123456789abc';
      expect(checkoutLink('https://pay.jeko.africa/$path'), isNotNull);
      for (final url in [
        'http://pay.jeko.africa/$path',
        'https://pay.jeko.africa.example.org/$path',
        'https://pay.jeko.africa/$path?to=autre',
        'https://pay.jeko.africa/',
      ]) {
        expect(checkoutLink(url), isNull);
      }
    },
  );
  testWidgets('Un choix de paiement exige une confirmation explicite', (
    tester,
  ) async {
    String? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                chosen = await showModalBottomSheet<String>(
                  context: context,
                  builder: (_) => const CheckoutChoice(
                    methods: ['wave', 'orange'],
                    amount: 5000,
                  ),
                );
              },
              child: const Text('Choisir'),
            ),
          ),
        ),
      ),
    );
    Future<void> tap(String value) async {
      await tester.tap(find.text(value));
      await tester.pumpAndSettle();
    }

    await tap('Choisir');
    await tap('Wave');
    await tap('Annuler');
    expect(chosen, isNull);
    await tap('Orange Money');
    await tap('Créer la demande');
    expect(chosen, 'orange');
  });
}
