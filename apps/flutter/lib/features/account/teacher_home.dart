part of '../../main.dart';

extension TeacherHome on AppState {
  Widget teacherHome() => teacher
      ? _TeacherDesk(key: ValueKey(generation), app: this)
      : const SizedBox.shrink();

  Future<void> togglePublication(Data row) async {
    final publish = row['active'] != true;
    final approved = await sheet<bool>(
      publish ? 'Réactiver cette offre ?' : 'Suspendre cette offre ?',
      (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          bold("${row['subject__title']} · ${row['grade']} · ${row['area']}"),
          gap,
          txt(
            publish
                ? 'Les parents pourront retrouver cette offre si votre profil et vos disponibilités le permettent.'
                : 'Cette offre sera retirée des recherches. Les séances déjà réservées sont conservées.',
          ),
          space,
          button('Confirmer', () => Navigator.pop(ctx, true)),
        ],
      ),
    );
    if (!mounted || !teacher || approved != true) return;
    await api.call('me/offers', {
      'subject': row['subject__title'],
      for (final k in [
        'grade',
        'area',
        'hourly',
        'travel',
        'radius',
        'durations',
        'version',
      ])
        k: row[k],
      'active': publish,
    }, 'PUT');
    await load();
  }
}

class _TeacherDesk extends StatefulWidget {
  const _TeacherDesk({required super.key, required this.app});
  final AppState app;
  @override
  State<_TeacherDesk> createState() => _TeacherDeskState();
}

