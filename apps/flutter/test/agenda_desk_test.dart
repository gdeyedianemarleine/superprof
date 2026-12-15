import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/agenda_desk.dart';
import 'package:minprof/network.dart';
import 'package:minprof/ui.dart';

class _Api extends Api {
  final now = DateTime.now().toUtc();
  bool cancel = false;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    expect(route, 'bookings');
    expect(body, isNull);
    return [
      for (final n in [-1, 1, 2])
        <String, dynamic>{
          'id': 'secret$n',
          'nickname': 'Elève secret',
          'subject': 'Français',
          'state': n < 0
              ? 'Terminée'
              : cancel
              ? 'Annulée'
              : 'Confirmée',
          'price': {'duration': 90},
          'start': now.add(Duration(days: n)).toIso8601String(),
          'child': 'x',
          'learner_ref': 'y',
          'blocked': n == 2,
        },
    ];
  }
}

void main() {
  for (final width in [360.0, 768.0, 1440.0]) {
    testWidgets('Agenda calendrier, heures et export privé $width', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 900);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final api = _Api();
      String? content;
      await t.pumpWidget(
        MaterialApp(
          theme: theme(),
          home: Scaffold(
            body: AgendaDesk(
              api: api,
              parent: width != 768,
              save: (bytes) async {
                content = utf8.decode(bytes);
              },
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Mois suivant'));
      await t.pumpAndSettle();
      await t.tap(find.text('Historique'));
      await t.pumpAndSettle();
      expect(find.textContaining('1 h 30'), findsOneWidget);
      await t.tap(find.text('À venir'));
      await t.pumpAndSettle();
      expect(find.text('1 séance'), findsOneWidget);
      await t.tap(find.text('Exporter en ICS'));
      await t.pumpAndSettle();
      if (width == 768) api.cancel = true;
      await t.tap(find.text('Rappel 30 min avant'));
      await t.pumpAndSettle();
      if (width == 768) {
        expect(content, isNull);
        expect(find.textContaining('Les horaires ont changé'), findsOneWidget);
      } else {
        expect(content, contains('TRIGGER:-PT30M'));
        expect(content, contains('CLASS:PRIVATE'));
        expect(content, isNot(contains('secret')));
        expect(content, isNot(contains('Français')));
        expect('BEGIN:VEVENT'.allMatches(content!).length, 1);
      }
      await t.pumpWidget(const SizedBox());
      expect(t.takeException(), isNull);
    });
  }
}
