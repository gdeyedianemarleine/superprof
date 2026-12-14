import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/main.dart';
import 'package:minprof/network.dart';

class _Cases extends Api {
  final bool support;
  final posts = <Data>[];
  String status;
  _Cases(this.support, this.status);
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (body != null) {
      posts.add({'route': route, ...body});
      status = support ? 'Rétabli' : 'Réexamen';
      return {};
    }
    if (route != (support ? 'admin/messages' : 'messages/cases'))
      throw 'Route invalide';
    return [
      {
        'id': 'abc',
        'version': 4,
        'state': status,
        'text': 'Texte restreint',
        'reason': 'Motif privé',
        'decision': 'Décision motivée',
        'appeal': 'Recours',
      },
    ];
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
  testWidgets('Le signalement individuel reste distinct du blocage', (t) async {
    var blocks = 0, reports = 0;
    Future<void> bubble(Data item) async {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MessageBubble(
              message: {'text': 'Privé', 'version': 1, ...item},
              block: () => blocks++,
              report: () => reports++,
            ),
          ),
        ),
      );
    }

    await bubble({'mine': false});
    await tap(t, 'Signaler ce message');
    expect(reports, 1);
    expect(blocks, 0);
    await bubble({
      'hidden': true,
      'moderation': {'state': 'Signalé'},
    });
    expect(find.text('Privé'), findsNothing);
    expect(find.text('Signaler ce message'), findsNothing);
    await tap(t, 'Bloquer et signaler');
    expect(blocks, 1);
    await bubble({'mine': true});
    expect(find.text('Bloquer et signaler'), findsNothing);
    expect(find.text('Signaler ce message'), findsNothing);
  });
  for (final support in [true, false]) {
    testWidgets(
      support
          ? 'Assistance et rétablissement motivé'
          : 'Recours sans dévoiler le message ni le motif privé',
      (t) async {
        t.view.physicalSize = const Size(360, 800);
        t.view.devicePixelRatio = 1;
        t.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        final api = _Cases(support, support ? 'Réexamen' : 'Masqué');
        await t.pumpWidget(
          MaterialApp(
            home: MessageCases(api: api, role: support ? 'support' : 'teacher'),
          ),
        );
        await t.pumpAndSettle();
        await t.drag(find.byType(ListView), const Offset(0, -480));
        await t.pumpAndSettle();
        expect(
          find.text("Décision de l’assistance"),
          findsOneWidget,
          reason: t
              .widgetList<Text>(find.byType(Text))
              .map((e) => e.data)
              .toString(),
        );
        expect(
          find.text('Texte restreint'),
          support ? findsOneWidget : findsNothing,
        );
        expect(
          find.text('Motif privé'),
          support ? findsOneWidget : findsNothing,
        );
        final action = support ? 'Rétablir le message' : 'Demander un réexamen';
        await tap(t, action);
        await tap(t, 'Confirmer');
        expect(api.posts, isEmpty);
        await t.enterText(find.byType(TextFormField), ' Vérification ');
        await tap(t, 'Confirmer');
        expect(api.posts, [
          {
            'route': support ? 'admin/messages/abc' : 'messages/abc/appeal',
            'version': 4,
            if (support) ...{
              'hide': false,
              'decision': 'Vérification',
            } else
              'reason': 'Vérification',
          },
        ]);
        expect(find.text(action), findsNothing);
        expect(find.text(api.status), findsOneWidget);
      },
    );
  }
}
