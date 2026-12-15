import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/payment_options.dart';
import 'package:minprof/network.dart';

class _Api extends Api {
  final calls = <String>[];
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    expect(body, isNull);
    calls.add(route);
    return <String, dynamic>{
      'role': 'parent',
      'jeko_methods': ['wave', 'unknown', 'wave'],
      'configured': {'jeko': false},
    };
  }
}

void main() {
  for (final admin in [true, false]) {
    testWidgets('Carte indisponible sans collecte ni paiement, admin=$admin', (
      t,
    ) async {
      final api = _Api();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              child: PaymentOptions(api: api, admin: admin),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Carte bancaire indisponible'), findsOneWidget);
      expect(find.text('Wave'), admin ? findsNothing : findsOneWidget);
      expect(find.text('unknown'), findsNothing);
      expect(api.calls, [admin ? 'admin/platform-status' : 'me']);
    });
  }
}
