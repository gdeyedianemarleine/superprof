import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';

void main() {
  final paid = <String, dynamic>{
    'id': 'done',
    'state': 'Terminée',
    'payment': 'Confirmé par Jèko',
    'start': '2025-12-01T00:00:00Z',
    'tickets': [
      {'state': 'En cours'},
    ],
  };
  final pending = <String, dynamic>{
    'id': 'pending',
    'state': 'En attente',
    'start': '2025-12-03T00:00:00Z',
  };
  test('Actions distinctes par rôle, état et blocage', () {
    expect(LessonFocus.start.forRole(true), isFalse);
    expect(LessonFocus.payments.forRole(false), isFalse);
    expect(LessonFocus.tickets.matches(paid), isTrue);
    expect(LessonFocus.unpaid.matches(paid), isFalse);
    expect(
      LessonFocus.unpaid.matches({...paid, 'payment': 'Déclaré payé'}),
      isTrue,
    );
    expect(LessonFocus.help.matches({...paid, 'blocked': true}), isFalse);
    expect(
      LessonFocus.reschedule.matches({...paid, 'state': 'Confirmée'}),
      isFalse,
    );
    expect(LessonFocus.quotes.matches(pending), isTrue);
    expect(LessonFocus.quotes.matches({...pending, 'blocked': true}), isFalse);
  });
  testWidgets('Filtrage des demandes d’aide puis retour à toutes les séances', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(320, 700));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LessonHistory(
            initialFocus: LessonFocus.tickets,
            bookings: [paid, pending],
            parent: true,
            chat: false,
            open: () {},
            buildCard: (Data b) => Text(b['id']),
          ),
        ),
      ),
    );
    expect(find.text('done'), findsOneWidget);
    expect(find.text('pending'), findsNothing);
    await t.tap(find.text('Réinitialiser'));
    await t.pumpAndSettle();
    expect(find.text('pending'), findsOneWidget);
    await t.tap(find.text('Action'));
    await t.pumpAndSettle();
    expect(find.text('Code de début'), findsNothing);
    await t.tap(find.text('Devis en attente'));
    await t.pumpAndSettle();
    expect(find.text('done'), findsNothing);
    expect(find.text('pending'), findsOneWidget);
  });
}
