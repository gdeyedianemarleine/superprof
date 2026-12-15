import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/billing_desk.dart';
import 'package:minprof/network.dart';

class _Billing extends Api {
  final routes = <Uri>[];
  bool rotate = false;
  @override
  Future<dynamic> call(String path, [Data? body, String? method]) async {
    final uri = Uri.parse(path);
    routes.add(uri);
    final q = uri.queryParameters;
    if (rotate && q['export'] != null) sessionId = 'next';
    return <String, dynamic>{
      'items': [
        {
          'kind': 'credit',
          'amount': 1500,
          'method': 'wave',
          'number': 'A-AAAAAAAAAAAAAAAAAAAAAAAA',
          'original': 'R-BBBBBBBBBBBBBBBBBBBBBBBB',
          'source': 'lesson',
          'created': '2026-02-10T12:30:00Z',
        },
      ],
      'totals': {'count': 1, 'net': -1500, 'receipts': 0, 'credits': 1500},
      'more': false,
      'csv': 'Montant;Avoir',
      'data': base64Encode(ascii.encode('%PDF-1.4')),
    };
  }
}

void main() {
  for (final admin in [false, true]) {
    testWidgets(
      'Justificatifs · export explicite, filtre et session · admin $admin',
      (t) async {
        t.view.physicalSize = Size(admin ? 1200 : 320, 850);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final api = _Billing();
        final files = <String>[];
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: BillingDesk(
                api: api,
                admin: admin,
                save: (name, bytes) async => files.add(name),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(api.routes.single.path, admin ? 'admin/billing' : 'me/billing');
        final month = api.routes.last.queryParameters['month'];
        Future<void> click(String title) async {
          final node = find.text(title);
          await t.ensureVisible(node);
          await t.pumpAndSettle();
          await t.tap(node);
          await t.pumpAndSettle();
        }

        await t.tap(find.byTooltip('Mois précédent'));
        await t.pumpAndSettle();
        expect(api.routes.last.queryParameters['month'], isNot(month));
        await click('Avoirs');
        expect(api.routes.last.queryParameters['kind'], 'credit');
        expect(find.text('-1 500 F CFA'), findsOneWidget);
        expect(find.text('Reçu d’origine'), findsOneWidget);
        await click('Enregistrer en PDF');
        await click('Annuler');
        expect(files, isEmpty);
        await click('Enregistrer en PDF');
        await click('Télécharger le PDF');
        expect(files.single, endsWith('.pdf'));
        expect(
          api.routes.last.queryParameters['number'],
          'A-AAAAAAAAAAAAAAAAAAAAAAAA',
        );
        await click('Exporter en CSV');
        await click('Télécharger le CSV');
        expect(files.last, endsWith('.csv'));
        expect(api.routes.last.queryParameters['export'], 'csv');
        api.rotate = true;
        await click('Exporter en CSV');
        await click('Télécharger le CSV');
        expect(files.length, 2);
        expect(t.takeException(), isNull);
      },
    );
  }
}
