import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:minprof/features/account/inbox.dart';
import 'package:minprof/network.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class InboxApi extends Api {
  List<Data> events = [];
  Completer<List<Data>>? blocked;
  @override
  WebSocketChannel subscribe(String id) => throw StateError("offline");
  @override
  Future<dynamic> call(String route, [Data? body, String? method]) async {
    if (blocked != null) return blocked!.future;
    return events;
  }
}

void main() {
  testWidgets('Repli HTTP, dédoublonnage et lecture en session', (
    tester,
  ) async {
    final api = InboxApi()
      ..events = [
        {'id': 'a'},
        {'id': 'a'},
      ];
    final inbox = Inbox(api)..start('parent');
    await tester.pump();
    expect(inbox.offline, isTrue);
    expect(inbox.unread, 1);
    inbox.markRead();
    api.events.add({'id': 'b'});
    await tester.pump(const Duration(seconds: 15));
    await tester.pump();
    expect(inbox.rows, hasLength(2));
    expect(inbox.unread, 1);
    inbox.dispose();
  });
  testWidgets('Une réponse tardive ne fuit pas entre comptes', (tester) async {
    final slow = Completer<List<Data>>();
    final api = InboxApi()..blocked = slow;
    final inbox = Inbox(api)..start('parent');
    api.blocked = null;
    inbox.start('teacher');
    slow.complete([
      {'id': 'private'},
    ]);
    await tester.pump();
    expect(inbox.rows, isEmpty);
    inbox.dispose();
  });
}
