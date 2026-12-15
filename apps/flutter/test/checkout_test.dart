import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';

void main() {
  test('Justificatif stable en XOF et sans identifiant externe', () {
    final data = <String, dynamic>{
      'reference': 'MP-0123456789ABCDEF0123456789ABCDEF',
      'confirmed_at': '2026-12-01T17:32:00Z',
      'lesson_at': '2026-12-01T15:00:00Z',
      'method': 'wave',
      'currency': 'XOF',
      'amount': 5000,
      'phone': 'never-display',
    };
    final text = paymentProofText(data);
    expect(text, contains('5000 XOF'));
    expect(text, contains('Wave'));
    expect(text, isNot(contains('never-display')));
    expect(text, contains('2026-12-01 17:32:00 UTC'));
    expect(
      () => paymentProofText({...data, 'reference': 'bad'}),
      throwsA(isA<String>()),
    );
    expect(
      () => paymentProofText({...data, 'currency': 'EUR'}),
      throwsA(isA<String>()),
    );
  });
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
                  builder: (_) => const SingleChildScrollView(
                    child: CheckoutChoice(
                      methods: ['wave', 'orange', 'mtn', 'moov', 'card'],
                      amount: 5000,
                    ),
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
      await tester.ensureVisible(find.text(value));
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
    for (final pair in [('MTN MoMo', 'mtn'), ('Moov Money', 'moov')]) {
      await tap('Choisir');
      expect(find.text('Carte bancaire'), findsNothing);
      await tap(pair.$1);
      expect(chosen, isNot(pair.$2));
      await tap('Créer la demande');
      expect(chosen, pair.$2);
    }
  });
}
