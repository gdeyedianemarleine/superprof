part of 'operations.dart';

const _roles = {
  'parent': 'Parent',
  'teacher': 'Enseignant',
  'support': 'Assistance',
  'verifier': 'Vérification',
};
const _accountStates = {'active': 'Actif', 'suspended': 'Suspendu'};
const _staffRoles = ['support', 'verifier'];

extension _Access on _OperationsPanelState {
  void search() {
    final value = prefix.text.trim().toLowerCase();
    if (value.isNotEmpty &&
        !RegExp(
          r'^(?:[a-f0-9]{4,32}|[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12})$',
        ).hasMatch(value)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Saisissez au moins 4 caractères de l’identifiant, avec les chiffres et les lettres de a à f.',
          ),
        ),
      );
      return;
    }
    query = value;
    page = 1;
    refresh();
  }

  Widget userFilters() => panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bold('Comptes et droits d’accès', 19),
        gap,
        txt(
          'Les comptes administrateurs sont exclus. Recherchez avec les premiers caractères de l’identifiant du compte.',
          14,
          muted,
        ),
        space,
        TextField(
          controller: prefix,
          enabled: !working,
          maxLength: 36,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => search(),
          decoration: InputDecoration(
            labelText: 'Identifiant',
            counterText: '',
            suffixIcon: IconButton(
              tooltip: 'Rechercher',
              onPressed: working ? null : search,
              icon: const Icon(Icons.search),
            ),
          ),
        ),
        gap,
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final columns =
                width >= MediaQuery.textScalerOf(context).scale(760);
            final filters = [
              selector('Rôle', role, _roles, (v) {
                accountScope = null;
                role = v;
                page = 1;
              }),
              selector(
                'Validation des enseignants',
                accountScope,
                const {
                  'approved': 'Profils validés',
                  'applications': 'Candidatures à vérifier',
                },
                (v) {
                  accountScope = v;
                  if (v != null) role = 'teacher';
                  page = 1;
                },
              ),
              selector('Statut', status, _accountStates, (v) {
                status = v;
                page = 1;
              }),
            ];
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final filter in filters)
                  SizedBox(
                    width: columns ? (width - 24) / 3 : width,
                    child: filter,
                  ),
              ],
            );
          },
        ),
        gap,
        Wrap(
          spacing: 10,
          runSpacing: 6,
          children: [
            button('Rechercher', working ? null : search),
            TextButton(
              onPressed: working
                  ? null
                  : () {
                      accountScope = role = status = null;
                      prefix.clear();
                      search();
                    },
              child: const Text('Réinitialiser'),
            ),
          ],
        ),
        if (query.isNotEmpty) txt('Identifiant filtré · $query', 14, muted),
      ],
    ),
    padding: 16,
  );

  List<Widget> userList(Data data) => [
    bold("${data['total']} compte${data['total'] == 1 ? '' : 's'}", 19),
    gap,
    if (data['items'].isEmpty) txt('Aucun compte pour ces critères.'),
    for (final account in data['items']) ...[accountCard(account), space],
    if (data['pages'] > 1) pages(data),
  ];

  Widget accountCard(Data item) {
    final active = item['active'] == true;
    final roles = item['roles'] as List;
    final staff =
        roles.isNotEmpty && roles.every((e) => _staffRoles.contains(e));
    Widget command(String title, String action, [String? value]) => button(
      title,
      () => changeAccount(item, title, action, value),
      secondary: true,
    );
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              bold(_accountLabel(item), 17),
              badge(
                active ? 'Actif' : 'Suspendu',
                bg: active ? mint : warm,
                fg: active ? green : ink,
              ),
            ],
          ),
          gap,
          txt(roles.map((r) => _roles[r] ?? 'Autre rôle').join(' · ')),
          if (roles.contains('teacher'))
            txt(
              item['approved'] == true
                  ? 'Enseignant validé'
                  : 'Enseignant non validé',
              14,
              muted,
            ),
          txt("Sessions actives · ${item['sessions']}", 14, muted),
          space,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              button(
                'Historique des accès',
                () => history(item),
                secondary: true,
                icon: Icons.history,
              ),
              if (active)
                command('Suspendre', 'suspend')
              else
                command('Réactiver', 'reactivate'),
              if (item['sessions'] > 0)
                button(
                  'Sessions en cours',
                  () => chooseSession(item),
                  secondary: true,
                  icon: Icons.devices,
                ),
              if (item['sessions'] > 0)
                command('Révoquer les sessions', 'revoke'),
              if (staff && active)
                button(
                  'Gérer les permissions',
                  working ? null : () => editPermissions(item),
                  icon: Icons.tune,
                  secondary: true,
                ),
              if (staff)
                for (final r in _staffRoles)
                  if (!roles.contains(r) && active)
                    command("Ajouter le rôle ${_roles[r]}", 'grant', r)
                  else if (roles.contains(r) && roles.length > 1)
                    command("Retirer le rôle ${_roles[r]}", 'remove', r),
            ],
          ),
        ],
      ),
      padding: 16,
    );
  }

  Future<void> chooseSession(Data item) async {
    final current = widget.api.sessionId;
    final request = widget.api.call("admin/accounts/${item['id']}/sessions");
    final selected = await showDialog<Data>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Sessions en cours · ${_accountLabel(item)}'),
        scrollable: true,
        content: SizedBox(
          width: 460,
          child: FutureBuilder<dynamic>(
            future: request,
            builder: (_, snapshot) {
              if (snapshot.hasError) {
                if (snapshot.error is SessionExpired) {
                  return TextButton(
                    onPressed: () => Navigator.pop(ctx, {'expired': true}),
                    child: const Text('Session expirée. Se reconnecter'),
                  );
                }
                return txt(
                  'Impossible de charger les sessions. Fermez puis réessayez.',
                );
              }
              if (!snapshot.hasData) return const LinearProgressIndicator();
              final Data data = snapshot.data;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (data['items'].isEmpty) txt('Aucune session en cours.'),
                  if (data['more'] == true)
                    txt('Les 50 sessions les plus récentes sont affichées.'),
                  for (final Data row in data['items']) ...[
                    bold(_roles[row['role']] ?? 'Autre rôle'),
                    txt("Début le ${dateStr(row['created'])} GMT", 14),
                    txt("Fin le ${dateStr(row['expires'])} GMT", 14, muted),
                    TextButton.icon(
                      onPressed: () => Navigator.pop(ctx, row),
                      icon: const Icon(Icons.logout),
                      label: const Text('Fermer cette session'),
                    ),
                    const Divider(),
                  ],
                ],
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Retour'),
          ),
        ],
      ),
    );
    if (!mounted || current != widget.api.sessionId || selected == null) return;
    if (selected['expired'] == true) {
      widget.onExpired?.call();
      return;
    }
    await changeAccount(
      item,
      "Fermer la session du ${dateStr(selected['created'])} GMT",
      'revoke_one',
      selected['reference'],
    );
  }

  Future<void> changeAccount(
    Data item,
    String title,
    String action,
    String? value,
  ) async {
    final session = widget.api.sessionId;
    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AccessDialog(
        title: title,
        account: _accountLabel(item),
        action: action,
        submit: (reason) async {
          if (!mounted || session != widget.api.sessionId)
            throw SessionExpired();
          await widget.api.call("admin/accounts/${item['id']}/actions", {
            'version': item['version'],
            'action': action,
            if (action == 'revoke_one')
              'session': value
            else if (value != null)
              'role': value,
            'reason': reason,
          });
        },
      ),
    );
    if (!mounted || session != widget.api.sessionId) return;
    if (result == 'expired') {
      widget.onExpired?.call();
      return;
    }
    if (result == 'saved') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Modification enregistrée.')),
      );
      if (page > 1 && snapshot?['items'].length == 1) page--;
      await refresh();
    }
  }
}

