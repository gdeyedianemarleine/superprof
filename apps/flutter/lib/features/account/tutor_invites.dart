import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

const _states = {
  'pending': 'À confirmer',
  'accepted': 'Acceptée',
  'cancelled': 'Retirée',
  'declined': 'Refusée',
  'expired': 'Expirée',
};

class TutorInvites extends StatefulWidget {
  const TutorInvites({
    super.key,
    required this.api,
    required this.admin,
    this.edit = false,
  });
  final Api api;
  final bool admin, edit;
  @override
  State<TutorInvites> createState() => _TutorInvitesState();
}

class _TutorInvitesState extends State<TutorInvites> {
  final reference = TextEditingController();
  String get root => widget.admin ? 'admin/tutor-invites' : 'me/tutor-invites';
  late final String session;
  late bool edit;
  bool busy = false;
  int page = 1;
  String? language, problem;
  Data? result;

  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
    edit = widget.edit;
    load();
  }

  @override
  void dispose() {
    reference.dispose();
    super.dispose();
  }

  Future<Data> call(String route, [Data? input]) async {
    if (session != widget.api.sessionId) throw SessionExpired();
    final Data response = await widget.api.call(route, input);
    if (session != widget.api.sessionId) throw SessionExpired();
    return response;
  }

  Future<void> load({int? target, String? path, Data? body}) async {
    if (busy) return;
    setState(() {
      page = target ?? page;
      busy = true;
      problem = null;
      result = null;
    });
    try {
      if (path != null) {
        await call(path, body);
        if (!mounted) return;
        if (path == root) reference.clear();
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Décision enregistrée.')));
      }
      final response = await call('$root?page=$page');
      if (!mounted) return;
      result = response;
      page = response['page'];
      if (!(response['languages'] as List).contains(language)) language = null;
    } catch (e) {
      if (!mounted) return;
      if (e is SessionExpired || widget.api.sessionId != session) {
        Navigator.of(context).pop(true);
        return;
      }
      problem = e is String ? e : 'Vérifiez l’historique avant de réessayer.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<bool> confirm(String title, String text) async {
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            scrollable: true,
            title: Text(title),
            content: Text(text),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Retour'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Confirmer'),
              ),
            ],
          ),
        ) ==
        true;
  }

  Future<void> propose() async {
    final id = reference.text.trim().toUpperCase();
    if (!RegExp(r'^[0-9A-F]{8,32}$').hasMatch(id)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Saisissez les 8 à 32 caractères de la référence du dossier.',
          ),
        ),
      );
      return;
    }
    final accepted = await confirm(
      'Créer la proposition ?',
      'Compte $id · $language. La proposition sera visible dans l’application pendant 7 jours. La personne reste libre de refuser.',
    );
    if (!mounted || !accepted) return;
    await load(
      target: 1,
      path: root,
      body: {
        'kind': edit ? 'edit' : 'join',
        'language': language,
        'reference': id,
      },
    );
  }

  Future<void> respond(Data row, bool accept) async {
    final join = row['kind'] == 'join';
    final title = widget.admin
        ? 'Retirer la proposition ?'
        : accept
        ? 'Accepter la proposition ?'
        : 'Refuser la proposition ?';
    final question = widget.admin
        ? 'La personne ne pourra plus l’accepter.'
        : !accept
        ? 'Votre compte et votre dossier restent inchangés.'
        : '${join ? 'Vous ajoutez le rôle répétiteur à votre compte parent. ' : ''}Un brouillon privé avec la langue « ${row["language"]} » sera créé. Vous devrez le relire et le transmettre pour vérification avant publication.';
    if (!await confirm(title, question) || !mounted) return;
    await load(
      path: '$root/${row["id"]}/${widget.admin ? "cancel" : "reply"}',
      body: {'version': row['version'], if (!widget.admin) 'accept': accept},
    );
  }

  Widget proposal(Data d) => panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text('Candidature'),
              selected: !edit,
              onSelected: (_) => setState(() => edit = false),
            ),
            ChoiceChip(
              label: const Text('Modification'),
              selected: edit,
              onSelected: (_) => setState(() => edit = true),
            ),
          ],
        ),
        gap,
        txt(
          edit
              ? 'Proposer une modification de langue à un répétiteur. À son accord, un brouillon privé est créé.'
              : 'Inviter un parent à devenir répétiteur. L’accès au rôle nécessite son accord. La candidature reste soumise à vérification.',
          14,
        ),
        space,
        txt(
          'Utilisez la référence du dossier administratif d’un compte déjà connecté par SMS. Aucun SMS ne sera envoyé.',
          14,
          muted,
        ),
        gap,
        TextField(
          controller: reference,
          autocorrect: false,
          enableSuggestions: false,
          decoration: const InputDecoration(
            labelText: 'Référence du compte',
            border: OutlineInputBorder(),
          ),
        ),
        space,
        DropdownButtonFormField<String>(
          initialValue: language,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Langue proposée',
            border: OutlineInputBorder(),
          ),
          items: [
            for (final value in d['languages'])
              DropdownMenuItem(value: value as String, child: Text(value)),
          ],
          onChanged: (x) => setState(() => language = x),
        ),
        gap,
        button('Proposer', language == null ? null : propose),
      ],
    ),
    padding: 14,
  );

  Widget card(Data row) {
    final pending = row['state'] == 'pending';
    final join = row['kind'] == 'join';
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          badge(
            _states[row['state']] ?? 'Indisponible',
            bg: pending ? warm : mint,
          ),
          gap,
          bold(join ? 'Devenir répétiteur' : 'Mettre à jour la langue'),
          if (widget.admin) txt('Compte ${row["account"]}'),
          txt('Langue · ${row["language"]}'),
          txt('Échéance · ${dateStr(row["expires"])} GMT', 14, muted),
          if (pending) ...[
            gap,
            if (widget.admin)
              button('Retirer', () => respond(row, false), secondary: true)
            else ...[
              txt(
                join
                    ? 'Le rôle répétiteur sera ajouté à votre compte.'
                    : 'Votre fiche publiée reste inchangée jusqu’à la vérification du nouveau dossier.',
                14,
                muted,
              ),
              gap,
              Wrap(
                spacing: 8,
                children: [
                  button('Accepter', () => respond(row, true)),
                  button('Refuser', () => respond(row, false), secondary: true),
                ],
              ),
            ],
          ] else if (!widget.admin && row['state'] == 'accepted') ...[
            gap,
            txt(
              'Connectez-vous comme répétiteur pour relire et transmettre votre brouillon depuis le dossier enseignant.',
              14,
              green,
            ),
          ],
        ],
      ),
      padding: 14,
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = session == widget.api.sessionId ? result : null;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(child: bold('Invitations répétiteur', 22)),
                IconButton(
                  tooltip: 'Actualiser',
                  onPressed: busy ? null : load,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            if (busy) const LinearProgressIndicator(),
            if (problem != null) ...[
              txt(problem!),
              button('Recharger l’historique', load),
            ],
            if (data != null) ...[
              if (widget.admin) ...[proposal(data), space],
              bold('Historique'),
              gap,
              if ((data['items'] as List).isEmpty)
                txt('Aucune proposition reçue ou envoyée.'),
              for (final row in data['items']) ...[card(row), gap],
              if (data['pages'] > 1)
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    IconButton(
                      tooltip: 'Page précédente',
                      onPressed: page > 1 ? () => load(target: page - 1) : null,
                      icon: const Icon(Icons.chevron_left),
                    ),
                    txt('$page / ${data["pages"]}'),
                    IconButton(
                      tooltip: 'Page suivante',
                      onPressed: page < data['pages']
                          ? () => load(target: page + 1)
                          : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
            ],
          ],
        ),
      ),
    );
  }
}
