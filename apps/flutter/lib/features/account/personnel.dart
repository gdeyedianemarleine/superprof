part of 'operations.dart';

extension _Personnel on _OperationsPanelState {
  void openAccounts(String scope) {
    role = 'teacher';
    status = 'active';
    accountScope = scope;
    query = '';
    prefix.clear();
    navigate(_Section.users);
  }

  Widget teamFilters() => panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bold('Équipe et permissions', 20),
        gap,
        txt(
          'Les droits internes sont réservés aux comptes du personnel. Une modification met fin aux sessions en cours.',
          14,
          muted,
        ),
        space,
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final entry in const {
              'support': 'Assistance',
              'verifier': 'Vérification',
            }.entries)
              ChoiceChip(
                label: Text(entry.value),
                selected: teamRole == entry.key,
                onSelected: working
                    ? null
                    : (chosen) {
                        teamRole = chosen ? entry.key : null;
                        dual = false;
                        page = 1;
                        refresh();
                      },
              ),
            ChoiceChip(
              label: const Text('Deux rôles'),
              selected: dual,
              onSelected: working
                  ? null
                  : (v) {
                      dual = v;
                      teamRole = null;
                      page = 1;
                      refresh();
                    },
            ),
          ],
        ),
        gap,
        if (teamRole != 'verifier')
          txt(
            'Assistance · Traiter les tickets, signalements et demandes de confidentialité.',
            14,
          ),
        if (teamRole != 'support')
          txt(
            'Vérification · Contrôler les candidatures et les justificatifs des enseignants.',
            14,
          ),
        space,
        selector('État du compte', teamStatus, _accountStates, (v) {
          teamStatus = v;
          page = 1;
        }),
        gap,
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: working
                ? null
                : () {
                    agent = day = operation = null;
                    navigate(_Section.journal);
                  },
            icon: const Icon(Icons.manage_search),
            label: const Text('Consulter le journal des interventions'),
          ),
        ),
      ],
    ),
    padding: 16,
  );

  Future<void> history(Data account) async {
    final session = widget.api.sessionId;
    final events = widget.api.call("admin/accounts/${account['id']}/history");
    bool expired = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: bold(_accountLabel(account), 20),
        content: SizedBox(
          width: 480,
          child: FutureBuilder<dynamic>(
            future: events,
            builder: (_, result) {
              if (result.connectionState != ConnectionState.done) {
                return const LinearProgressIndicator();
              }
              expired = result.error is SessionExpired;
              if (expired || session != widget.api.sessionId) {
                return txt('Session terminée. Reconnectez-vous.');
              }
              if (result.hasError || result.data is! List) {
                return txt('Historique inaccessible. Fermez puis réessayez.');
              }
              final entries = result.data as List;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  txt(
                    'Les 20 dernières modifications des accès · heure d’Abidjan',
                    14,
                    muted,
                  ),
                  space,
                  if (entries.isEmpty) txt('Aucune modification enregistrée.'),
                  for (final row in entries) ...[eventCard(row), gap],
                ],
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Fermer'),
          ),
        ],
      ),
    );
    if (mounted && expired && session == widget.api.sessionId)
      widget.onExpired?.call();
  }

  List<Widget> catalogue() {
    if (rows.isEmpty) return [txt('Aucune matière dans le catalogue.')];
    final matches = rows
        .where(
          (s) =>
              (subjectActive == null || s['active'] == subjectActive) &&
              s['title'].toString().toLowerCase().contains(
                subjectQuery.trim().toLowerCase(),
              ),
        )
        .toList();
    return [
      TextFormField(
        initialValue: subjectQuery,
        decoration: const InputDecoration(
          labelText: 'Rechercher une matière',
          prefixIcon: Icon(Icons.search),
        ),
        onChanged: (v) => filterSubjects(v, subjectActive),
      ),
      gap,
      Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          for (final entry in const <bool?, String>{
            null: 'Toutes',
            true: 'Actives',
            false: 'Inactives',
          }.entries)
            ChoiceChip(
              selected: entry.key == subjectActive,
              label: Text(entry.value),
              onSelected: (_) => filterSubjects(subjectQuery, entry.key),
            ),
        ],
      ),
      gap,
      txt('${matches.length} sur ${rows.length} matières', 14, muted),
      space,
      if (matches.isEmpty) txt('Aucune matière pour ces critères.'),
      for (final item in matches) ...[subjectCard(item), gap],
    ];
  }
}