String _accountLabel(Data account) {
  final id = account['id'].toString();
  return "Compte #${id.substring(0, id.length.clamp(0, 8))}";
}

class _AccessDialog extends StatefulWidget {
  const _AccessDialog({
    required this.account,
    required this.title,
    required this.action,
    required this.submit,
    this.summary,
  });
  final String account, title, action;
  final Widget? summary;
  final Future<void> Function(String reason) submit;
  @override
  State<_AccessDialog> createState() => _AccessDialogState();
}

class _AccessDialogState extends State<_AccessDialog> {
  final form = GlobalKey<FormState>();
  bool sending = false;
  String reason = '';
  String? error;

  Future<void> save() async {
    if (sending || !form.currentState!.validate()) return;
    setState(() {
      sending = true;
      error = null;
    });
    try {
      await widget.submit(reason.trim());
      if (mounted) Navigator.pop(context, 'saved');
    } on SessionExpired {
      if (mounted) Navigator.pop(context, 'expired');
    } catch (e) {
      if (mounted)
        setState(() {
          sending = false;
          error = e is String
              ? e
              : 'Modification non confirmée. Actualisez les comptes avant de réessayer.';
        });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !sending,
    child: AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.all(14),
      title: bold(widget.title, 19),
      content: Form(
        key: form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            bold(widget.account, 16, green),
            gap,
            if (widget.summary != null) ...[widget.summary!, space],
            if (widget.action == 'suspend')
              txt(
                'Le compte ne pourra plus se connecter. Les demandes en attente seront annulées. L’assistance examinera les engagements en cours.',
              ),
            if (widget.action == 'reactivate')
              txt(
                'Le compte pourra se reconnecter avec ses rôles actuels. Les réservations annulées ne seront pas rétablies.',
              ),
            txt(
              widget.action == 'revoke_one'
                  ? 'Seule cette session sera fermée. Les autres resteront actives. Cette opération sera enregistrée.'
                  : 'Toutes les sessions de ce compte seront révoquées. Cette opération sera enregistrée.',
            ),
            space,
            txt(
              'Indiquez le motif en 10 caractères minimum, sans données personnelles.',
              14,
              muted,
            ),
            gap,
            TextFormField(
              enabled: !sending,
              minLines: 2,
              maxLines: 4,
              maxLength: 300,
              decoration: const InputDecoration(
                labelText: 'Motif',
                errorMaxLines: 3,
              ),
              onChanged: (v) => reason = v,
              validator: (v) =>
                  (v ?? '').trim().length < 10 ? 'Précisez le motif.' : null,
            ),
            if (error != null)
              Semantics(
                liveRegion: true,
                child: txt(error!, 14, Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: sending ? null : () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        button(sending ? 'Envoi…' : 'Confirmer', sending ? null : save),
      ],
    ),
  );
}
