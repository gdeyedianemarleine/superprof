import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/account_records.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  final calls = <String>[];
  final reads = <Data>[];
  bool deny = false;
  @override
  Future<dynamic> call(String path, [Data? body, String? method]) async {
    calls.add(path);
    if (deny) throw 'Accès refusé.';
    if (body != null) reads.add(body);
    final common = <String, dynamic>{
      'active': true,
      'created': '2026-01-03T13:20:00Z',
    };
    return <String, dynamic>{
      ...common,
      'page': 1,
      'pages': 1,
      'total': 1,
      'items': [
        {'id': 'abcdf010-0000-1234-4567-000000001010', ...common},
      ],
      'emailVerified': true,
      'smsVerified': true,
      'diploma': 'verified',
      'weeklyDays': 2,
      'weeklyMinutes': 135,
      'communes': ['Cocody'],
      'minimumTeachers': 5,
      'validation': 'Validée',
      'bookings': 2,
      'completed': 1,
      'children': 3,
      'offers': [
        {'subject': 'Mathématiques', 'grade': '3e', 'hourly': 3000},
      ],
      'changes': [
        {'at': common['created'], 'label': 'Candidature validée'},
      ],
      'services': [
        {
          'start': common['created'],
          'subject': 'Mathématiques',
          'state': 'Terminée',
        },
      ],
    };
  }
}

void main() {
  Future<void> tap(WidgetTester tester, String value) async {
    final target = find.text(value);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  for (final width in [320.0, 1250.0]) {
    testWidgets('Consultation motivée, rubriques et purge à $width px', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 850);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      final api = _Api();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: AccountRecords(api: api)),
        ),
      );
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'ABCD');
      await tap(t, 'Rechercher');
      expect(api.calls.last, endsWith('&q=abcd'));
      await tap(t, 'Consulter');
      await tap(t, 'Annuler');
      expect(api.reads, isEmpty);
      await tap(t, 'Consulter');
      await tap(t, 'Assistance');
      expect(api.reads.single, {
        'role': 'teacher',
        'section': 'profile',
        'reason': 'support',
        'page': 1,
      });
      expect(find.text('Candidature · Validée'), findsOneWidget);
      expect(find.text('Justificatif validé'), findsOneWidget);
      expect(find.textContaining('2 h 15 sur 2 jours'), findsOneWidget);
      await t.drag(find.byType(ListView), const Offset(0, -380));
      await t.pumpAndSettle();
      expect(find.textContaining('Cocody'), findsOneWidget);
      expect(find.textContaining('au moins 5 répétiteurs'), findsOneWidget);
      expect(find.textContaining('vérifiée par SMS'), findsNothing);
      await t.drag(find.byType(ListView), const Offset(0, 600));
      await t.pumpAndSettle();
      await tap(t, 'Prestations');
      expect(find.text('Mathématiques · Terminée'), findsOneWidget);
      await tap(t, 'Modifications');
      expect(find.text('Candidature validée'), findsOneWidget);
      await tap(t, 'Liste des comptes');
      await tap(t, 'Parents');
      await tap(t, 'Consulter');
      await tap(t, 'Litige');
      expect(find.text('Enfants associés · 3'), findsOneWidget);
      expect(find.text('Session parent vérifiée par SMS'), findsOneWidget);
      expect(find.textContaining('Cocody'), findsNothing);
      expect(find.textContaining('Justificatif'), findsNothing);
      expect(find.textContaining('Candidature'), findsNothing);
      api.deny = true;
      await t.tap(find.byTooltip('Actualiser'));
      await t.pumpAndSettle();
      expect(find.text('Accès refusé.'), findsOneWidget);
      expect(find.text('Enfants associés · 3'), findsNothing);
      expect(find.textContaining('vérifiée par SMS'), findsNothing);
      expect(t.takeException(), isNull);
    });
  }
}
