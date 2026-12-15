import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';
import 'package:minprof/ui.dart';

Data lesson(
  String id,
  String state, {
  String payment = '',
  String subject = 'Français',
  int total = 3000,
  String nickname = 'Aya',
  bool blocked = false,
}) => {
  'id': id,
  'state': state,
  'payment': payment,
  'subject': subject,
  'nickname': nickname,
  'child': nickname,
  'grade': 'CM2',
  'start': '2025-07-0${id}T08:00:00Z',
  'price': {'total': total, 'duration': 60},
  'report': {'acquis': 'Acquis $id', 'suite': 'Prochaine étape $id'},
  'exercise': 'Exercice $id',
  'followup_at': '2025-07-12T08:00:00Z',
  'observation': 'avec_indice',
  'result': id == '1' ? 'seul' : '',
  'blocked': blocked,
};

class _NavigationApi extends Api {
  _NavigationApi(this.role);
  final String role;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (route == 'me')
      return {
        'name': 'Aya M.',
        'role': role,
        'fixture': false,
        'approved': true,
        'subjects': ['Français'],
      };
    if (route == 'bookings')
      return [lesson('1', 'Terminée', payment: 'Déclaré payé')];
    return [];
  }
}

void main() {
  testWidgets('La langue change sans remplacer le compte ou les séances', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 960);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    await t.pumpWidget(
      ProviderScope(
        overrides: [transport.overrideWithValue(_NavigationApi('parent'))],
        child: const Minprof(),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Compte'));
    await t.pumpAndSettle();
    final state = t.state<AppState>(find.byType(Shell));
    final visible = state.bookings;
    final generation = state.generation;
    await t.tap(find.text('English'));
    await t.pumpAndSettle();
    expect(find.text('My account'), findsOneWidget);
    expect(state.bookings, same(visible));
    expect(state.generation, generation);
    await t.tap(find.text('Overview'));
    await t.pumpAndSettle();
    expect(find.text('Family overview'), findsOneWidget);
    expect(state.bookings.single['id'], '1');
    await t.pumpWidget(const SizedBox.shrink());
  });

  for (final role in ['parent', 'teacher']) {
    testWidgets('Compte et Bilan à 360 px · $role', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(360, 800);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      await t.pumpWidget(
        ProviderScope(
          overrides: [transport.overrideWithValue(_NavigationApi(role))],
          child: const Minprof(),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Compte'));
      await t.pumpAndSettle();
      expect(find.text('Mon compte'), findsOneWidget);
      await t.tap(find.text('Bilan'));
      await t.pumpAndSettle();
      expect(find.textContaining('Tableau de bord'), findsOneWidget);
      await t.scrollUntilVisible(
        find.text(
          role == 'teacher' ? 'Rémunération brute' : 'Dépenses de la famille',
        ),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }

  Future<void> render(
    WidgetTester t,
    AppState state, {
    bool narrow = false,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = narrow
        ? const Size(320, 850)
        : const Size(1280, 1800);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    await t.pumpWidget(
      MaterialApp(
        theme: theme(),
        home: Scaffold(body: state.dashboard()),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, String title) async {
    await t.tap(find.text(title).last);
    await t.pumpAndSettle();
  }

  testWidgets(
    'Famille, suivi à J+7 et paiements des seules séances terminées',
    (t) async {
      final state = AppState()
        ..me = {'role': 'parent'}
        ..bookings = [
          lesson('1', 'Terminée', payment: 'Confirmé par Jèko'),
          lesson(
            '2',
            'Terminée',
            payment: 'Réception confirmée',
            total: 3500,
            subject: 'Sciences',
            nickname: 'Paul',
          ),
          lesson('3', 'Annulée', total: 50000),
          lesson('4', 'En revue', total: 12000),
          lesson('5', 'Terminée', total: 1000, blocked: true),
        ];
      await render(t, state);
      expect(find.text('7 500 F'), findsOneWidget);
      expect(find.text('3 500 F'), findsOneWidget);
      expect(find.text('3 000 F'), findsOneWidget);
      expect(find.text('1 000 F'), findsOneWidget);
      expect(find.text('Acquis 2'), findsOneWidget);
      expect(find.text('Acquis 5'), findsNothing);
      expect(find.text('Partager le résultat'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Retours des familles, 1 sur 2'),
        findsOneWidget,
      );
      await tap(t, 'Tous les enfants');
      await tap(t, 'Paul · CM2');
      expect(find.text('3 500 F'), findsNWidgets(2));
      await tap(t, 'Toutes les matières');
      await tap(t, 'Français');
      expect(find.text('Aucune séance pour ces filtres'), findsOneWidget);
      await tap(t, 'Tout afficher');
      expect(find.text('7 500 F'), findsOneWidget);
    },
  );

  testWidgets('Enseignant, tâches et déclarations distinctes des règlements', (
    t,
  ) async {
    final state = AppState()
      ..me = {'role': 'teacher'}
      ..bookings = [
        lesson('1', 'Terminée', payment: 'Déclaré payé', total: 6000),
        lesson('2', 'En attente'),
        lesson('3', 'En cours'),
      ];
    await render(t, state);
    expect(find.text('Tous les enfants'), findsNothing);
    expect(find.text('Rémunération brute'), findsOneWidget);
    expect(find.text('6 000 F'), findsNWidgets(2));
    expect(find.text('Confirmer la réception'), findsOneWidget);
    expect(find.text('Déposer un bilan'), findsOneWidget);
    expect(find.text('Accepter cet horaire'), findsOneWidget);
    expect(find.text('Partager le résultat'), findsNothing);
  });

  testWidgets('Les litiges sont isolés du règlement direct et du net', (
    t,
  ) async {
    final state = AppState()
      ..me = {'role': 'teacher'}
      ..bookings = [
        {...lesson('1', 'En revue', total: 4200), 'settlement': 'disputed'},
        {
          ...lesson(
            '2',
            'Terminée',
            total: 5000,
            payment: 'Réception confirmée',
          ),
          'settlement': 'confirmed',
        },
      ];
    await render(t, state);
    expect(find.text('9 200 F'), findsOneWidget);
    expect(find.text('4 200 F'), findsOneWidget);
    expect(find.text('Montants contestés'), findsOneWidget);
    expect(find.text('Net reversé · Non vérifié'), findsOneWidget);
  });

  testWidgets('Mobile et grands caractères, état vide puis nouvelle séance', (
    t,
  ) async {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final state = AppState()..me = {'role': 'parent'};
    await render(t, state, narrow: true);
    expect(find.text('Votre premier cours'), findsOneWidget);
    state.bookings = [lesson('1', 'À valider')];
    await render(t, state, narrow: true);
    expect(find.text('Votre premier cours'), findsNothing);
    await t.scrollUntilVisible(find.text('Valider la séance'), 250);
    expect(t.takeException(), isNull);
    await t.scrollUntilVisible(find.text('Dépenses de la famille'), 250);
    expect(t.takeException(), isNull);
  });
}
