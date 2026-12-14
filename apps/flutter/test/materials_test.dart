import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';
import 'package:minprof/ui.dart';
import 'package:file_picker/file_picker.dart';
import 'dart:convert';

const id = 'b085340e-f02c-4ccc-a324-aa56f67570f7';
const route = 'materials/lesson';
const text = 'Calculez la somme de 3 et 7.';

class SheetsApi extends Api {
  bool exists = false, revoked = false;
  bool binaryEnabled = false;
  String? format;
  List<int> payload = [];
  String? receivedFormat;
  int accesses = 0;
  final calls = <String>[];
  Data? submitted;
  Data listing() => {
    'items': [
      if (exists)
        <String, dynamic>{
          'id': id,
          'title': 'Calcul',
          'size': format == null ? utf8.encode(text).length : payload.length,
          if (format != null) 'format': format,
          'created': '2026-12-12T09:10:00Z',
        },
    ],
    'limit': 5,
    'binary_enabled': binaryEnabled,
    'max_binary_bytes': 1048576,
    'max_bytes': 32768,
    'can_upload': true,
  };
  @override
  Future<dynamic> call(String path, [Data? body, String? method]) async {
    calls.add(path);
    if (path == route && body == null) return listing();
    if (path == route) {
      submitted = body;
      if (body?['format'] != null) {
        format = body!['format'];
        payload = base64Decode(body['base64']);
      }
      exists = true;
      return {'id': id};
    }
    if (path == 'materials/$id/access') {
      if (revoked) throw 'Partage suspendu.';
      return {'access_token': 'token-${++accesses}'};
    }
    if (path == 'materials/$id/download') {
      expect(body, {'token': 'token-$accesses'});
      if (format != null)
        return {
          'format': receivedFormat ?? format,
          'base64': base64Encode(payload),
          'filename': '../../unsafe.exe',
        };
      return {'text': text, 'filename': '../../unsafe'};
    }
    if (path == 'materials/$id/remove' && method == 'DELETE') {
      exists = false;
      return {'removed': true};
    }
    throw StateError(path);
  }
}

Future<void> render(
  WidgetTester t,
  SheetsApi api, {
  bool teacher = false,
  Future<void> Function(String, String)? save,
  Future<PlatformFile?> Function()? pickBinary,
  Future<void> Function(String, List<int>)? saveBinary,
}) async {
  t.view.physicalSize = const Size(360, 760);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    MaterialApp(
      theme: theme(),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: MaterialsPanel(
            api: api,
            initial: api.listing(),
            teacher: teacher,
            route: route,
            lesson: 'Mathématiques · 3e',
            save: save,
            pickBinary: pickBinary,
            saveBinary: saveBinary,
          ),
        ),
      ),
    ),
  );
}