class _TeacherDeskState extends State<_TeacherDesk> {
  AppState get app => widget.app;
  int section = 0;
  DateTime? week;
  String? month;
  String query = '';
  final scroll = ScrollController();

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  DateTime start(Data row) => DateTime.parse(row['start']).toUtc();
  void go(int index) => app.run(() => app.visit(index));
  Widget stack(List<Widget> items) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: items);

  Widget lesson(Data row) => panel(
    stack([
      Wrap(
        spacing: 8,
        runSpacing: 6,
        alignment: WrapAlignment.spaceBetween,
        children: [
          badge(
            row['state'],
            bg: row['state'] == 'En attente' ? warm : mint,
            fg: ink,
          ),
          bold(dateStr(row['start']), 15, green),
        ],
      ),
      gap,
      bold("${row['subject']} · ${row['grade']}"),
      txt(
        "${row['area'] ?? ''} · ${row['price']['duration']} min · ${money(row['price']['total'])}",
        14,
        muted,
      ),
      if (row['state'] == 'En attente' && row['deadline'] != null)
        txt("Répondre avant le ${dateStr(row['deadline'])}", 14),
      if ((row['objective'] ?? '') != '') txt(row['objective']),
      if ((row['report']?['suite'] ?? '') != '')
        txt("À poursuivre · ${row['report']['suite']}"),
      if (observationLabels[row['result']] case final String label)
        txt("Retour de la famille · $label", 14, green),
      gap,
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final action
              in app
                  .possible(row)
                  .where((a) => !['cancel', 'dispute'].contains(a)))
            button(
              actionName(action),
              () => app.run(() => app.act(row, action)),
              secondary: ![
                'accept',
                'report',
                'received',
                'start',
              ].contains(action),
            ),
          button(
            'Discussion',
            () => app.run(() => app.act(row, 'chat')),
            secondary: true,
            icon: Icons.chat_outlined,
          ),
        ],
      ),
    ]),
    padding: 16,
  );

  List<Widget> planning(List<Data> rows) {
    final now = DateTime.now().toUtc();
    final monday = DateTime.utc(now.year, now.month, now.day - now.weekday + 1);
    final first = week ?? monday;
    final last = first.add(const Duration(days: 7));
    final days = <int, List<Data>>{};
    for (final b in rows) {
      final d = start(b);
      if (!d.isBefore(first) &&
          d.isBefore(last) &&
          [
            'Confirmée',
            'En route',
            'Sur place',
            'En cours',
            'À valider',
            'Terminée',
          ].contains(b['state'])) {
        (days[d.weekday] ??= []).add(b);
      }
    }
    String day(DateTime d) => '${two(d.day)}/${two(d.month)}/${d.year}';
    return [
      button(
        'Gérer mes créneaux',
        () => app.run(app.calendar),
        icon: Icons.edit_calendar_outlined,
      ),
      panel(
        stack([
          bold('Semaine du ${day(first)}', 18),
          txt('Heure d’Abidjan · Cours à domicile', 14, muted),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              IconButton(
                tooltip: 'Semaine précédente',
                onPressed: () => setState(
                  () => week = first.subtract(const Duration(days: 7)),
                ),
                icon: const Icon(Icons.chevron_left),
              ),
              TextButton(
                onPressed: () => setState(() => week = null),
                child: const Text('Cette semaine'),
              ),
              IconButton(
                tooltip: 'Semaine suivante',
                onPressed: () => setState(() => week = last),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ]),
      ),
      if (days.isEmpty) txt('Aucun cours confirmé cette semaine.'),
      for (final entry in days.entries) ...[
        bold(
          "${const ['Lundi', 'Mardi', 'Mercredi', 'Jeudi', 'Vendredi', 'Samedi', 'Dimanche'][entry.key - 1]} · ${day(start(entry.value.first))}",
        ),
        for (final row in entry.value) lesson(row),
      ],
    ];
  }

  List<Widget> learners(List<Data> rows) {
    final groups = <String, List<Data>>{};
    for (final b in rows.reversed) {
      final ref = b['learner_ref'];
      if (ref is String && ref.isNotEmpty) {
        (groups[ref] ??= []).add(b);
      }
    }
    final visible = groups.entries.where(
      (entry) => entry.value.any(
        (b) => [
          b['nickname'],
          b['subject'],
          b['grade'],
        ].join(' ').toLowerCase().contains(query),
      ),
    );
    return [
      if (groups.isEmpty)
        txt(
          'Le suivi individuel devient disponible après confirmation du premier cours.',
        ),
      if (groups.isNotEmpty)
        TextFormField(
          initialValue: query,
          decoration: const InputDecoration(
            labelText: 'Élève, matière ou classe',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (s) => setState(() => query = s.toLowerCase().trim()),
        ),
      if (groups.isNotEmpty && visible.isEmpty)
        txt('Aucun suivi correspondant.'),
      for (final entry in visible)
        panel(
          ExpansionTile(
            key: ValueKey(entry.key),
            tilePadding: EdgeInsets.zero,
            title: bold(
              "${entry.value.first['nickname']} · ${entry.value.first['grade']}",
            ),
            subtitle: txt(
              "${entry.value.map((b) => b['subject']).toSet().join(', ')} · ${entry.value.length} séance(s)",
              14,
              muted,
            ),
            children: [
              for (final b in entry.value) ...[lesson(b), gap],
            ],
          ),
          padding: 12,
        ),
    ];
  }

  List<Widget> catalog(List<Data> offers) => [
    button(
      'Ajouter une offre',
      () => app.run(() => app.offer()),
      icon: Icons.add,
    ),
    if (offers.isEmpty)
      txt(
        'Choisissez une matière, un niveau et une zone pour votre première offre.',
      ),
    for (final o in offers)
      panel(
        stack([
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 8,
            children: [
              bold("${o['subject__title']} · ${o['grade']}", 18),
              badge(
                o['active'] == true ? 'Active' : 'En pause',
                bg: o['active'] == true ? mint : warm,
                fg: ink,
              ),
            ],
          ),
          gap,
          txt("${o['area']} · Rayon de ${o['radius'] ~/ 1000} km"),
          txt("${money(o['hourly'])}/h · Trajet ${money(o['travel'])}"),
          txt("${o['durations'].join(' / ')} min", 14, muted),
          space,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (o['active'] == true)
                button(
                  'Modifier',
                  () => app.run(() => app.offer(o)),
                  secondary: true,
                ),
              button(
                o['active'] == true ? 'Suspendre' : 'Réactiver',
                () => app.run(() => app.togglePublication(o)),
                secondary: true,
              ),
            ],
          ),
        ]),
      ),
  ];

  List<Widget> income(List<Data> rows) {
    String period(DateTime d) => '${d.year}-${two(d.month)}';
    final done = rows.where((b) => b['state'] == 'Terminée');
    final months = {
      period(DateTime.now().toUtc()),
      if (month != null) month!,
      for (final b in done) period(start(b)),
    }.toList()..sort((a, b) => b.compareTo(a));
    final selected = done.where(
      (b) => month == null || period(start(b)) == month,
    );
    final totals = <String, int>{};
    var gross = 0;
    for (final row in selected) {
      final amount = row['price']['total'] as int;
      final subject = row['subject'] as String;
      gross += amount;
      totals[subject] = (totals[subject] ?? 0) + amount;
    }
    return [
      DropdownButtonFormField<String>(
        isExpanded: true,
        initialValue: month ?? '',
        decoration: const InputDecoration(labelText: 'Mois du cours'),
        items: [
          const DropdownMenuItem(value: '', child: Text('Tous les mois')),
          for (final value in months)
            DropdownMenuItem(
              value: value,
              child: Text('${value.substring(5)}/${value.substring(0, 4)}'),
            ),
        ],
        onChanged: (value) =>
            setState(() => month = value == '' ? null : value),
      ),
      panel(
        stack([
          bold('Montant brut des cours terminés visibles'),
          bold(money(gross), 26, green),
          txt(
            'Déplacements inclus. Ce total peut inclure des sommes non encaissées ou contestées.',
            14,
            muted,
          ),
          for (final entry in totals.entries) ...[
            const Divider(height: 24),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              children: [txt(entry.key), bold(money(entry.value))],
            ),
          ],
        ]),
      ),
      button('Consulter mes reversements', () => app.run(app.showRevenue)),
      button('Bilan et paiements', () => go(4), secondary: true),
      for (final b in selected.where(
        (b) => app.possible(b).contains('received'),
      ))
        lesson(b),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final rows =
        app.bookings
            .whereType<Data>()
            .where((b) => b['blocked'] != true && b['state'] != 'En revue')
            .toList()
          ..sort((a, b) => start(a).compareTo(start(b)));
    final urgent = rows
        .where(
          (b) => app
              .possible(b)
              .any(
                ['accept', 'absence_reply', 'report', 'online_reply'].contains,
              ),
        )
        .toList();
    final offers = app.offers.whereType<Data>().toList();
    final active = rows.where(
      (b) => [
        'Confirmée',
        'En route',
        'Sur place',
        'En cours',
      ].contains(b['state']),
    );
    final approved = app.me?['approved'] == true;
    final sections = [
      (Icons.inbox_outlined, app.tr('Demandes', 'Requests')),
      (Icons.calendar_month_outlined, app.tr('Planning', 'Schedule')),
      (Icons.school_outlined, app.tr('Élèves', 'Students')),
      (Icons.sell_outlined, app.tr('Offres', 'Offers')),
      (Icons.account_balance_wallet_outlined, app.tr('Revenus', 'Earnings')),
    ];
    final content = switch (section) {
      1 => planning(rows),
      2 => learners(rows),
      3 => catalog(offers),
      4 => income(rows),
      _ => <Widget>[
        if (!approved) ...[
          bold('Dossier à vérifier', 20),
          if ((app.me?['reason'] ?? '') != '') txt(app.me!['reason']),
          button('Ouvrir mon dossier', () => go(3)),
        ],
        bold('À traiter · ${urgent.length}', 20),
        if (urgent.isEmpty)
          panel(txt('Aucune nouvelle demande ou réponse attendue.', 15, muted)),
        for (final b in urgent) lesson(b),
        if (active.any((b) => !urgent.contains(b))) ...[
          bold('Cours confirmés ou en cours', 20),
          for (final b in active.where((b) => !urgent.contains(b)).take(3))
            lesson(b),
        ],
        button('Voir toutes mes séances', () => go(1), secondary: true),
      ],
    };
    final header = panel(
      stack([
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            bold(app.tr('Espace répétiteur', 'Tutor desk'), 23, Colors.white),
            IconButton(
              tooltip: 'Actualiser',
              onPressed: () => app.run(app.load),
              icon: const Icon(Icons.refresh, color: Colors.white),
            ),
          ],
        ),
        gap,
        txt(
          '${offers.where((o) => o['active'] == true).length} offre(s) active(s) · ${active.length} cours confirmé(s) ou en cours',
          15,
          mint,
        ),
        space,
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: mint,
            foregroundColor: green,
          ),
          onPressed: () => go(0),
          icon: const Icon(Icons.radar),
          label: Text(
            app.live == null ? 'Ma disponibilité' : 'Gérer ma présence GPS',
          ),
        ),
      ]),
      color: green,
      edge: green,
    );
    final switcher = Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final (index, item) in sections.indexed)
          ChoiceChip(
            showCheckmark: false,
            avatar: Icon(item.$1, size: 18, color: green),
            selectedColor: mint,
            label: Text(item.$2),
            selected: section == index,
            onSelected: (_) {
              if (scroll.hasClients) scroll.jumpTo(0);
              setState(() => section = index);
            },
          ),
        ActionChip(
          avatar: const Icon(Icons.library_books_outlined),
          label: Text(app.tr('Bibliothèque pédagogique', 'Teaching library')),
          onPressed: app.library,
        ),
        ActionChip(
          avatar: const Icon(Icons.school_outlined),
          label: Text(app.tr('Résultats scolaires', 'School results')),
          onPressed: () => app.run(app.schoolResults),
        ),
        ActionChip(
          avatar: const Icon(Icons.work_outline),
          label: Text(app.tr('Emploi et formation', 'Jobs and training')),
          onPressed: () => app.careers(),
        ),
        ActionChip(
          avatar: const Icon(Icons.menu_book_outlined),
          label: Text(app.tr('Ressources', 'Resources')),
          onPressed: () => app.resources(),
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 900;
        final body = ListView.separated(
          controller: scroll,
          padding: const EdgeInsets.all(16),
          itemCount: content.length + (wide ? 0 : 2),
          separatorBuilder: (_, _) => space,
          itemBuilder: (_, i) {
            if (!wide && i == 0) return header;
            if (!wide && i == 1) return switcher;
            return content[i - (wide ? 0 : 2)];
          },
        );
        if (!wide) return body;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 340,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [header, space, switcher],
              ),
            ),
            Expanded(child: body),
          ],
        );
      },
    );
  }
}
