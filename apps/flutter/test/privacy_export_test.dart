import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/privacy_export.dart';
import 'package:minprof/network.dart';
import 'package:minprof/ui.dart';

const sample = {
  'schema': 'minprof.personal.v1',
  'account': {'name': 'Nom privé'},
  'bookings': [],
};

class _Api extends Api {
  final calls = <Data>[];
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    calls.add({'route': route, ...?body});
    if (route == 'me/privacy/challenge') return {'delivery': 'sms'};
    if (route != 'me/privacy/req/export') throw StateError('Route inattendue');
    if (body!['code'] != '001234') throw 'Code invalide ou expiré.';
    return sample;
  }
}

Future<void> tap(WidgetTester t, String label) async {
  final target = find.text(label);
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  late _Api api;
  late List<String> downloads, copies;
  Future<void> render(WidgetTester t, {bool web = false}) async {
    api = _Api();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    downloads = [];
    copies = [];
    t.view.physicalSize = const Size(360, 760);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData')
        copies.add(call.arguments['text']);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await t.pumpWidget(
      MaterialApp(
        theme: theme(),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: PrivacyExport(
              api: api,
              requestId: 'req',
              web: web,
              download: (s) async => downloads.add(s),
            ),
          ),
        ),
      ),
    );
    expect(find.textContaining('appareil personnel'), findsOneWidget);
    expect(api.calls, isEmpty);
    await tap(t, 'Demander le code');
    expect(api.calls.single, {
      'route': 'me/privacy/challenge',
      'kind': 'export',
      'request_id': 'req',
    });
    expect(find.textContaining('001234'), findsNothing);
    expect(find.textContaining('reçu par SMS'), findsOneWidget);
  }

  Future<void> prepare(WidgetTester t) async {
    await t.enterText(find.byType(TextField), '001234');
    await tap(t, 'Préparer mon export');
    expect(api.calls.last, {
      'route': 'me/privacy/req/export',
      'code': '001234',
    });
    expect(find.text('Export prêt'), findsOneWidget);
    expect(downloads, isEmpty);
    expect(copies, isEmpty);
    expect(find.textContaining('Nom privé'), findsNothing);
  }

  test('Seules les demandes d’export traitées permettent une récupération', () {
    expect(
      canOpenExport({'kind': 'export', 'state': 'Réponse transmise'}),
      isTrue,
    );
    expect(canOpenExport({'kind': 'export', 'state': 'En cours'}), isFalse);
    expect(
      canOpenExport({'kind': 'fermeture', 'state': 'Réponse transmise'}),
      isFalse,
    );
  });
  testWidgets('Code incorrect, aperçu privé, copie avec accord explicite', (
    t,
  ) async {
    await render(t);
    await t.enterText(find.byType(TextField), '123');
    await tap(t, 'Préparer mon export');
    expect(api.calls.length, 1);
    await t.enterText(find.byType(TextField), '111111');
    await tap(t, 'Préparer mon export');
    expect(find.text('Code invalide ou expiré.'), findsOneWidget);
    await prepare(t);
    await tap(t, 'Consulter mes données');
    expect(find.textContaining('Nom privé'), findsOneWidget);
    await tap(t, 'Masquer mes données');
    expect(find.textContaining('Nom privé'), findsNothing);
    await tap(t, 'Copier mes données');
    expect(find.textContaining('synchronisés'), findsOneWidget);
    await tap(t, 'Annuler');
    expect(copies, isEmpty);
    await tap(t, 'Copier mes données');
    await tap(t, 'Confirmer la copie');
    expect(jsonDecode(copies.single), sample);
    expect(downloads, isEmpty);
  });
  testWidgets('Téléchargement Web volontaire, sans copie', (t) async {
    await render(t, web: true);
    await prepare(t);
    expect(find.text('Copier mes données'), findsNothing);
    await tap(t, 'Télécharger le fichier JSON');
    expect(jsonDecode(downloads.single), sample);
    expect(copies, isEmpty);
  });
}
