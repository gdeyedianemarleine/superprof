import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import '../../network.dart';

/// Private, session-bound inbox. Socket hints never carry personal data.
class Inbox extends ChangeNotifier {
  Inbox(this.api);
  final Api api;
  List<Data> rows = [];
  final Set<String> _seen = {};
  int get unread => rows.where((e) => !_seen.contains(_key(e))).length;
  bool isUnread(Data row) => !_seen.contains(_key(row));
  String _key(Data e) => e['id'] ?? jsonEncode(e);
  String _id = '';
  int _generation = 0, _attempt = 0;
  bool offline = false, failed = false;
  bool _pending = false;
  Future<void>? _request;
  Timer? _poll, _retry, _watch;
  WebSocketChannel? _socket;
  StreamSubscription<dynamic>? _listener;

  void start(String id) {
    if (id == _id) return;
    stop();
    if (id.isEmpty) return;
    _id = id;
    unawaited(sync());
    _connect();
    _poll = Timer.periodic(const Duration(seconds: 15), (timer) {
      if (offline || failed || timer.tick % 4 == 0) unawaited(sync());
    });
  }

  void _detach() {
    _watch?.cancel();
    _listener?.cancel().catchError((_) {});
    _listener = null;
    _socket?.sink.close().catchError((_) {});
    _socket = null;
  }

  void _connect() {
    final generation = _generation;
    void lost() {
      if (generation != _generation || (_retry?.isActive ?? false)) return;
      _detach();
      offline = true;
      notifyListeners();
      final seconds = 1 << min(6, _attempt++);
      _retry = Timer(
        Duration(milliseconds: seconds * 1000 + Random().nextInt(1000)),
        _connect,
      );
    }

    void watch() {
      _watch?.cancel();
      _watch = Timer(const Duration(seconds: 40), lost);
    }

    try {
      final socket = _socket = api.subscribe('alerts:$_id');
      watch();
      void disconnect() {
        if (socket == _socket) lost();
      }

      socket.ready.catchError((_) => disconnect());
      _listener = socket.stream.listen(
        (event) {
          if (socket != _socket) return;
          try {
            final hint = jsonDecode(event);
            if (hint['refresh'] != true && hint['heartbeat'] != true) return;
            watch();
            _attempt = 0;
            if (offline) {
              offline = false;
              notifyListeners();
            }
            if (hint['refresh'] == true) unawaited(sync());
          } catch (_) {
            disconnect();
          }
        },
        onDone: disconnect,
        onError: (_) => disconnect(),
      );
    } catch (_) {
      lost();
    }
  }

  Future<void> sync() {
    if (_request != null) {
      _pending = true;
      return _request!;
    }
    return _request = _load(_generation);
  }

  Future<void> _load(int generation) async {
    do {
      _pending = false;
      try {
        final events = await api
            .call('alerts')
            .timeout(const Duration(seconds: 15));
        if (generation != _generation) return;
        final unique = <String, Data>{};
        for (final row in events) {
          final entry = Data.from(row);
          unique[_key(entry)] = entry;
        }
        rows = unique.values.toList();
        _seen.retainAll(unique.keys);
        failed = false;
      } on SessionExpired {
        if (generation != _generation) return;
        stop();
        failed = true;
        notifyListeners();
        return;
      } catch (_) {
        if (generation != _generation) return;
        failed = true;
      }
      notifyListeners();
    } while (_pending && generation == _generation);
    if (generation == _generation) _request = null;
  }

  void markRead() {
    _seen.addAll(rows.map(_key));
    notifyListeners();
  }

  void stop() {
    _generation++;
    _id = '';
    _attempt = 0;
    _retry?.cancel();
    _poll?.cancel();
    _detach();
    _request = null;
    _pending = offline = failed = false;
    _seen.clear();
    rows = [];
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}
