import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/verification_monitor.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  bool fail = false;
  bool assigned = false;
  final writes = <Data>[];
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (fail) throw 'Accès refusé.';
    if (route == 'me/verification-monitor') {
      return <String, dynamic>{
        'state': 'rejected',
        'reason': 'Diplôme à renvoyer.',
        'documents': [
          <String, dynamic>{
            'kind': 'Identité',
            'created': '2026-01-01T09:00:00Z',
          },
        ],
      };
    }
    if (body != null) {
      expect(route, 'admin/verification-monitor/a/assign');
      writes.add(body);
      assigned = true;
      return <String, dynamic>{'version': 4};
    }
    return <String, dynamic>{
      'total': 1,
      'page': 1,
      'pages': 1,
      'staff': [
        <String, dynamic>{'id': 'b', 'label': 'EJF1', 'load': 0},
      ],
      'causes': ['Indisponibilité'],
      'items': [
        <String, dynamic>{
          'id': 'a',
          'label': 'RFT1',
          'identity': true,
          'diploma': false,
          'version': 3,
          'reviewer': assigned ? 'b' : null,
        },
      ],
    };
  }
}

Future<void> _tap(WidgetTester t, Finder control) async {
  await t.ensureVisible(control);
  await t.pumpAndSettle();
  await t.tap(control);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('320 px · suivi privé et perte d’accès', (t) async {
    await t.binding.setSurfaceSize(const Size(320, 680));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final api = _Api();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: VerificationMonitor(api: api, admin: false)),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Diplôme à renvoyer.'), findsOneWidget);
    expect(find.text('À déposer'), findsOneWidget);
    expect(find.text('Affecter'), findsNothing);
    api.fail = true;
    await _tap(t, find.byTooltip('Actualiser'));
    expect(find.text('Diplôme à renvoyer.'), findsNothing);
    expect(find.text('Accès refusé.'), findsOneWidget);
    expect(api.writes, isEmpty);
  });

  testWidgets('Un administrateur affecte le dossier sans valider', (t) async {
    final api = _Api();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: VerificationMonitor(api: api, admin: true)),
      ),
    );
    await t.pumpAndSettle();
    await _tap(t, find.text('Affecter'));
    final fields = find.byType(DropdownButtonFormField<String>);
    await _tap(t, fields.first);
    await _tap(t, find.text('EJF1 · 0 en cours').last);
    expect(
      t
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Confirmer'))
          .onPressed,
      isNull,
    );
    await _tap(t, fields.last);
    await _tap(t, find.text('Indisponibilité').last);
    await _tap(t, find.text('Confirmer'));
    expect(api.writes.single, {
      'version': 3,
      'reviewer': 'b',
      'cause': 'Indisponibilité',
    });
    expect(find.textContaining('Vérificateur EJF1'), findsOneWidget);
    expect(find.text('Valider'), findsNothing);
    expect(t.takeException(), isNull);
  });
}
