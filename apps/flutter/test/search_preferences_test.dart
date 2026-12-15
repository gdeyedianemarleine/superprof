import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/discovery/feed.dart';
import 'package:minprof/network.dart';

void main() {
  test('Les critères sont privés et effacés au changement de session', () {
    final feed = Feed(Api());
    feed.sort = 'relevance';
    feed.grid = true;
    feed.publicName = 'Koffi';
    feed.minRating = 4;
    expect(feed.preferences(planned: false), {
      'weights': Feed.standardWeights,
      'publicName': 'Koffi',
      'minRating': 4,
      'sort': 'relevance',
    });
    feed.resetPreferences();
    expect(feed.preferences(planned: false), isEmpty);
    expect(feed.grid, isFalse);
  });
  test('Une séance planifiée ignore la distance et la fraîcheur GPS', () {
    final feed = Feed(Api());
    for (final mode in ['near', 'fresh']) {
      feed.sort = mode;
      expect(feed.preferences(planned: true), isEmpty);
    }
    feed.sort = 'relevance';
    feed.weights = [100, 0, 0, 0, 0];
    expect(feed.preferences(planned: true)['weights'], Feed.standardWeights);
  });
}
