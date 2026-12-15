import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/reconciliation.dart';
import 'package:minprof/network.dart';
import 'package:minprof/ui.dart';

const ref = 'MP-1234567890ABCDEF1234567890ABCDEF';
const header = 'reference,amount,currency\r\n';
const csv = '$header"$ref",5000,XOF\r\n';
PlatformFile file(String value) => PlatformFile(
  name: 'test.CSV',
  size: value.length,
  readStream: Stream.value(utf8.encode(value)),
);
const item = {
  'reference': ref,
  'line': 2,
  'issue': 'amount_mismatch',
  'expected': 5500,
  'received': 5000,
};

class _Server extends Api {
  final calls = <Data>[];
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    expect(route, 'admin/reconciliation');
    calls.add(body!);
    return {
      'start': body['start'],
      'end': body['end'],
      'fixture': false,
      'currency': 'XOF',
      'rows': 1,
      'verified': 1,
      'matched': 0,
      'items': [item],
    };
  }
}

Future<void> tap(WidgetTester t, String label) async {
  final target = find.text(label);
  if (target.evaluate().isEmpty)
    await t.scrollUntilVisible(
      target,
      200,
      scrollable: find.byType(Scrollable).first,
    );
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  test(
    'Le relevé UTF-8 accepte guillemets et références absentes, sans autre colonne',
    () async {
      expect(await readStatement(file('\uFEFF$csv')), csv);
      const missing = '$header,5000,XOF';
      expect(await readStatement(file(missing)), missing);
      for (final input in [
        csv.replaceFirst('5000', '1.5'),
        csv.replaceFirst('XOF', 'EUR'),
        csv.replaceFirst(ref, '=1+1'),
        'nom,telephone\nAwa,0101010101',
        header + (',1,XOF\n' * 2001),
        'x' * 256001,
      ]) {
        await expectLater(readStatement(file(input)), throwsA(isA<String>()));
      }
    },
  );
  test('Un champ inattendu ne devient jamais une formule dans le CSV', () {
    expect(
      () => differencesCsv([
        {...item, 'reference': '=A1'},
      ]),
      throwsFormatException,
    );
    expect(
      () => differencesCsv([
        {...item, 'line': '=A1'},
      ]),
      throwsFormatException,
    );
    expect(
      differencesCsv([
        {
          ...item,
          'reference': '',
          'issue': 'missing_reference',
          'expected': null,
        },
      ]),
      contains('2,,Référence manquante,,5000'),
    );
  });
  testWidgets(
    'À 360 px et texte doublé, analyse explicite, export et réinitialisation',
    (t) async {
      t.view.physicalSize = const Size(360, 860);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final server = _Server();
      String output = '';
      await t.pumpWidget(
        MaterialApp(
          theme: theme(),
          home: Scaffold(
            body: ReconciliationPanel(
              api: server,
              start: '2026-01-02',
              end: '2026-01-31',
              fixture: false,
              pick: () async => file(csv),
              download: (name, content) async {
                output = content;
              },
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await tap(t, 'Choisir le fichier CSV');
      expect(server.calls, isEmpty);
      await tap(t, 'Analyser le relevé');
      expect(server.calls, [
        {'start': '2026-01-02', 'end': '2026-01-31', 'csv': csv},
      ]);
      await t.scrollUntilVisible(
        find.text('1 écart à vérifier'),
        175,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('1 écart à vérifier'), findsOneWidget);
      await tap(t, 'Exporter les écarts');
      expect(output, contains('2,$ref,Montant différent,5500,5000'));
      await tap(t, 'Nouveau relevé');
      expect(find.text('Exporter les écarts'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
}
