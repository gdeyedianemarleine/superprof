import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/offer_preview.dart';
import 'package:minprof/network.dart';
import 'package:minprof/ui.dart';

const draft = <String, dynamic>{
  'subject': 'Français',
  'grade': '3e',
  'area': 'Angré',
  'radius': 5000,
  'hourly': 3001,
  'travel': 500,
  'durations': [60, 90],
};

class _Api extends Api {
  int previews = 0;
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    expect(route, 'me/offers/preview');
    expect(body, draft);
    previews++;
    return {
      ...draft,
      'published': false,
      'prices': [
        {'duration': 60, 'total': 3501},
        {'duration': 90, 'total': 5002},
      ],
    };
  }
}

void main() {
  testWidgets('Le tarif serveur et le rayon sont confirmés explicitement', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = _Api();
    bool? confirmed;
    await tester.pumpWidget(
      MaterialApp(
        theme: theme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                confirmed = await confirmOffer(context, api, draft);
              },
              child: const Text('Aperçu'),
            ),
          ),
        ),
      ),
    );
    for (final action in ['Revenir', 'Confirmer l’offre']) {
      await tester.tap(find.text('Aperçu'));
      await tester.pumpAndSettle();
      expect(find.text('Angré'), findsOneWidget);
      expect(find.textContaining('5 km'), findsOneWidget);
      expect(find.text('5 002 F'), findsOneWidget);
      expect(confirmed, isNot(true));
      await tester.ensureVisible(find.text(action));
      await tester.pumpAndSettle();
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
      expect(confirmed, action != 'Revenir');
    }
    expect(api.previews, 2);
  });
}
