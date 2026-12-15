part of 'operations.dart';

String _iso(DateTime value) => value.toIso8601String().substring(0, 10);
String _day(String iso) => iso.substring(0, 10).split('-').reversed.join('/');

const _states = {
  'due': 'Reste à régler',
  'declared': 'Déclaré par la famille',
  'confirmed': 'Reçu selon l’enseignant',
  'jeko': 'Confirmé par Jèko',
  'allowance': 'Couvert par abonnement · valeur des cours',
  'pending': 'Jèko en cours',
  'disputed': 'En litige ou suspendu',
  'review': 'À rapprocher',
};

extension _Dashboard on _OperationsPanelState {
  Future<void> pickRange() async {
    final now = DateTime.now().toUtc();
    final picked = await showDateRangePicker(
      context: context,
      initialDateRange: range,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year, now.month, now.day),
      helpText: 'Période à Abidjan',
      saveText: 'Appliquer',
      cancelText: 'Annuler',
      confirmText: 'Valider',
      fieldStartLabelText: 'Début',
      fieldEndLabelText: 'Fin',
    );
    if (!mounted || picked == null) return;
    if (picked.duration.inDays >= 366) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Choisissez une période de 366 jours au maximum.'),
        ),
      );
      return;
    }
    range = picked;
    page = 1;
    await refresh();
  }

  Widget periodFilters() => Wrap(
    spacing: 8,
    runSpacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      button(
        range == null
            ? '30 derniers jours'
            : '${_day(_iso(range!.start))} – ${_day(_iso(range!.end))}',
        working ? null : pickRange,
        icon: Icons.date_range_outlined,
        secondary: true,
      ),
      if (range != null)
        TextButton(
          onPressed: working
              ? null
              : () {
                  range = null;
                  page = 1;
                  refresh();
                },
          child: const Text('30 derniers jours'),
        ),
    ],
  );

  Widget pages(Data data) => Wrap(
    spacing: 10,
    runSpacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      button(
        'Précédent',
        page <= 1
            ? null
            : () {
                page--;
                refresh();
              },
        secondary: true,
      ),
      txt("Page ${data['page']} sur ${data['pages']}", 14),
      button(
        'Suivant',
        page >= data['pages']
            ? null
            : () {
                page++;
                refresh();
              },
        secondary: true,
      ),
    ],
  );

  Widget metrics(Data data, Map<String, String> items) => LayoutBuilder(
    builder: (context, box) {
      final minWidth = MediaQuery.textScalerOf(context).scale(135);
      final columns = ((box.maxWidth + 10) / (minWidth + 10)).floor().clamp(
        1,
        4,
      );
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final entry in items.entries)
            SizedBox(
              width: (box.maxWidth - 10 * (columns - 1)) / columns,
              child: panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    bold("${data[entry.key] ?? '—'}", 25, green),
                    gap,
                    txt(entry.value, 14),
                  ],
                ),
                padding: 14,
              ),
            ),
        ],
      );
    },
  );

  List<Widget> overview(Data data) {
    final stats = data['overview'] as Data;
    const labels = {
      'worker':
          'Aucune purge confirmée depuis deux minutes. Vérifiez le planificateur et le traitement des tâches.',
      'stream':
          'Interruption du flux de recherche détectée ces cinq dernières minutes.',
      'cache': 'Suivi des services indisponible. Vérifiez le cache.',
      'bookings': 'Des demandes arrivées à échéance restent ouvertes.',
      'reminders': 'Des rappels ont plus de deux minutes de retard.',
      'inbox':
          'Des alertes internes sont en retard ou en échec. Vérifiez le service de notifications dans État de la plateforme.',
      'expiry':
          'Des présences ou recherches expirées attendent leur suppression.',
    };
    final alerts = data['alerts'] as List? ?? const [];
    return [
      if (alerts.isNotEmpty) ...[
        Semantics(
          liveRegion: true,
          child: panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                bold('Alertes techniques', 18),
                for (final key in alerts) ...[
                  gap,
                  txt(
                    labels[key] ?? 'Un incident nécessite une vérification.',
                    14,
                  ),
                ],
              ],
            ),
            color: warm,
          ),
        ),
        space,
      ],
      bold('Activité des séances', 21),
      gap,
      txt(
        "Du ${_day(data['start'])} au ${_day(data['end'])} · heure d’Abidjan",
        14,
        muted,
      ),
      space,
      metrics(stats, const {
        'requests': 'Demandes',
        'completed': 'Terminées',
        'cancelled': 'Annulées',
        'expired': 'Expirées',
      }),
      gap,
      txt(
        'Les séances terminées sont comptées à leur date de fin. Les autres chiffres suivent la date de création de la demande.',
        13,
        muted,
      ),
      gap,
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          button(
            'Voir les règlements',
            () => navigate(_Section.finance),
            icon: Icons.arrow_forward,
          ),
          button(
            'Calendrier des cours',
            () => navigate(_Section.reservations),
            secondary: true,
            icon: Icons.calendar_month_outlined,
          ),
          button(
            'Analyser et exporter',
            () => navigate(_Section.insights),
            secondary: true,
            icon: Icons.query_stats_rounded,
          ),
        ],
      ),
      space,
      bold('Dossiers en cours', 20),
      gap,
      txt('Situation actuelle, toutes dates confondues', 14, muted),
      gap,
      metrics(stats, const {
        'open_tickets': 'Tickets ouverts',
        'unassigned': 'Sans attribution',
        'privacy': 'Confidentialité',
        'applications': 'Candidatures',
        'moderation': 'Modération',
      }),
      space,
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          button(
            'Candidatures à vérifier',
            () => openAccounts('applications'),
            secondary: true,
            icon: Icons.fact_check_outlined,
          ),
          button(
            'Gérer l’équipe',
            () => navigate(_Section.team),
            secondary: true,
            icon: Icons.group_outlined,
          ),
        ],
      ),
      space,
      bold('Comptes actifs', 20),
      gap,
      metrics(stats, const {
        'parents': 'Parents',
        'teachers': 'Enseignants',
        'approved': 'Enseignants validés',
      }),
      space,
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          button(
            'Enseignants validés actifs',
            () => openAccounts('approved'),
            secondary: true,
          ),
          button(
            'Gérer les accès',
            () => navigate(_Section.users),
            secondary: true,
          ),
          button(
            rows.isEmpty
                ? 'Voir le catalogue'
                : "${rows.where((e) => e['active'] == true).length} matières actives",
            () => navigate(_Section.subjects),
            secondary: true,
          ),
        ],
      ),
    ];
  }

  List<Widget> finance(Data data) {
    final totals = data['totals'] as Data;
    final days =
        DateTime.parse(
          data['end'],
        ).difference(DateTime.parse(data['start'])).inDays +
        1;
    return [
      FinanceSummary(data: data),
      gap,
      bold('Règlements des séances terminées', 21),
      gap,
      txt(
        "Du ${_day(data['start'])} au ${_day(data['end'])} · fin de séance à Abidjan · F CFA",
        14,
        muted,
      ),
      gap,
      txt(
        'Chaque séance figure dans une seule catégorie. Les déclarations des familles et des enseignants ne prouvent pas un encaissement bancaire. Le brut ne tient pas compte des remboursements et des reversements.',
        14,
        muted,
      ),
      gap,
      Align(
        alignment: Alignment.centerLeft,
        child: button(
          'Remboursements en attente',
          () async {
            try {
              await openRefunds(context, widget.api);
            } on SessionExpired {
              if (mounted) widget.onExpired?.call();
            }
          },
          secondary: true,
          icon: Icons.assignment_return_outlined,
        ),
      ),
      gap,
      if (days > 31)
        txt(
          'Pour rapprocher un relevé Jèko, choisissez une période de 31 jours maximum.',
          14,
          muted,
        )
      else
        Align(
          alignment: Alignment.centerLeft,
          child: button(
            'Rapprocher un relevé',
            () async {
              final expired = await showModalBottomSheet<bool>(
                context: context,
                useSafeArea: true,
                isScrollControlled: true,
                constraints: const BoxConstraints(maxWidth: 650),
                builder: (_) => ReconciliationPanel(
                  api: widget.api,
                  start: data['start'],
                  end: data['end'],
                  fixture: data['fixture'] == true,
                ),
              );
              if (mounted && expired == true) widget.onExpired?.call();
            },
            secondary: true,
            icon: Icons.compare_arrows,
          ),
        ),
      space,
      panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final item in _states.entries)
              if (totals.containsKey(item.key)) ...[
                if (item.key != _states.keys.first) const Divider(height: 24),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 12,
                  runSpacing: 6,
                  children: [
                    txt("${item.value} (${totals[item.key]['count']})"),
                    bold(money(totals[item.key]['amount']), 17, green),
                  ],
                ),
              ],
          ],
        ),
        padding: 16,
      ),
      space,
      bold(
        "Détail · ${data['count']} séance${data['count'] == 1 ? '' : 's'}",
        19,
      ),
      gap,
      selector('Filtrer le détail', financialStatus, _states, (value) {
        financialStatus = value;
        page = 1;
      }),
      space,
      if (data['items'].isEmpty) txt('Aucune séance pour ces critères.'),
      for (final row in data['items']) ...[
        panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 10,
                runSpacing: 6,
                children: [
                  bold(money(row['amount']), 17),
                  badge(_states[row['status']] ?? 'À vérifier'),
                ],
              ),
              gap,
              SelectableText("${_day(row['date'])} · Réf. ${row['ref']}"),
            ],
          ),
          padding: 16,
        ),
        gap,
      ],
      if (data['pages'] > 1) pages(data),
    ];
  }
}
