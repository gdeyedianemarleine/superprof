import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/contact.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  final writes = <Data>[];
  final requests = <String>[];
  static const row = <String, dynamic>{
    'id': 'abcdefgh',
    'created': '2026-04-17T12:00:00Z',
    'state': 'active',
    'version': 2,
  };
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    requests.add(route);
    if (body != null) {
      writes.add(body);
      return {'id': 'abcdefgh'};
    }
    if (route.contains('?'))
      return {
        'items': [row],
        'more': false,
      };
    return <String, dynamic>{
      ...row,
      'message': 'Demande privée',
      'subject': 'Sujet',
      'email': 'abc@example.org',
    };
  }
}

void main() {
  testWidgets('E156 · consentement et confirmation sur mobile', (t) async {
    final api = _Api();
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 840);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ContactForm(api: api)),
      ),
    );
    final fields = find.byType(TextFormField);
    await t.enterText(fields.at(0), 'abc@example.org');
    await t.enterText(fields.at(1), 'Sujet');
    await t.enterText(fields.at(2), 'Question');
    final send = find.text('Envoyer la demande');
    await t.pumpAndSettle();
    await t.ensureVisible(send);
    expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    expect(api.requests, isEmpty);
    await t.tap(find.byType(Checkbox));
    await t.pumpAndSettle();
    await t.ensureVisible(send);
    await t.tap(send);
    await t.pumpAndSettle();
    expect(api.requests, isEmpty);
    await t.enterText(fields.at(2), 'Demande privée');
    await t.ensureVisible(send);
    await t.pumpAndSettle();
    await t.tap(send);
    await t.pumpAndSettle();
    expect(api.requests.single, 'public/contact');
    expect(api.writes.single, {
      'subject': 'Sujet',
      'email': 'abc@example.org',
      'message': 'Demande privée',
      'consent': true,
    });
    expect(find.text('Demande reçue'), findsOneWidget);
    expect(find.text('abc@example.org'), findsNothing);
  });
  testWidgets('A244 · détail privé et confirmation de clôture', (t) async {
    final api = _Api();
    await t.pumpWidget(MaterialApp(home: ContactInbox(api: api)));
    await t.pumpAndSettle();
    await t.tap(find.text('En cours'));
    await t.pumpAndSettle();
    expect(find.text('abc@example.org'), findsNothing);
    await t.tap(find.text('Demande abcdefgh'));
    await t.pumpAndSettle();
    expect(find.text('abc@example.org'), findsOneWidget);
    await t.ensureVisible(find.text('Clôturer'));
    await t.tap(find.text('Clôturer'));
    await t.pumpAndSettle();
    expect(api.writes, isEmpty);
    await t.tap(find.text('Confirmer'));
    await t.pumpAndSettle();
    expect(api.writes.single, {'version': 2, 'state': 'closed'});
  });
}
