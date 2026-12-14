import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import '../../network.dart';

class Feed extends ChangeNotifier {
  Feed(this.api);
  final Api api;
  String id = '', error = '';
  int epoch = 0, version = 0;
  bool loading = false, offline = false;
  List items = [];
  DateTime last = DateTime.now();
  Timer? tick;
  WebSocketChannel? channel;
  int elapsed = 0;
  void stop() {
    epoch++;
    tick?.cancel();
    channel?.sink.close();
    if (id.isNotEmpty)
      api.call('searches/$id', {}, 'DELETE').catchError((_) {});
    id = '';
    version = 0;
    items = [];
    error = '';
    offline = false;
    elapsed = 0;
  }

  Future<void> search(Data filters) async {
    stop();
    final current = epoch;
    loading = true;
    notifyListeners();
    try {
      final data = await api.call('searches', filters);
      if (current != epoch) return;
      id = data['id'];
      receive(data);
      connect(current);
      tick = Timer.periodic(const Duration(seconds: 1), (_) async {
        elapsed++;
        final before = items.length;
        items.removeWhere(
          (r) =>
              r['expires'] != null &&
              (DateTime.parse(r['expires']).isBefore(DateTime.now()) ||
                  DateTime.now().difference(last).inSeconds >= 90),
        );
        if (before != items.length || elapsed % 5 == 0) notifyListeners();
        if (elapsed % 30 == 0 && offline) {
          try {
            final data = await api.call('searches/$id');
            if (current == epoch) {
              receive(data);
              connect(current);
            }
          } catch (_) {}
        }
      });
    } catch (e) {
      if (current == epoch) error = e.toString();
    }
    if (current == epoch) {
      loading = false;
      notifyListeners();
    }
  }

  void connect(int current) {
    void lost() {
      if (current == epoch) {
        offline = true;
        notifyListeners();
      }
    }

    channel = api.subscribe(id);
    channel!.ready.catchError((_) {
      lost();
    });
    channel!.stream.listen(
      (e) {
        if (current == epoch) {
          offline = false;
          receive(jsonDecode(e));
        }
      },
      onError: (_) => lost(),
      onDone: lost,
    );
  }

  void receive(Data data) {
    if (data['id'] != id || data['version'] <= version) return;
    version = data['version'];
    items = data['items'];
    last = DateTime.now();
    notifyListeners();
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}
