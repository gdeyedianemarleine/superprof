import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/discovery/feed.dart';
import 'package:minprof/network.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

Data frame(int n, {int server = 0, int expiry = 90}) {
  final t = DateTime.utc(2024);
  String at(int seconds) => t.add(Duration(seconds: seconds)).toIso8601String();
  return {
    'id': 's',
    'version': n,
    'time': at(server),
    'items': [
      {'expires': at(expiry), 'age': server},
    ],
  };
}

class Sink implements WebSocketSink {
  @override
  Future<void> close([int? closeCode, String? closeReason]) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Socket implements WebSocketChannel {
  final controller = StreamController<dynamic>();
  @override
  Stream<dynamic> get stream => controller.stream;
  @override
  final sink = Sink();
  @override
  Future<void> get ready => Future.value();
  @override
  int? get closeCode => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Network extends Api {
  int polls = 0;
  final sockets = <Socket>[];
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (route == 'searches') return frame(1);
    if (method == 'DELETE') return {};
    polls++;
    throw 'Pas de réseau';
  }

  @override
  WebSocketChannel subscribe(String id) {
    final socket = Socket();
    sockets.add(socket);
    return socket;
  }
}

void main() {
  test('Une réponse tardive ne réactive pas un signal expiré', () {
    int ms = 0;
    final feed = Feed(Network(), milliseconds: () => ms)..id = 's';
    feed.receive(frame(1, expiry: 3));
    expect(feed.items, hasLength(1));
    ms = 4000;
    feed.receive(frame(2, server: 1, expiry: 3));
    expect(feed.items, isEmpty);
  });
  testWidgets('Canal silencieux, repli HTTP, reconnexion et arrêt', (
    tester,
  ) async {
    final api = Network();
    int ms = 0;
    final feed = Feed(api, milliseconds: () => ms);
    await feed.search({});
    ms = 10000;
    await tester.pump(const Duration(seconds: 10));
    expect(feed.offline, isTrue);
    expect(api.polls, 1);
    expect(feed.items.first['age'], 10);
    ms = 12000;
    await tester.pump(const Duration(seconds: 2));
    expect(api.sockets, hasLength(2));
    api.sockets.last.controller.add(
      jsonEncode(frame(3, server: 12, expiry: 13)),
    );
    await tester.pump();
    expect(feed.offline, isFalse);
    ms = 13000;
    await tester.pump(const Duration(seconds: 1));
    expect(feed.items, isEmpty);
    feed.stop();
    api.sockets.last.controller.add(jsonEncode(frame(4)));
    await tester.pump(const Duration(seconds: 40));
    expect(feed.items, isEmpty);
    expect(api.polls, 1);
    feed.dispose();
  });
}
