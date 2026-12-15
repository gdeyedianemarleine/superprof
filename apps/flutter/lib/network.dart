import 'dart:async';
import 'dart:math';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

typedef Data = Map<String, dynamic>;
String key() => List.generate(
  20,
  (_) => Random.secure().nextInt(256).toRadixString(16),
).join();

void requireSms(dynamic response) {
  if (response is! Map ||
      response['delivery'] != 'sms' ||
      const ['localCode', 'oldCode', 'newCode'].any(response.containsKey)) {
    throw 'Vérification SMS indisponible. Réessayez plus tard.';
  }
}

class SessionExpired implements Exception {
  @override
  String toString() => 'Reconnectez-vous.';
}

class Api {
  String sessionId = '';
  void clearIdentity() {
    pending.clear();
    sessionId = '';
    token = '';
  }

  final origin = kIsWeb ? Uri.base.origin : const String.fromEnvironment('API');
  String token = '';
  final pending = <String, String>{};
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (!kIsWeb &&
        (!origin.startsWith('https://') ||
            Uri.tryParse(origin)?.host.isNotEmpty != true ||
            Uri.parse(origin).host.endsWith('.invalid'))) {
      throw 'Le serveur de cette version mobile n’est pas configuré.';
    }
    final request = http.Request(
      method ?? (body == null ? 'GET' : 'POST'),
      Uri.parse('$origin/api/v1/$route'),
    );
    final intent = route.startsWith('bookings') && body != null
        ? jsonEncode([route, body])
        : null;
    request.headers.addAll({
      'X-Minprof': '1',
      if (sessionId.isNotEmpty &&
          !['auth/challenges', 'auth/verify'].contains(route))
        'X-Minprof-Session': sessionId,
      'Content-Type': 'application/json',
      'Idempotency-Key': intent == null
          ? key()
          : pending.putIfAbsent(intent, key),
      if (!kIsWeb) 'X-Mobile': '1',
      if (token.isNotEmpty) 'Authorization': 'Bearer $token',
    });
    if (body != null) request.bodyBytes = utf8.encode(jsonEncode(body));
    final requestSession = sessionId;
    final raw = await http.Response.fromStream(
      await request.send().timeout(const Duration(seconds: 12)),
    );
    if (requestSession != sessionId) throw 'La session a changé.';
    if (raw.statusCode == 401) throw SessionExpired();
    if (raw.statusCode >= 500) throw 'Service indisponible. Réessayez.';
    final value = jsonDecode(utf8.decode(raw.bodyBytes));
    if (intent != null) pending.remove(intent);
    if (route.startsWith("auth/")) pending.clear();
    if (raw.statusCode >= 400)
      throw value['message'] ?? value['error'] ?? 'Vérifiez votre saisie.';
    if (const ['auth/verify', 'auth/role'].contains(route) &&
        value is Map &&
        value['token'] != null)
      token = value['token'];
    if (route == 'me') sessionId = value['session_id'] ?? '';
    if (route == 'auth/role' || route == 'auth/verify') sessionId = '';
    if (route == 'auth/logout') clearIdentity();
    return value;
  }

  WebSocketChannel subscribe(String id) {
    final c = WebSocketChannel.connect(
      Uri.parse('${origin.replaceFirst("http", "ws")}/events'),
    );
    c.sink.add(jsonEncode({'id': id, 'token': token}));
    return c;
  }
}
