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

  Widget tool(IconData icon, String title, String info, VoidCallback action) =>
      Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: line),
          borderRadius: BorderRadius.circular(16),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: action,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: mint,
                  foregroundColor: green,
                  child: Icon(icon),
                ),
                gap,
                Expanded(child: stack([bold(title), txt(info, 14, muted)])),
                const Icon(Icons.chevron_right, color: green),
              ],
            ),
          ),
        ),
      );

  Widget results() => tool(
    Icons.insights_outlined,
    app.tr('Résultats scolaires', 'School results'),
    'Consulter les bilans et saisir une évaluation',
    () => app.run(app.schoolResults),
  );

  List<Widget> tools() => [
    bold('Suivi pédagogique', 20),
    tool(
      Icons.calendar_month_outlined,
      app.tr('Agenda des cours', 'Lesson calendar'),
      'Consulter les séances et exporter le calendrier',
      app.agenda,
    ),
    tool(
      Icons.assignment_outlined,
      app.tr('Devoirs et corrections', 'Homework and feedback'),
      'Donner un exercice ou corriger une remise',
      app.homework,
    ),
    results(),
    tool(
      Icons.library_books_outlined,
      app.tr('Bibliothèque pédagogique', 'Teaching library'),
      'Retrouver les supports de cours',
      app.library,
    ),
    tool(
      Icons.menu_book_outlined,
      app.tr('Ressources', 'Resources'),
      'Consulter les contenus de la plateforme',
      () => app.resources(),
    ),
    bold('Carrière', 20),
    tool(
      Icons.badge_outlined,
      app.tr('Profil professionnel', 'Professional profile'),
      'Prévisualiser et publier ma présentation',
      app.professionalProfile,
    ),
    tool(
      Icons.price_change_outlined,
      app.tr('Historique des tarifs', 'Price history'),
      'Comparer les modifications de mes offres',
      app.prices,
    ),
    tool(
      Icons.work_outline,
      app.tr('Emploi et formation', 'Jobs and training'),
      'Consulter les annonces et suivre mes candidatures',
      () => app.careers(),
    ),
  ];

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
      results(),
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
              button(
                'Simuler mes revenus',
                () => simulate([o]),
                secondary: true,
                icon: Icons.calculate_outlined,
              ),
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

  Future<void> simulate(List<Data> offers) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 540),
    builder: (_) => _GrossEstimate(offers: offers),
  );

  List<Widget> income(List<Data> rows, List<Data> offers) {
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
      if (offers.isNotEmpty)
        tool(
          Icons.calculate_outlined,
          'Simuler mes revenus',
          'Estimer le montant brut à partir de mes tarifs',
          () => simulate(offers),
        )
      else
        tool(
          Icons.add,
          'Créer une offre',
          'Ajoutez un tarif pour simuler vos revenus',
          () => select(3),
        ),
      button('Consulter mes reversements', () => app.run(app.showRevenue)),
      button('Demander un retrait', app.withdrawals, secondary: true),
      button('Historique des reversements', app.payoutHistory, secondary: true),
      button('Bilan et paiements', () => go(4), secondary: true),
      for (final b in selected.where(
        (b) => app.possible(b).contains('received'),
      ))
        lesson(b),
    ];
  }

  void select(int index) {
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() => section = index);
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
                [
                  'accept',
                  'absence_reply',
                  'report',
                  'online_reply',
                  'received',
                ].contains,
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
      (Icons.widgets_outlined, app.tr('Outils', 'Tools')),
    ];
    final content = switch (section) {
      1 => planning(rows),
      2 => learners(rows),
      3 => catalog(offers),
      4 => income(rows, offers),
      5 => tools(),
      _ => <Widget>[
        if (!approved) ...[
          bold('Dossier à vérifier', 20),
          if ((app.me?['reason'] ?? '') != '') txt(app.me!['reason']),
          button('Ouvrir mon dossier', () => go(3)),
        ],
        bold('À traiter · ${urgent.length}', 20),
        if (urgent.isEmpty)
          panel(
            Row(
              children: [
                const Icon(Icons.check_circle_outline, color: green),
                gap,
                Expanded(
                  child: txt(
                    'Aucune nouvelle demande ou réponse attendue.',
                    15,
                    green,
                  ),
                ),
              ],
            ),
            color: mint,
            edge: mint,
            padding: 14,
          ),
        for (final b in urgent) lesson(b),
        if (active.any((b) => !urgent.contains(b))) ...[
          bold('Prochaines séances', 20),
          for (final b in active.where((b) => !urgent.contains(b)).take(3))
            lesson(b),
        ],
        if (approved && !offers.any((o) => o['active'] == true))
          tool(
            Icons.sell_outlined,
            offers.isEmpty ? 'Créer ma première offre' : 'Réactiver une offre',
            'Présenter mes matières, tarifs et zones aux familles',
            () => select(3),
          ),
        if (approved &&
            urgent.isEmpty &&
            active.isEmpty &&
            offers.any((o) => o['active'] == true))
          tool(
            Icons.event_available_outlined,
            'Vérifier mes disponibilités',
            'Mettre à jour les créneaux proposés aux familles',
            () => app.run(app.calendar),
          ),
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
    Widget switcher(bool rail) => LayoutBuilder(
      builder: (context, bounds) {
        final width = bounds.maxWidth - 18;
        final scale = MediaQuery.textScalerOf(context).scale(13) / 13;
        final columns = rail
            ? 1
            : width >= 660 * scale
            ? 6
            : width >= 255 * scale
            ? 3
            : 2;
        return panel(
          stack([
            Wrap(
              runSpacing: 4,
              children: [
                for (final (i, item) in sections.indexed)
                  SizedBox(
                    width: width / columns,
                    child: Semantics(
                      selected: section == i,
                      button: true,
                      child: Material(
                        color: section == i ? mint : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          onTap: () => select(i),
                          borderRadius: BorderRadius.circular(12),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 10,
                              horizontal: 2,
                            ),
                            child: Flex(
                              direction: rail ? Axis.horizontal : Axis.vertical,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (rail) space,
                                Icon(
                                  item.$1,
                                  color: section == i ? green : muted,
                                  size: 21,
                                ),
                                if (rail) space else const SizedBox(height: 4),
                                if (rail)
                                  Expanded(
                                    child: bold(
                                      item.$2,
                                      15,
                                      section == i ? green : ink,
                                    ),
                                  )
                                else
                                  Text(
                                    item.$2,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color: section == i ? green : ink,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            if (section != 5) ...[
              const Divider(),
              TextButton.icon(
                onPressed: () => app.careers(),
                icon: const Icon(Icons.work_outline, size: 19),
                label: Text(app.tr('Emploi et formation', 'Jobs and training')),
              ),
            ],
          ]),
          padding: 8,
        );
      },
    );
    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 900;
        final pinTools =
            !wide &&
            section == 5 &&
            c.maxHeight >= 560 &&
            MediaQuery.textScalerOf(context).scale(16) <= 20;
        final offset = wide || pinTools ? 0 : 2;
        final body = ListView.separated(
          controller: scroll,
          padding: const EdgeInsets.all(16),
          itemCount: content.length + offset,
          separatorBuilder: (_, _) => space,
          itemBuilder: (_, i) {
            if (offset > 0 && i == 0) return header;
            if (offset > 0 && i == 1) return switcher(false);
            return content[i - offset];
          },
        );
        if (pinTools)
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: switcher(false),
              ),
              Expanded(child: body),
            ],
          );
        if (!wide) return body;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 340,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [header, space, switcher(true)],
              ),
            ),
            Expanded(child: body),
          ],
        );
      },
    );
  }
}

