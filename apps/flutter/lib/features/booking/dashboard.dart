part of '../../main.dart';

extension DashboardView on AppState {
  Widget dashboard() => _Dashboard(
    key: ValueKey((generation, role)),
    parent: parent,
    bookings: bookings.whereType<Data>().toList(),
    navigate: (index) => run(() => visit(index)),
    showRevenue: () => run(showRevenue),
    packages: packages,
    english: english,
    possible: possible,
    perform: (b, action) => run(() => act(b, action)),
  );
}

class _Dashboard extends StatefulWidget {
  const _Dashboard({
    required super.key,
    required this.parent,
    required this.bookings,
    required this.navigate,
    required this.possible,
    required this.perform,
    required this.showRevenue,
    required this.packages,
    required this.english,
  });
  final bool parent;
  final VoidCallback showRevenue, packages;
  final bool english;
  final List<Data> bookings;
  final ValueChanged<int> navigate;
  final List<String> Function(Data) possible;
  final void Function(Data, String) perform;
  @override
  State<_Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<_Dashboard> {
  final filters = <String, String>{};

  String value(Data b, String key) => key == 'month'
      ? DateTime.parse(b['start']).toUtc().toIso8601String().substring(0, 7)
      : b[key]?.toString() ?? '';
  String label(Data b, String key) {
    if (key == 'child')
      return [b['nickname'], b['grade']].whereType<String>().join(' · ');
    if (key == 'month') {
      final d = DateTime.parse(b['start']).toUtc();
      return '${_LessonHistoryState.months[d.month - 1]} ${d.year}';
    }
    return value(b, key);
  }

  Widget filter(String key, String all) {
    final entries = <String, String>{
      for (final b in widget.bookings)
        if (value(b, key).isNotEmpty) value(b, key): label(b, key),
    };
    final keys = entries.keys.toList()
      ..sort(
        (a, b) => key == 'month'
            ? b.compareTo(a)
            : entries[a]!.compareTo(entries[b]!),
      );
    return PopupMenuButton<String>(
      tooltip: all,
      initialValue: filters[key] ?? '',
      onSelected: (selected) => setState(() {
        if (selected.isEmpty) {
          filters.remove(key);
        } else {
          filters[key] = selected;
        }
      }),
      itemBuilder: (_) => [
        PopupMenuItem(value: '', child: Text(all)),
        for (final id in keys)
          PopupMenuItem(value: id, child: Text(entries[id]!)),
      ],
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Center(
          widthFactor: 1,
          child: badge(
            entries[filters[key]] ?? all,
            bg: filters[key] == null ? Colors.white : mint,
            icon: Icons.expand_more,
          ),
        ),
      ),
    );
  }

  bool visible(Data b) => b['blocked'] != true && b['state'] != 'En revue';
  bool due(Data b) {
    final date = DateTime.tryParse(b['followup_at'] ?? '');
    return widget.parent &&
        visible(b) &&
        b['state'] == 'Terminée' &&
        (b['exercise'] ?? '') != '' &&
        (b['result'] ?? '') == '' &&
        date != null &&
        !DateTime.now().isBefore(date);
  }

  String? task(Data b) {
    if (!visible(b)) return null;
    final options = widget.possible(b);
    for (final action in [
      'absence_reply',
      'accept',
      'report',
      'finish',
      'received',
    ]) {
      if (options.contains(action)) return action;
    }
    if (due(b)) return 'followup';
    return null;
  }

