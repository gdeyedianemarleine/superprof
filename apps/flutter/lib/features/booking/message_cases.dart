part of '../../main.dart';

extension MessageCasePanel on AppState {
  Future<void> messageCasesPanel() async {
    final expired = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => MessageCases(api: api, role: role),
      ),
    );
    if (expired == true) throw SessionExpired();
  }
}

Future<String?> _messageAction(
  BuildContext context,
  Api api,
  Data item,
  String kind,
) {
  final id = item['id'];
  final decision = kind == 'hide' || kind == 'restore';
  return showModalBottomSheet<String>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    constraints: const BoxConstraints(maxWidth: 540),
    builder: (_) => _ModerationForm(
      kind: kind == 'appeal' ? kind : 'message-$kind',
      submit: (reason) async {
        await api.call(decision ? 'admin/messages/$id' : 'messages/$id/$kind', {
          'version': item['version'],
          if (decision) ...{
            'hide': kind == 'hide',
            'decision': reason,
          } else
            'reason': reason,
        });
      },
    ),
  );
}

class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.message,
    required this.block,
    required this.report,
  });
  final Data message;
  final VoidCallback block, report;
  @override
  Widget build(BuildContext context) {
    final mine = message['mine'] == true;
    final moderation = message['moderation'];
    final hidden =
        message['hidden'] == true ||
        (moderation != null && moderation['state'] != 'Rétabli');
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          txt(hidden ? 'Message masqué' : message['text']),
          if (moderation != null) ...[
            gap,
            badge(moderation['state']),
            if (mine && moderation['state'] == 'Masqué')
              txt(
                'Vous pouvez demander un réexamen dans Compte, rubrique Mes messages signalés.',
                14,
                muted,
              ),
          ],
          gap,
          txt(
            "${mine ? 'Moi' : 'Contact'} · ${message['read'] != null ? 'Lu' : 'Envoyé'}",
            13,
            muted,
          ),
          if (!mine) ...[
            if (!hidden && moderation == null && message['version'] != null)
              TextButton.icon(
                onPressed: report,
                icon: const Icon(Icons.flag_outlined),
                label: const Text('Signaler ce message'),
              ),
            TextButton.icon(
              onPressed: block,
              icon: const Icon(Icons.shield_outlined),
              label: const Text('Bloquer et signaler'),
            ),
          ],
        ],
      ),
      color: mine ? mint : paper,
    );
  }
}

class MessageCases extends StatefulWidget {
  const MessageCases({super.key, required this.api, required this.role});
  final Api api;
  final String role;
  @override
  State<MessageCases> createState() => _MessageCasesState();
}

class _MessageCasesState extends State<MessageCases> {
  bool get support => widget.role == 'support';
  bool loading = true;
  List<Data> rows = [];
  String? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
      rows = [];
    });
    try {
      final response =
          await widget.api.call(support ? 'admin/messages' : 'messages/cases')
              as List;
      rows = response.cast<Data>().toList();
      rows.sort((a, b) => priority(a).compareTo(priority(b)));
    } on SessionExpired {
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      error = e.toString();
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  int priority(Data item) =>
      (support
          ? ['Signalé', 'Réexamen'].contains(item['state'])
          : item['state'] == 'Masqué')
      ? 0
      : 1;
  Future<void> act(Data row, String kind) async {
    final result = await _messageAction(context, widget.api, row, kind);
    if (!mounted) return;
    if (result == 'expired') Navigator.pop(context, true);
    if (result == 'success') {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            support
                ? 'Décision enregistrée.'
                : 'Demande de réexamen transmise.',
          ),
        ),
      );
      await load();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Messages'),
      actions: [
        IconButton(
          tooltip: 'Actualiser',
          onPressed: loading ? null : load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: rows.length + 1,
            separatorBuilder: (_, _) => space,
            itemBuilder: (ctx, i) {
              if (i > 0) return card(rows[i - 1]);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  bold(
                    support
                        ? 'Modération des messages'
                        : 'Mes messages signalés',
                    24,
                  ),
                  gap,
                  txt(
                    support
                        ? 'Seuls les dossiers qui vous sont attribués sont visibles. Motivez votre décision pour l’auteur.'
                        : 'Retrouvez les décisions concernant vos messages. Un réexamen reste possible après un blocage, sans reprendre contact.',
                    14,
                    muted,
                  ),
                  space,
                  if (loading)
                    const LinearProgressIndicator()
                  else if (error != null) ...[
                    txt(error!),
                    gap,
                    button('Réessayer', load),
                  ] else if (rows.isEmpty)
                    txt(
                      support
                          ? 'Aucun dossier à examiner.'
                          : 'Aucun de vos messages n’a été signalé.',
                    ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
  Widget card(Data row) => panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(alignment: Alignment.centerLeft, child: badge(row['state'])),
        gap,
        SelectableText("Dossier ${row['id']}"),
        for (final field in {
          if (support) ...{
            'text': 'Message signalé',
            'reason': 'Motif du signalement',
            'appeal': 'Demande de réexamen',
          },
          'decision': 'Décision de l’assistance',
        }.entries)
          if ((row[field.key] ?? '').isNotEmpty) ...[
            space,
            bold(field.value),
            gap,
            txt(row[field.key]),
          ],
        if (priority(row) == 0) ...[
          space,
          if (support) ...[
            button('Maintenir le message masqué', () => act(row, 'hide')),
            gap,
            button(
              'Rétablir le message',
              () => act(row, 'restore'),
              secondary: true,
            ),
          ] else
            button(
              'Demander un réexamen',
              () => act(row, 'appeal'),
              secondary: true,
            ),
        ],
      ],
    ),
  );
}