class _GrossEstimate extends StatefulWidget {
  const _GrossEstimate({required this.offers});
  final List<Data> offers;
  @override
  State<_GrossEstimate> createState() => _GrossEstimateState();
}

class _GrossEstimateState extends State<_GrossEstimate> {
  int index = 0;
  int? minutes;
  int? lessons = 1;

  @override
  Widget build(BuildContext context) {
    final offer = widget.offers[index];
    final durations = List<int>.from(offer['durations']);
    final duration = minutes ?? durations.first;
    // Même arrondi au franc, séance par séance, que core.geo.cost.
    final course = ((offer['hourly'] as int) * duration + 30) ~/ 60;
    final travel = offer['travel'] as int;
    final count = lessons;
    final valid = count != null && count > 0 && count <= 999;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          16,
          20,
          24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: bold('Simuler mes revenus', 21)),
                IconButton(
                  tooltip: 'Fermer',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            txt(
              'Choisissez une offre et le nombre de séances envisagées.',
              14,
              muted,
            ),
            space,
            DropdownButtonFormField<int>(
              initialValue: index,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Offre'),
              items: [
                for (final (i, o) in widget.offers.indexed)
                  DropdownMenuItem(
                    value: i,
                    child: Text(
                      "${o['subject__title']} · ${o['grade']} · ${o['area']}",
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (value) {
                if (value != null)
                  setState(() {
                    index = value;
                    minutes = null;
                  });
              },
            ),
            gap,
            txt(
              "${offer['active'] == true ? 'Active' : 'En pause'} · ${money(offer['hourly'])}/h · Trajet ${money(travel)} par séance",
              14,
              muted,
            ),
            space,
            DropdownButtonFormField<int>(
              key: ValueKey(index),
              initialValue: duration,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Durée de chaque séance',
              ),
              items: [
                for (final d in durations)
                  DropdownMenuItem(value: d, child: Text('$d min')),
              ],
              onChanged: (value) => setState(() => minutes = value),
            ),
            space,
            TextFormField(
              initialValue: '1',
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Nombre de séances',
                errorText: valid ? null : 'Choisissez de 1 à 999 séances.',
              ),
              onChanged: (v) => setState(
                () => lessons = RegExp(r'^[0-9]{1,3}$').hasMatch(v)
                    ? int.tryParse(v)
                    : null,
              ),
            ),
            space,
            if (valid)
              panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    txt('Cours · ${money(course * count)}'),
                    txt('Déplacements · ${money(travel * count)}'),
                    const Divider(height: 24),
                    bold('Revenu brut estimé', 16, green),
                    Semantics(
                      liveRegion: true,
                      child: bold(money((course + travel) * count), 26, green),
                    ),
                  ],
                ),
                color: mint,
                edge: mint,
              ),
            if (valid)
              TravelEstimate(
                course: course,
                travel: travel,
                teacher: true,
                count: count,
                rateBps: offer['commissionBps'],
              ),
            gap,
            txt(
              'Le montant net dépend des commissions et des ajustements confirmés au reversement. Cette simulation ne réserve aucun cours.',
              14,
              muted,
            ),
          ],
        ),
      ),
    );
  }
}