  Widget nextSteps(List<Data> rows) {
    final active = rows
        .where(
          (b) =>
              visible(b) &&
              [
                'Confirmée',
                'En route',
                'Sur place',
                'En cours',
              ].contains(b['state']),
        )
        .toList();
    final tasks = [
      for (final b in rows)
        if (task(b) case final String action) (b, action),
    ];
    const priority = [
      'absence_reply',
      'accept',
      'report',
      'finish',
      'received',
      'followup',
    ];
    tasks.sort((a, b) {
      final order = priority.indexOf(a.$2).compareTo(priority.indexOf(b.$2));
      if (order != 0) return order;
      return DateTime.parse(
        a.$1['deadline'] ?? a.$1['start'],
      ).compareTo(DateTime.parse(b.$1['deadline'] ?? b.$1['start']));
    });
    final next = active.firstOrNull;
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 10,
            runSpacing: 8,
            children: [
              bold('À suivre', 21),
              badge(
                '${active.length} séance${active.length == 1 ? '' : 's'} active${active.length == 1 ? '' : 's'}',
                icon: Icons.event_available_outlined,
              ),
            ],
          ),
          space,
          if (next != null) ...[
            bold("${next['subject']} · ${next['state']}", 17, green),
            txt(
              [
                next['nickname'],
                dateStr(next['start']),
                next['area'],
              ].whereType<String>().join(' · '),
              14,
              muted,
            ),
            if ((next['objective'] ?? '') != '') txt(next['objective']),
            space,
          ] else
            txt('Aucune séance confirmée ou en cours.', 14, muted),
          if (tasks.isNotEmpty) ...[
            const Divider(height: 28),
            bold('Actions proposées · ${tasks.length}', 16),
            for (final (b, action) in tasks.take(3)) ...[
              space,
              txt(
                [
                  b['subject'],
                  b['nickname'],
                  dateStr(b['start']),
                ].whereType<String>().join(' · '),
                14,
                muted,
              ),
              if (action == 'accept')
                txt(
                  [
                    b['area'],
                    "${b['price']['duration']} min",
                    money(b['price']['total']),
                  ].whereType<String>().join(' · '),
                  14,
                ),
              if (action == 'accept' && b['deadline'] != null)
                txt("Réponse avant le ${dateStr(b['deadline'])}", 14),
              if (action == 'followup')
                txt('Exercice à J+7 · Retour facultatif', 14),
              gap,
              button(
                actionName(action),
                () => widget.perform(b, action),
                secondary: true,
                icon: Icons.arrow_forward_rounded,
              ),
            ],
          ],
          space,
          button(
            (widget.english ? 'All lessons' : 'Toutes les séances'),
            () => widget.navigate(1),
            icon: Icons.calendar_month_outlined,
          ),
        ],
      ),
    );
  }

  Widget learning(List<Data> rows) {
    final reports = rows.reversed
        .where(
          (b) =>
              visible(b) &&
              ['Terminée', 'À valider'].contains(b['state']) &&
              (b['report'] as Map?)?.isNotEmpty == true,
        )
        .toList();
    final latest = reports.firstOrNull;
    final exercises = reports.where((b) => (b['exercise'] ?? '') != '');
    final returned = exercises
        .where((b) => observationLabels.containsKey(b['result']))
        .length;
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          bold(
            (widget.english ? 'Learning progress' : 'Suivi pédagogique'),
            20,
          ),
          gap,
          if (latest == null)
            txt(
              'Les acquis et les exercices apparaîtront après le premier bilan.',
              14,
              muted,
            )
          else ...[
            txt('Dernier bilan · ${dateStr(latest['start'])}', 14, muted),
            bold(
              [
                latest['subject'],
                latest['nickname'],
              ].whereType<String>().join(' · '),
              17,
              green,
            ),
            for (final key in ['acquis', 'suite'])
              if ((latest['report'][key] ?? '') != '') ...[
                gap,
                bold(reportFields[key]!, 14),
                txt(latest['report'][key]),
              ],
            const Divider(height: 30),
            bold(
              'Observations en séance · ${reports.length} bilan${reports.length > 1 ? 's' : ''}',
              15,
            ),
            for (final entry in observationLabels.entries)
              if (reports.any((b) => b['observation'] == entry.key))
                meter(
                  entry.value,
                  reports.where((b) => b['observation'] == entry.key).length,
                  reports.length,
                  entry.key == 'a_reprendre' ? const Color(0xff995100) : green,
                ),
            space,
            if (exercises.isNotEmpty) ...[
              bold('Exercices à J+7', 16),
              meter('Retours des familles', returned, exercises.length, ink),
              gap,
              txt(
                'Les retours sont facultatifs. Un exercice sans réponse reste sans évaluation.',
                13,
                muted,
              ),
            ] else
              txt('Aucun exercice à J+7 proposé.', 14, muted),
          ],
        ],
      ),
    );
  }

  Widget meter(String title, int n, int total, Color color) => Semantics(
    label: '$title, $n sur $total',
    container: true,
    excludeSemantics: true,
    child: Column(
      children: [
        gap,
        Row(
          children: [
            Expanded(child: txt(title, 14)),
            gap,
            bold('$n / $total', 14, color),
          ],
        ),
        gap,
        LinearProgressIndicator(
          value: n / total,
          color: color,
          backgroundColor: paper,
          minHeight: 7,
          borderRadius: BorderRadius.circular(6),
        ),
      ],
    ),
  );

  Widget finances(List<Data> done) {
    int total(Iterable<Data> rows) =>
        rows.fold<int>(0, (sum, b) => sum + (b['price']['total'] as int));
    String category(Data b) =>
        b['settlement'] ??
        switch (b['payment']) {
          'Réception confirmée' => 'confirmed',
          'Déclaré payé' => 'declared',
          'Confirmé par Jèko' => 'jeko',
          'Couvert par abonnement' => 'allowance',
          _ => 'due',
        };
    int subtotal(String kind) => total(done.where((b) => category(b) == kind));
    final covered = done
        .where((b) => b['payment'] == 'Couvert par abonnement')
        .length;
    final gross = total(
      done.where((b) => b['payment'] != 'Couvert par abonnement'),
    );
    Widget lineItem(String label, int amount) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 10,
        children: [txt(label, 14), bold(money(amount), 15, green)],
      ),
    );
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          bold(
            widget.parent
                ? (widget.english
                      ? 'Family spending'
                      : 'Dépenses de la famille')
                : (widget.english ? 'Gross earnings' : 'Rémunération brute'),
            20,
          ),
          gap,
          txt(
            'Cours terminés, y compris en litige · Trajets inclus',
            14,
            muted,
          ),
          bold(money(gross), 28, green),
          if (covered > 0)
            txt(
              'Séances couvertes par abonnement hors total · $covered',
              14,
              muted,
            ),
          const Divider(),
          lineItem('Réception directe confirmée', subtotal('confirmed')),
          lineItem('Confirmé par Jèko', subtotal('jeko')),
          lineItem('Déclaré par la famille', subtotal('declared')),
          lineItem('Sans confirmation', subtotal('due')),
          if (subtotal('pending') > 0)
            lineItem('Paiements en cours', subtotal('pending')),
          if (subtotal('disputed') > 0)
            lineItem('Montants contestés', subtotal('disputed')),
          if (subtotal('review') > 0)
            lineItem('À rapprocher', subtotal('review')),
          if (!widget.parent &&
              (subtotal('declared') + subtotal('confirmed') > 0)) ...[
            const Divider(height: 24),
            txt('Paiements directs · Commissions non renseignées', 14),
            gap,
            bold('Net reversé · Non vérifié', 15),
          ],
          space,
          txt(
            widget.parent
                ? 'Les paiements directs reposent sur les déclarations des participants.'
                : 'Les montants incluent le déplacement. La confirmation Jèko ne prouve pas un reversement.',
            13,
            muted,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows =
        widget.bookings
            .where(
              (b) => filters.entries.every((e) => value(b, e.key) == e.value),
            )
            .toList()
          ..sort(
            (a, b) => DateTime.parse(
              a['start'],
            ).compareTo(DateTime.parse(b['start'])),
          );
    final done = rows.where((b) => b['state'] == 'Terminée').toList();
    final financialRows = rows
        .where((b) => b['state'] == 'Terminée' || b['settlement'] != null)
        .toList();
    final waiting = rows
        .where(
          (b) => [
            'En attente',
            'Contre-proposition',
            'À valider',
          ].contains(b['state']),
        )
        .length;
    Widget metric(int n, String title) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [bold('$n', 26, Colors.white), txt(title, 14, mint)],
    );
    return LayoutBuilder(
      builder: (_, c) {
        final wide =
            c.maxWidth >= 880 &&
            MediaQuery.textScalerOf(context).scale(16) < 22;
        return ListView(
          padding: EdgeInsets.all(wide ? 30 : 16),
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                bold(
                  widget.parent
                      ? (widget.english
                            ? 'Family overview'
                            : 'Tableau de bord famille')
                      : (widget.english
                            ? 'Tutor overview'
                            : 'Tableau de bord enseignant'),
                  wide ? 30 : 24,
                ),
                if (widget.parent)
                  TextButton.icon(
                    onPressed: widget.packages,
                    icon: const Icon(Icons.event_repeat),
                    label: Text(
                      widget.english ? 'Lesson plans' : 'Forfaits de suivi',
                    ),
                  ),
                if (!widget.parent)
                  TextButton.icon(
                    onPressed: widget.showRevenue,
                    icon: const Icon(Icons.receipt_long_outlined),
                    label: const Text('Reversements Jèko'),
                  ),
                TextButton.icon(
                  onPressed: () => widget.navigate(0),
                  icon: const Icon(Icons.add_circle_outline),
                  label: Text(
                    widget.parent
                        ? (widget.english
                              ? 'Find a tutor'
                              : 'Trouver un répétiteur')
                        : (widget.english
                              ? 'My availability'
                              : 'Mes disponibilités'),
                  ),
                ),
              ],
            ),
            if (widget.bookings.isNotEmpty)
              Wrap(
                spacing: 8,
                children: [
                  filter(
                    'month',
                    (widget.english ? 'All months' : 'Tous les mois'),
                  ),
                  if (widget.parent)
                    filter(
                      'child',
                      (widget.english ? 'All children' : 'Tous les enfants'),
                    ),
                  filter(
                    'subject',
                    (widget.english ? 'All subjects' : 'Toutes les matières'),
                  ),
                  if (filters.isNotEmpty)
                    TextButton(
                      onPressed: () => setState(filters.clear),
                      child: const Text('Effacer les filtres'),
                    ),
                ],
              ),
            space,
            if (rows.isEmpty)
              panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(
                      Icons.auto_stories_outlined,
                      size: 40,
                      color: green,
                    ),
                    space,
                    bold(
                      filters.isNotEmpty
                          ? 'Aucune séance pour ces filtres'
                          : 'Votre premier cours',
                      20,
                    ),
                    gap,
                    txt(
                      filters.isNotEmpty
                          ? 'Essayez un autre mois ou une autre matière.'
                          : widget.parent
                          ? 'Choisissez un répétiteur pour démarrer le suivi de votre enfant.'
                          : 'Renseignez vos disponibilités pour recevoir des demandes.',
                      15,
                      muted,
                    ),
                    space,
                    button(
                      filters.isNotEmpty
                          ? 'Tout afficher'
                          : widget.parent
                          ? 'Rechercher un cours'
                          : 'Gérer mes disponibilités',
                      filters.isNotEmpty
                          ? () => setState(filters.clear)
                          : () => widget.navigate(0),
                    ),
                  ],
                ),
              )
            else ...[
              panel(
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 18,
                  runSpacing: 12,
                  children: [
                    metric(
                      rows.length,
                      (widget.english ? 'Lessons' : 'Séances'),
                    ),
                    metric(
                      done.length,
                      (widget.english ? 'Completed' : 'Terminées'),
                    ),
                    metric(waiting, 'En attente de réponse'),
                  ],
                ),
                color: green,
                edge: green,
              ),
              space,
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          nextSteps(rows),
                          space,
                          finances(financialRows),
                        ],
                      ),
                    ),
                    space,
                    Expanded(child: learning(rows)),
                  ],
                )
              else ...[
                nextSteps(rows),
                space,
                learning(rows),
                space,
                finances(financialRows),
              ],
              space,
              button(
                'Ouvrir les messages',
                () => widget.navigate(2),
                secondary: true,
                icon: Icons.chat_bubble_outline,
              ),
            ],
          ],
        );
      },
    );
  }
}
