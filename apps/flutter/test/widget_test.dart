import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/discovery/feed.dart';
import 'package:minprof/network.dart';
import 'package:minprof/ui.dart';

void main() {
  test('Paquets hors ordre et autre recherche', () {
    final feed = Feed(Api())..id = 'a';
    feed.receive({
      'id': 'a',
      'version': 8,
      'items': [1],
    });
    feed.receive({'id': 'a', 'version': 7, 'items': []});
    feed.receive({'id': 'b', 'version': 9, 'items': []});
    expect(feed.items, [1]);
  });
  test('Affichage XOF', () => expect(money(5000), '5 000 F'));
}
