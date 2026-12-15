import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';

class RecoveryApi extends Api {
  final List<Data> calls = [];
  bool fail = false, sms = true;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    calls.add({'route': route, ...?body});
    if (route == 'me/phone/challenge')
      return {
        'id': 'c1',
        if (sms)
          'delivery': 'sms'
        else ...{
          'oldCode': '123456',
          'newCode': '987654',
        },
        'expires': '2026-12-14T12:00:00Z',
      };
    if (fail) throw 'Code non valide';
    return {'changed': true, 'simulatedNotice': true, 'revoked': 1};
  }
}

Future<void> start(WidgetTester t, RecoveryApi api) async {
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (ctx) => TextButton(
            onPressed: () => showModalBottomSheet<String>(
              context: ctx,
              isScrollControlled: true,
              builder: (_) => SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: PhoneChangeForm(api: api),
              ),
            ),
            child: const Text('Numéro'),
          ),
        ),
      ),
    ),
  );
  await t.tap(find.text('Numéro'));
  await t.pumpAndSettle();
}

Future<void> press(WidgetTester t, String title) async {
  final target = find.text(title);
  await t.pumpAndSettle();
  t.testTextInput.hide();
  await t.pumpAndSettle();
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('Refus des codes renvoyés par le serveur', (t) async {
    final api = RecoveryApi()..sms = false;
    await start(t, api);
    await t.enterText(find.byType(TextFormField), '0700000000');
    await press(t, 'Demander les deux codes');
    expect(find.textContaining('123456'), findsNothing);
    expect(find.textContaining('indisponible'), findsOneWidget);
    expect(find.byType(TextFormField), findsOneWidget);
  });
  testWidgets('Changement par SMS sans code local dans la réponse', (t) async {
    final api = RecoveryApi()..sms = true;
    await start(t, api);
    await t.enterText(find.byType(TextFormField), '0700000000');
    await press(t, 'Demander les deux codes');
    expect(find.text('Saisissez le code reçu par SMS.'), findsNWidgets(2));
    expect(find.textContaining('simulé'), findsNothing);
    expect(find.textContaining('null'), findsNothing);
    await t.enterText(find.byType(TextFormField).first, '012345');
    await t.enterText(find.byType(TextFormField).last, '012346');
    await press(t, 'Confirmer le changement');
    expect(api.calls.last['oldCode'], '012345');
    expect(api.calls.last['newCode'], '012346');
    expect(find.byType(PhoneChangeForm), findsNothing);
  });

  testWidgets(
    'Validation du numéro local et contrôle des deux codes sur petit écran',
    (t) async {
      t.view.physicalSize = const Size(360, 800);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final api = RecoveryApi();
      await start(t, api);
      await t.enterText(find.byType(TextFormField), '000');
      await press(t, 'Demander les deux codes');
      expect(api.calls, isEmpty);
      await t.enterText(find.byType(TextFormField), '01 00 00 00 01');
      await press(t, 'Demander les deux codes');
      expect(api.calls.single, {
        'phone': '+2250100000001',
        'route': 'me/phone/challenge',
      });
      await t.enterText(find.byType(TextFormField).first, '123456');
      await press(t, 'Confirmer le changement');
      expect(api.calls.length, 1);
      await t.enterText(find.byType(TextFormField).last, '987654');
      await press(t, 'Confirmer le changement');
      expect(api.calls.last, {
        'route': 'me/phone',
        'id': 'c1',
        'oldCode': '123456',
        'newCode': '987654',
      });
      expect(find.byType(PhoneChangeForm), findsNothing);
    },
  );
  testWidgets('Erreur serveur visible et réinitialisation des codes', (
    t,
  ) async {
    final api = RecoveryApi()..fail = true;
    await start(t, api);
    await t.enterText(find.byType(TextFormField), '+2250500000002');
    await press(t, 'Demander les deux codes');
    await t.enterText(find.byType(TextFormField).first, '123456');
    await t.enterText(find.byType(TextFormField).last, '111111');
    await press(t, 'Confirmer le changement');
    expect(find.text('Code non valide'), findsOneWidget);
    await press(t, 'Recommencer');
    expect(find.text('111111'), findsNothing);
    expect(find.text('Code non valide'), findsNothing);
    expect(find.text('Demander les deux codes'), findsOneWidget);
  });
}
