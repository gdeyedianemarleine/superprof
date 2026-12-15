import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/public_tutor.dart';
import 'package:minprof/network.dart';
import 'package:qr/qr.dart';

final _first = 'a' * 43;
final _second = 'B' * 41 + '_-';
final _qr = find.byKey(const ValueKey('catalog-qr'));

class _Api extends Api {
  _Api({this.domain = 'https://example.org'}) {
    sessionId = 'private-session';
    token = 'private-access';
  }

  final String domain;
  @override
  String get origin => domain;

  bool active = false;
  String code = '';
  int version = 0;
  final calls = <String>[];
  List<Data> items = [
    {'subject': 'Français', 'grade': 'CM2'},
  ];

  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    calls.add(route);
    if (route == 'me/tutor-link') {
      if (body != null) {
        expect(body['version'], version);
        active = body['publish'];
        code = !active
            ? ''
            : version == 0
            ? _first
            : _second;
        version++;
      }
      return <String, dynamic>{
        'active': active,
        'key': code,
        'items': items,
        'version': version,
      };
    }
    if (route == 'public/tutor?key=$code' && active) {
      return <String, dynamic>{'items': items};
    }
    throw 'Fiche indisponible.';
  }
}

Future<void> _show(WidgetTester t, Widget body) async {
  t.view.physicalSize = const Size(320, 680);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(MaterialApp(home: Scaffold(body: body)));
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, String text) async {
  final target = find.text(text).last;
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

// Compare every module of the painted code with the exact allowed public URL,
// including the four-module quiet zone. No session or profile text may be encoded.
Future<void> _expectCode(WidgetTester t, String key) async {
  final url = 'https://example.org/profil-public-repetiteur?fiche=$key';
  final expected = QrImage(
    QrCode.fromData(data: url, errorCorrectLevel: QrErrorCorrectLevel.M),
  );
  final boundary = t.renderObject<RenderRepaintBoundary>(_qr);
  final pixels = await t.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final width = image.width;
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return (width, data!);
  });
  final (width, data) = pixels!;
  final n = expected.moduleCount;
  final step = width / (n + 8);
  for (int row = -4; row < n + 4; row++) {
    for (int col = -4; col < n + 4; col++) {
      final black =
          row >= 0 &&
          col >= 0 &&
          row < n &&
          col < n &&
          expected.isDark(row, col);
      final y = ((row + 4.5) * step).floor();
      final x = ((col + 4.5) * step).floor();
      expect(
        data.getUint32((width * y + x) * 4),
        black ? 0x000000ff : 0xffffffff,
        reason: 'module $row,$col',
      );
    }
  }
}

void main() {
  testWidgets(
    'QR local uniquement après consentement et renouvelé avec le lien',
    (t) async {
      final api = _Api();
      await _show(t, TutorLinkDesk(api: api));
      expect(find.text('Afficher le QR code'), findsNothing);
      await _tap(t, 'Créer mon lien public');
      await _tap(t, 'Annuler');
      expect(api.version, 0);
      expect(_qr, findsNothing);
      await _tap(t, 'Créer mon lien public');
      await _tap(t, 'Autoriser le partage');
      expect(_qr, findsNothing);
      await _tap(t, 'Afficher le QR code');
      await _expectCode(t, _first);
      expect(api.calls, ['me/tutor-link', 'me/tutor-link']);
      await t.tap(find.byTooltip('Fermer'));
      await t.pumpAndSettle();
      await _tap(t, 'Remplacer le lien');
      await _tap(t, 'Autoriser le partage');
      await _tap(t, 'Afficher le QR code');
      await _expectCode(t, _second);
      await t.tap(find.byTooltip('Fermer'));
      await t.pumpAndSettle();
      await _tap(t, 'Désactiver le lien');
      await _tap(t, 'Désactiver');
      expect(find.text('Afficher le QR code'), findsNothing);
      expect(find.text('Copier le lien'), findsNothing);
      expect(api.version, 3);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('Un parent transmet exclusivement le lien public déjà consenti', (
    t,
  ) async {
    final api = _Api()
      ..active = true
      ..code = _second;
    final saved = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (method) async {
        if (method.method == 'Clipboard.setData') {
          saved.add(method.arguments['text']);
        }
        return null;
      },
    );
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await _show(t, PublicTutor(api: api, token: _second, browse: () {}));
    expect(_qr, findsNothing);
    await _tap(t, 'Partager cette fiche');
    await _expectCode(t, _second);
    expect(saved, isEmpty);
    await _tap(t, 'Copier le lien');
    expect(saved, [
      'https://example.org/profil-public-repetiteur?fiche=$_second',
    ]);
    expect(api.calls, ['public/tutor?key=$_second']);
    expect(_qr, findsNothing);
    await _show(t, PublicTutor(api: api, token: _first, browse: () {}));
    expect(find.text('Fiche indisponible'), findsOneWidget);
    expect(find.text('Partager cette fiche'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'Refus des clés invalides, offres absentes et origines non isolées',
    (t) async {
      for (final api in [
        _Api()..code = _first,
        _Api()
          ..active = true
          ..code = '$_first&other=private',
        _Api()
          ..active = true
          ..code = _first
          ..items = [],
        for (final origin in [
          'http://example.org',
          'https://example.org/?token=private',
          'https://example.org/#private',
          'https://private@example.org',
          'https://example.org/private',
        ])
          _Api(domain: origin)
            ..active = true
            ..code = _first,
      ]) {
        await _show(t, TutorLinkDesk(key: UniqueKey(), api: api));
        expect(find.text('Afficher le QR code'), findsNothing);
        expect(find.text('Copier le lien'), findsNothing);
        expect(t.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'Une nouvelle session ne peut pas ouvrir le code de la précédente',
    (t) async {
      final api = _Api()
        ..active = true
        ..code = _first;
      await _show(t, TutorLinkDesk(api: api));
      api.clearIdentity();
      await _tap(t, 'Afficher le QR code');
      expect(_qr, findsNothing);
      expect(api.calls, ['me/tutor-link']);
    },
  );
}