Future<void> tap(WidgetTester t, String title) async {
  final target = find.text(title);
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

PlatformFile sample(String name, List<int> bytes, {int? size}) => PlatformFile(
  name: name,
  size: size ?? bytes.length,
  readStream: Stream.value(bytes),
);

void main() {
  test(
    'PDF, PNG ou JPEG uniquement, limites des octets et signatures',
    () async {
      final pdf = utf8.encode('%PDF-1.5');
      final png = [137, 80, 78, 71, 13, 10, 26, 10, 0];
      final jpg = [255, 216, 255, 224];
      for (final entry in {
        'pdf': pdf,
        'png': png,
        'jpg': jpg,
        'jpeg': jpg,
      }.entries) {
        final file = await readBinaryMaterial(
          sample('fiche.${entry.key.toUpperCase()}', entry.value),
          1048576,
        );
        expect(file.format, entry.key == 'jpeg' ? 'jpg' : entry.key);
        expect(file.size, entry.value.length);
        expect(file.encoded, base64Encode(entry.value));
      }
      for (final input in [
        sample('fiche.pdf', jpg),
        sample('image.svg', png),
        sample('fiche.pdf.exe', pdf),
        sample('fiche.pdf', pdf, size: 1048577),
        sample('fiche.pdf', [], size: 0),
      ]) {
        await expectLater(
          readBinaryMaterial(input, 1048576),
          throwsA(isA<String>()),
        );
      }
      await expectLater(
        readBinaryMaterial(sample('fiche.pdf', pdf, size: 1), 7),
        throwsA(isA<String>()),
      );
    },
  );
  testWidgets('Le texte reste disponible sans analyseur binaire', (t) async {
    final api = SheetsApi();
    await render(t, api, teacher: true);
    await tap(t, 'Nouveau document');
    expect(find.text('Joindre un PDF ou une image'), findsNothing);
    expect(find.text('Importer un fichier TXT'), findsOneWidget);
  });
  testWidgets(
    'Confirmation du respect de la vie privée et aucun nom de fichier transmis',
    (t) async {
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final api = SheetsApi()..binaryEnabled = true;
      final bytes = utf8.encode('%PDF-1.4');
      await render(
        t,
        api,
        teacher: true,
        pickBinary: () async => sample('prive.pdf', bytes),
      );
      await tap(t, 'Nouveau document');
      await t.enterText(find.byType(TextField).first, 'Exercices');
      await tap(t, 'Joindre un PDF ou une image');
      expect(find.text('prive.pdf'), findsNothing);
      expect(find.byType(TextField), findsOneWidget);
      await tap(t, 'Vérifier le document');
      expect(find.textContaining('Protégez les mineurs'), findsOneWidget);
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Partager avec la famille'),
            )
            .onPressed,
        isNull,
      );
      expect(api.calls, isEmpty);
      await t.ensureVisible(find.byType(Checkbox));
      await t.pumpAndSettle();
      await t.tap(find.byType(Checkbox));
      await t.pumpAndSettle();
      await tap(t, 'Partager avec la famille');
      expect(api.submitted, {
        'title': 'Exercices',
        'format': 'pdf',
        'base64': base64Encode(bytes),
      });
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Image enregistrée sur demande uniquement, nom local sûr, sans aperçu',
    (t) async {
      final api = SheetsApi()
        ..exists = true
        ..format = 'jpg'
        ..payload = [255, 216, 255, 224];
      final saved = <String>[];
      await render(
        t,
        api,
        saveBinary: (name, data) async {
          saved.add(name);
          expect(data, api.payload);
        },
      );
      await tap(t, 'Détails du document');
      expect(api.calls, isEmpty);
      expect(find.byType(Image), findsNothing);
      expect(find.textContaining('Aucun aperçu'), findsOneWidget);
      await tap(t, 'Télécharger le fichier JPEG');
      expect(api.accesses, 1);
      expect(saved, ['fiche-$id.jpg']);
    },
  );
  testWidgets('Un fichier au format inattendu est refusé', (t) async {
    final api = SheetsApi()
      ..exists = true
      ..format = 'pdf'
      ..receivedFormat = 'png'
      ..payload = utf8.encode('%PDF-1.5');
    bool saved = false;
    await render(
      t,
      api,
      saveBinary: (name, data) async {
        saved = true;
      },
    );
    await tap(t, 'Détails du document');
    await tap(t, 'Télécharger le fichier PDF');
    expect(saved, isFalse);
    expect(find.textContaining('Document invalide'), findsOneWidget);
  });
  test('Lecture bornée, extension et format UTF-8 stricts', () async {
    PlatformFile file(List<int> bytes, {String name = 'test.txt', int? size}) =>
        PlatformFile(
          name: name,
          size: size ?? bytes.length,
          readStream: Stream.value(bytes),
        );
    expect(
      await readMaterialFile(file(utf8.encode('Écrire\r\nune phrase.'))),
      'Écrire\nune phrase.',
    );
    for (final invalid in [
      file([0, 1]),
      file([255]),
      file([], size: 32769),
      file([65], name: 'test.pdf'),
      file(List.filled(32769, 65), size: 32),
    ]) {
      await expectLater(readMaterialFile(invalid), throwsA(isA<String>()));
    }
  });
  testWidgets(
    'Parent en lecture seule, second accès pour le fichier et nom local sûr',
    (t) async {
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final api = SheetsApi()..exists = true;
      final saved = <String>[];
      await render(
        t,
        api,
        save: (n, s) async {
          saved.addAll([n, s]);
        },
      );
      expect(find.text('Nouveau document'), findsNothing);
      expect(find.text('Retirer la fiche'), findsNothing);
      await tap(t, 'Lire la fiche');
      expect(find.text(text), findsOneWidget);
      expect(saved, isEmpty);
      await tap(t, 'Télécharger le fichier TXT');
      expect(api.accesses, 2);
      expect(saved, ['fiche-$id.txt', text]);
      expect(t.takeException(), isNull);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      expect(find.text(text), findsNothing);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
    },
  );
  testWidgets('Révocation après lecture empêche tout enregistrement local', (
    t,
  ) async {
    final api = SheetsApi()..exists = true;
    bool saved = false;
    await render(
      t,
      api,
      save: (_, _) async {
        saved = true;
      },
    );
    await tap(t, 'Lire la fiche');
    api.revoked = true;
    await tap(t, 'Télécharger le fichier TXT');
    expect(find.text('Partage suspendu.'), findsOneWidget);
    expect(find.text(text), findsNothing);
    expect(saved, isFalse);
  });
  testWidgets(
    'Saisie, relecture, confirmation et retrait explicite du professeur',
    (t) async {
      final api = SheetsApi();
      await render(t, api, teacher: true);
      await tap(t, 'Nouveau document');
      await tap(t, 'Relire la fiche');
      expect(find.textContaining('Précisez un titre'), findsOneWidget);
      await t.enterText(find.byType(TextField).first, 'Calcul');
      await t.enterText(find.byType(TextField).last, text);
      await tap(t, 'Relire la fiche');
      expect(api.calls, isEmpty);
      await tap(t, 'Partager avec la famille');
      expect(api.submitted, {'title': 'Calcul', 'text': text});
      expect(api.exists, isTrue);
      await tap(t, 'Retirer la fiche');
      expect(api.exists, isTrue);
      await tap(t, 'Confirmer le retrait');
      expect(api.exists, isFalse);
      expect(find.text('Fiche retirée.'), findsOneWidget);
    },
  );
}
