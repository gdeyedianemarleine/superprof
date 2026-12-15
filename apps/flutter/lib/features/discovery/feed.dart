import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import '../../network.dart';

class Feed extends ChangeNotifier {
  Feed(this.api, {int Function()? milliseconds, Random? random})
    : _now = milliseconds ?? _clock(),
      _random = random ?? Random();
  static int Function() _clock() {
    final clock = Stopwatch()..start();
    return () => clock.elapsedMilliseconds;
  }

  static const standardWeights = [30, 25, 20, 15, 10];
  String sort = 'subjects', publicName = '';
  int minRating = 0;
  List<int> weights = standardWeights;
  bool grid = false;

  void resetPreferences() {
    sort = 'subjects';
    publicName = '';
    minRating = 0;
    weights = standardWeights;
    grid = false;
  }

  Data preferences({required bool planned}) {
    if (planned && (sort == 'fresh' || sort == 'near')) sort = 'subjects';
    if (planned && weights.first == 100) weights = standardWeights;
    return {
      if (sort != 'subjects') 'sort': sort,
      if (publicName.isNotEmpty) 'publicName': publicName,
      if (minRating > 0) 'minRating': minRating,
      if (sort == 'relevance') 'weights': weights,
    };
  }

  final Api api;
  final selectedSubjects = <String>[];
  final int Function() _now;
  final Random _random;
  String id = '', error = '';
  int epoch = 0, version = 0;
  bool loading = false, offline = false;
  List items = [];
  List<Data> zones = [];
  Timer? _tick, _retry;
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _listener;
  int _lastSignal = 0, _lastSnapshot = 0, _lastPoll = 0, _attempts = 0;
  int? _serverOffset;
  bool _planned = false, _fetching = false;
  final _expiry = <Object, int>{};
  final _ages = <Object, int>{};

  void _detach() {
    final old = _channel;
    _channel = null;
    _listener?.cancel().catchError((_) {});
    _listener = null;
    old?.sink.close().catchError((_) {});
  }

  void _discard(String old) {
    if (old.isNotEmpty)
      api.call('searches/$old', {}, 'DELETE').catchError((_) {});
  }

  void stop() {
    epoch++;
    _tick?.cancel();
    _retry?.cancel();
    _detach();
    _discard(id);
    id = '';
    version = 0;
    items = [];
    zones = [];
    error = '';
    offline = false;
    loading = false;
    _serverOffset = null;
    _expiry.clear();
    _ages.clear();
    _fetching = false;
    _attempts = 0;
  }

  Future<void> search(Data filters) async {
    stop();
    final current = epoch;
    _planned = filters['start'] != null;
    loading = true;
    notifyListeners();
    final sent = _now();
    try {
      final data = await api.call('searches', filters);
      if (current != epoch) {
        _discard(data['id']);
        return;
      }
      id = data['id'];
      receive(data, sent: sent);
      _lastPoll = _now();
      _tick = Timer.periodic(
        const Duration(seconds: 1),
        (_) => _maintain(current),
      );
      _connect(current);
    } catch (e) {
      if (current == epoch) error = e.toString();
    }
    if (current == epoch) {
      loading = false;
      notifyListeners();
    }
  }

  void _maintain(int current) {
    if (current != epoch) return;
    final time = _now();
    if (_channel != null && time - _lastSignal >= (_planned ? 36000 : 10000)) {
      _lost(current);
    }
    if (offline && time - _lastPoll >= 30000) unawaited(_poll(current));
    if (_prune(time)) notifyListeners();
  }

  bool _prune(int time) {
    final before = items.length;
    final age = (time - _lastSnapshot) ~/ 1000;
    var changed = false;
    items.removeWhere((r) {
      if (r is! Map || r['expires'] == null) return false;
      if (age >= 90 || time >= (_expiry[r] ?? time)) return true;
      final seconds = (_ages[r] ?? 0) + age;
      if (r['age'] != seconds) {
        r['age'] = seconds;
        changed = true;
      }
      return false;
    });
    if (before != items.length && zones.isNotEmpty) {
      final counts = <Object, int>{};
      for (final row in items) {
        final zone = row['zone'];
        if (zone != null) counts[zone] = (counts[zone] ?? 0) + 1;
      }
      zones = [
        for (final z in zones)
          if ((counts[z['id']] ?? 0) >= 2) {...z, 'count': counts[z['id']]},
      ];
    }
    if (before > 0 && items.isEmpty)
      error = 'Signal expiré. Réessayez ou planifiez une séance.';
    return changed || items.length != before;
  }

  Future<void> _poll(int current) async {
    if (_fetching || current != epoch) return;
    _fetching = true;
    final sent = _lastPoll = _now();
    try {
      final data = await api
          .call('searches/$id')
          .timeout(const Duration(seconds: 15));
      if (current == epoch) receive(data, sent: sent);
    } catch (_) {
      // Keep only cards whose original, server-issued validity has not elapsed.
    } finally {
      if (current == epoch) _fetching = false;
    }
  }

  void _lost(int current) {
    if (current != epoch) return;
    _detach();
    if (!offline) {
      offline = true;
      unawaited(_poll(current));
      notifyListeners();
    }
    _retry?.cancel();
    final delay = (1 << min(5, _attempts++)) * 1000 + _random.nextInt(1000);
    _retry = Timer(Duration(milliseconds: delay), () => _connect(current));
  }

  void _connect(int current) {
    if (current != epoch || id.isEmpty) return;
    _lastSignal = _now();
    try {
      final socket = api.subscribe(id);
      _channel = socket;
      bool active() => current == epoch && identical(_channel, socket);
      void lost() {
        if (!active()) return;
        if (socket.closeCode == 4403) {
          stop();
          error = 'Recherche expirée ou accès retiré. Relancez la recherche.';
          notifyListeners();
          return;
        }
        _lost(current);
      }

      socket.ready.catchError((_) {
        lost();
      });
      _listener = socket.stream.listen(
        (event) {
          if (!active()) return;
          try {
            final data = jsonDecode(event);
            if (data['id'] != id || data['version'] <= version) return;
            // Every message contains a complete snapshot, including after a gap.
            _lastSignal = _now();
            _attempts = 0;
            offline = false;
            receive(data);
          } catch (_) {
            lost();
          }
        },
        onError: (_) => lost(),
        onDone: lost,
      );
    } catch (_) {
      _lost(current);
    }
  }

  void receive(Data data, {int? sent}) {
    if (data['id'] != id || data['version'] <= version) return;
    final time = _now();
    final server = DateTime.tryParse(
      data['time'] ?? '',
    )?.millisecondsSinceEpoch;
    // Map UTC to monotonic time. HTTP request start is a conservative bound.
    // A delayed packet cannot move the clock backwards or revive an old fix.
    if (server != null) {
      final offset = server - (sent ?? time);
      _serverOffset = max(offset, _serverOffset ?? offset);
    }
    _lastSnapshot = server == null ? time : server - _serverOffset!;
    version = data['version'];
    items = List.of(data['items']);
    zones = [for (final z in data['zones'] ?? []) Map<String, dynamic>.from(z)];
    error = '';
    _expiry.clear();
    _ages.clear();
    for (final r in items) {
      if (r is! Map || r['expires'] == null) continue;
      final expiry = DateTime.tryParse(r['expires'])?.millisecondsSinceEpoch;
      if (expiry != null && server != null)
        _expiry[r] = expiry - _serverOffset!;
      _ages[r] = r['age'] ?? 0;
    }
    _prune(time);
    notifyListeners();
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}
