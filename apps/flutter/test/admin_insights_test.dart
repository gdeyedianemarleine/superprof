import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/operations.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  final routes = <String>[];
  bool denied = false;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    routes.add(route);
    if (denied) throw 'Administration interdite.';
    final common = <String, dynamic>{
      'start': '2026-02-01',
      'end': '2026-03-02',
      'fixture': false,
    };
    if (route.startsWith('admin/reservations'))
      return {
        ...common,
        'stats': <String, dynamic>{'total': 1},
        'page': 1,
        'pages': 1,
        'states': ['En attente'],
        'subjects': ['Français'],
        'items': [
          <String, dynamic>{
            'subject': 'Français',
            'state': 'En attente',
            'grade': 'CM2',
            'duration': 90,
            'start': '2026-02-15T12:00:00Z',
            'requested': '2026-02-10T10:15:00Z',
            'history': [
              {
                'date': '2026-02-10T10:15:00Z',
                'action': 'Demande reçue',
                'role': 'Parent',
              },
            ],
          },
        ],
      };
    if (route != 'admin/insights') throw 'Export indisponible.';
    return {
      ...common,
      'previousStart': '2026-01-02',
      'previousEnd': '2026-01-31',
      'updated': '2026-03-02T16:00:00Z',
      'live': <String, dynamic>{'registered': 7},
      'current': <String, dynamic>{'completed': 2, 'commissions': 500},
      'previous': <String, dynamic>{'completed': 1},
      'revenue': <String, dynamic>{'day': 0, 'month': 0, 'year': 500},
      'series': [
        <String, dynamic>{'day': '2026-02-06', 'amount': 500},
      ],
      'areas': [],
      'subjects': [],
      'tutors': [],
      'threshold': 5,
    };
  }
}

void main() {
  for (final width in [360.0, 1200.0]) {
    testWidgets('Pilotage et calendrier à $width px', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 840);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      final api = _Api();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OperationsPanel(api: api, initialSection: 'insights'),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(api.routes.single, 'admin/insights');
      Future<void> scroll(Finder finder, double delta) async {
        await t.scrollUntilVisible(
          finder,
          delta,
          scrollable: find.byType(Scrollable).first,
        );
        await t.pumpAndSettle();
      }

      await scroll(find.text('PDF'), 200);
      await t.tap(find.text('PDF'));
      await t.pumpAndSettle();
      expect(
        api.routes.last,
        'admin/insights?start=2026-02-01&end=2026-03-02&export=pdf',
      );
      await scroll(find.text('Communes les plus recherchées'), 240);
      await scroll(find.byTooltip('Autres outils'), -240);
      await t.tap(find.byTooltip('Autres outils'));
      await t.pumpAndSettle();
      await t.tap(find.byType(CheckedPopupMenuItem<String>).last);
      await t.pumpAndSettle();
      expect(api.routes.last, 'admin/reservations?page=1');
      final entry = find.textContaining('Français · CM2');
      await scroll(entry, 200);
      await t.tap(entry);
      await t.pumpAndSettle();
      await scroll(find.textContaining('Demande reçue'), 140);
      expect(t.takeException(), isNull);
    });
  }
  testWidgets('Refus explicite des indicateurs confidentiels', (t) async {
    final api = _Api()..denied = true;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OperationsPanel(api: api, initialSection: 'insights'),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Accès réservé à l’administration.'), findsOneWidget);
    expect(find.text('PDF'), findsNothing);
  });
}
