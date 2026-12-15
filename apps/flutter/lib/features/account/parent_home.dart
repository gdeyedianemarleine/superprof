part of '../../main.dart';

extension ParentHome on AppState {
  Future<void> editLearner(Data learner) async {
    final session = generation;
    final updated = await form(
      tr('Modifier la fiche', 'Edit learner'),
      {'nickname': 'Surnom', 'grade': 'Classe', 'goal': 'Objectif facultatif'},
      initial: learner,
      note: tr(
        'Le niveau choisi sera utilisé pour les prochaines recherches. Les séances passées gardent leur niveau.',
        'The new grade applies to future searches. Past lessons retain their original grade.',
      ),
    );
    if (updated == null || !mounted || generation != session || !parent) return;
    await api.call("household/learners/${learner['id']}", {
      ...updated,
      'previous_grade': learner['grade'],
    }, 'PUT');
    if (session != generation || !mounted) return;
    if (learner['grade'] != updated['grade']) feed.selectedSubjects.clear();
    await load();
    if (session == generation)
      say(tr('Fiche mise à jour.', 'Learner updated.'));
  }

  Future<void> classHistory(Data learner) async {
    if (!parent) return;
    final session = generation;
    int page = 1;
    while (mounted && session == generation && parent) {
      final Data history = await api.call(
        "household/learners/${learner['id']}/grades?page=$page",
      );
      if (!mounted || session != generation || !parent) return;
      final next = await sheet<int>(
        tr('Parcours scolaire', 'Grade history'),
        (ctx) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            bold("${learner['nickname']} · ${history['grade']}"),
            gap,
            if ((history['items'] as List).isEmpty)
              txt(
                tr(
                  'Aucun changement de classe enregistré. Modifiez la fiche pour mettre à jour la classe.',
                  'No grade changes recorded. Edit the learner to update their grade.',
                ),
              ),
            for (final change in history['items'])
              ListTile(
                leading: const Icon(Icons.school_outlined, color: green),
                title: Text("${change['previous']} → ${change['grade']}"),
                subtitle: Text(dateStr(change['created'])),
              ),
            Wrap(
              children: [
                if (page > 1)
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, page - 1),
                    child: Text(tr('Précédent', 'Previous')),
                  ),
                if (page < history['pages'])
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, page + 1),
                    child: Text(tr('Suivant', 'Next')),
                  ),
              ],
            ),
          ],
        ),
      );
      if (next == null) return;
      page = next;
    }
  }

  Widget parentHome() {
    void go(int index) => run(() => visit(index));
    final learner = child;
    final rows =
        bookings
            .whereType<Data>()
            .where(
              (b) =>
                  learner != null &&
                  b['child'] == learner['id'] &&
                  b['blocked'] != true &&
                  b['state'] != 'En revue',
            )
            .toList()
          ..sort(
            (a, b) => DateTime.parse(
              a['start'],
            ).compareTo(DateTime.parse(b['start'])),
          );
    final completed = rows.where((b) => b['state'] == 'Terminée').toList();
    final minutes = completed.fold<int>(
      0,
      (n, b) => n + ((b['price']?['duration'] as int?) ?? 0),
    );
    final reports = rows.reversed
        .where(
          (b) =>
              ['Terminée', 'À valider'].contains(b['state']) &&
              (b['report'] as Map?)?.isNotEmpty == true,
        )
        .toList();
    final pending = rows
        .where(
          (b) => [
            'En attente',
            'Contre-proposition',
            'À valider',
          ].contains(b['state']),
        )
        .toList();
    final upcoming = rows
        .where(
          (b) => [
            'Confirmée',
            'En route',
            'Sur place',
            'En cours',
          ].contains(b['state']),
        )
        .toList();
    final addChild = tr('Ajouter un enfant', 'Add a child');
    final addAddress = tr('Ajouter un lieu', 'Add a location');

    Widget heading(String title, IconData icon) => Row(
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: mint,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: const EdgeInsets.all(9),
            child: Icon(icon, size: 21, color: green),
          ),
        ),
        gap,
        Expanded(child: Semantics(header: true, child: bold(title, 19))),
      ],
    );
    Widget reservation(Data b) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              bold(b['subject'], 17),
              badge(b['state'], bg: pending.contains(b) ? warm : mint, fg: ink),
            ],
          ),
          gap,
          txt(
            [
              dateStr(b['start']),
              b['area'],
              if (b['price']?['total'] != null) money(b['price']['total']),
            ].whereType<String>().join(' · '),
            14,
            muted,
          ),
          if ((b['objective'] ?? '') != '') txt(b['objective'], 14),
        ],
      ),
    );

    final family = panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          heading(
            tr('Mes enfants', 'My children'),
            Icons.family_restroom_outlined,
          ),
          gap,
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final c in children)
                ChoiceChip(
                  label: Text(
                    "${c['nickname']} · ${c['grade']}",
                    overflow: TextOverflow.ellipsis,
                  ),
                  selectedColor: green,
                  checkmarkColor: Colors.white,
                  labelStyle: TextStyle(
                    color: c['id'] == learner?['id'] ? Colors.white : ink,
                    fontWeight: FontWeight.w700,
                  ),
                  selected: c['id'] == learner?['id'],
                  onSelected: busy
                      ? null
                      : (_) => change(() {
                          if (child?['id'] != c['id'])
                            feed.selectedSubjects.clear();
                          child = c;
                        }),
                ),
              if (learner != null)
                ActionChip(
                  avatar: const Icon(Icons.add, size: 18),
                  label: Text(addChild),
                  onPressed: busy ? null : () => run(newChild),
                ),
            ],
          ),
          if (learner == null) ...[
            gap,
            bold(
              tr('Préparez le premier cours', 'Prepare the first lesson'),
              22,
            ),
            gap,
            txt(
              tr(
                'Ajoutez un surnom et une classe pour personnaliser la recherche.',
                'Add a nickname and grade to personalise your search.',
              ),
              14,
              muted,
            ),
            space,
            button(
              addChild,
              busy ? null : () => run(newChild),
              icon: Icons.person_add_alt,
            ),
            space,
            txt(
              tr(
                'Ensuite, choisissez le lieu du cours et les matières souhaitées pour trouver un répétiteur à proximité.',
                'Next, choose the lesson location and subjects to find a tutor nearby.',
              ),
              14,
              muted,
            ),
          ] else ...[
            Wrap(
              children: [
                TextButton.icon(
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: Text(tr('Modifier la fiche', 'Edit learner')),
                  onPressed: busy
                      ? null
                      : () => run(() => editLearner(learner)),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.history, size: 18),
                  label: Text(tr('Parcours scolaire', 'Grade history')),
                  onPressed: busy
                      ? null
                      : () => run(() => classHistory(learner)),
                ),
              ],
            ),
            if ((learner['goal'] ?? '') != '') ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: paper,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.flag_outlined, color: green, size: 20),
                    gap,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          bold(tr('Objectif', 'Goal'), 14, green),
                          txt(learner['goal']),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const Divider(height: 30),
            bold(tr('Lieu du cours', 'Lesson location'), 16),
            gap,
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final location in homes)
                  ChoiceChip(
                    label: Text("${location['label']} · ${location['area']}"),
                    selected: location['id'] == home?['id'],
                    onSelected: busy
                        ? null
                        : (_) => change(() => home = location),
                  ),
                ActionChip(
                  label: Text(addAddress),
                  avatar: const Icon(Icons.add_location_alt_outlined, size: 18),
                  onPressed: () => run(newAddress),
                ),
              ],
            ),
            if (home == null)
              txt(
                tr(
                  'Ajoutez le lieu pour classer les répétiteurs par proximité.',
                  'Add a location to rank tutors by distance.',
                ),
                14,
                muted,
              ),
            if (home != null && home!['confirmed'] != true)
              txt(
                tr(
                  'Lieu approximatif. Un point précis sera nécessaire pour réserver.',
                  'Approximate location. A precise point is required for booking.',
                ),
                14,
                muted,
              ),
            space,
            button(
              tr('Trouver un répétiteur', 'Find a tutor'),
              () => go(0),
              icon: Icons.search,
            ),
            gap,
            txt(
              tr(
                'Les matières et la classe guident la recherche, puis la proximité du lieu choisi.',
                'Subjects and grade come first, then distance from the selected location.',
              ),
              13,
              muted,
            ),
          ],
        ],
      ),
    );

    final schedule = panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          heading(
            tr('Prochain cours', 'Next lesson'),
            Icons.event_available_outlined,
          ),
          space,
          if (upcoming.isNotEmpty) ...[
            Container(
              decoration: BoxDecoration(
                color: mint,
                borderRadius: BorderRadius.circular(14),
              ),
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 2),
              child: reservation(upcoming.first),
            ),
            if (upcoming.length > 1) ...[
              space,
              bold(tr('À suivre', 'Coming up'), 14, green),
              gap,
              for (final b in upcoming.skip(1).take(2)) reservation(b),
            ],
          ] else
            txt(
              tr('Aucune séance confirmée.', 'No confirmed lesson.'),
              14,
              muted,
            ),
          if (pending.isNotEmpty) ...[
            const Divider(height: 30),
            bold(
              "${tr('Demandes et validations', 'Requests and approvals')} · ${pending.length}",
              16,
              green,
            ),
            gap,
            for (final b in pending.take(2)) reservation(b),
          ],
          gap,
          button(
            tr('Gérer les réservations', 'Manage bookings'),
            () => go(1),
            secondary: true,
            icon: Icons.calendar_month_outlined,
          ),
        ],
      ),
    );

    final progress = panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          heading(
            tr('Carnet de suivi', 'Learning journal'),
            Icons.auto_stories_outlined,
          ),
          gap,
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              badge(
                "${tr('Cours terminés', 'Completed lessons')} · ${completed.length}",
              ),
              if (minutes > 0)
                badge(
                  "${tr('Durée réservée', 'Booked time')} · ${minutes ~/ 60} h ${two(minutes % 60)}",
                  icon: Icons.schedule,
                ),
            ],
          ),
          gap,
          if (reports.isEmpty)
            txt(
              tr(
                'Les bilans du répétiteur apparaîtront ici après les cours.',
                'Your tutor’s reports will appear here after lessons.',
              ),
              14,
              muted,
            ),
          for (final subjectName
              in reports.map((b) => b['subject'] as String).toSet())
            _SubjectJournal(
              key: ValueKey((learner?['id'], subjectName)),
              subjectName: subjectName,
              reports: reports
                  .where((b) => b['subject'] == subjectName)
                  .toList(),
              english: english,
              reply: (b) => run(() => act(b, 'followup')),
            ),
          space,
          button(
            tr('Suivi et budget familial', 'Family progress and budget'),
            () => go(4),
            secondary: true,
            icon: Icons.insights_outlined,
          ),
        ],
      ),
    );

    Widget tools(
      String title,
      List<(IconData, String, VoidCallback)> entries,
    ) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bold(title, 14, green),
        gap,
        LayoutBuilder(
          builder: (context, c) {
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final grid = c.maxWidth >= 390 * scale;
            Widget link((IconData, String, VoidCallback) entry) => TextButton(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 10,
                ),
                backgroundColor: paper,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.centerLeft,
              ),
              onPressed: busy ? null : entry.$3,
              child: grid
                  ? Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(entry.$1, size: 22, color: green),
                        gap,
                        Text(
                          entry.$2,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 14,
                            color: ink,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        Icon(entry.$1, size: 20, color: green),
                        gap,
                        Expanded(child: txt(entry.$2, 14)),
                        const Icon(Icons.chevron_right, size: 18, color: muted),
                      ],
                    ),
            );
            if (grid)
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final entry in entries) ...[
                      if (entry != entries.first) gap,
                      Expanded(child: link(entry)),
                    ],
                  ],
                ),
              );
            return Column(
              children: [
                for (final entry in entries) ...[
                  if (entry != entries.first) gap,
                  link(entry),
                ],
              ],
            );
          },
        ),
      ],
    );
    final shortcuts = panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          heading(tr('Accès rapides', 'Quick links'), Icons.grid_view_rounded),
          space,
          tools(tr('Organisation familiale', 'Family planning'), [
            (
              Icons.calendar_month_outlined,
              tr('Agenda des cours', 'Lesson calendar'),
              agenda,
            ),
            (
              Icons.assignment_outlined,
              tr('Devoirs et corrections', 'Homework and feedback'),
              homework,
            ),
            (
              Icons.family_restroom,
              tr('Partage familial', 'Family sharing'),
              guardianAccess,
            ),
          ]),
          space,
          tools(tr('Scolarité', 'Learning'), [
            (
              Icons.folder_shared_outlined,
              tr('Dossiers des enfants', 'Learner records'),
              () => run(learnerDetails),
            ),
            (
              Icons.school_outlined,
              tr('Résultats scolaires', 'School results'),
              () => run(schoolResults),
            ),
            (
              Icons.menu_book_outlined,
              tr('Ressources', 'Resources'),
              () => resources(),
            ),
          ]),
          space,
          tools(tr('Cours et dépenses', 'Lessons and spending'), [
            (
              Icons.history,
              tr('Recherches récentes', 'Recent searches'),
              searchHistory,
            ),
            (
              Icons.card_membership,
              tr('Formules et abonnements', 'Plans and subscriptions'),
              openPlans,
            ),
            (
              Icons.timer_outlined,
              tr('Heures incluses', 'Included hours'),
              openAllowance,
            ),
            (
              Icons.receipt_long_outlined,
              tr('Reçus et avoirs', 'Receipts and credits'),
              openBilling,
            ),
            (
              Icons.currency_exchange,
              tr('Remboursements des abonnements', 'Subscription refunds'),
              openPlanRefunds,
            ),
            (
              Icons.savings_outlined,
              tr('Budget et dépenses', 'Budget and spending'),
              () => run(familyBudget),
            ),
            (
              Icons.inventory_2_outlined,
              tr('Forfaits de suivi', 'Lesson packages'),
              packages,
            ),
          ]),
          space,
          tools(tr('Échanges et compte', 'Messages and account'), [
            (
              Icons.chat_bubble_outline,
              tr('Messagerie', 'Messages'),
              () => go(2),
            ),
            (
              Icons.notifications_none,
              tr('Notifications', 'Notifications'),
              () => run(alerts),
            ),
            (
              Icons.manage_accounts_outlined,
              tr('Gérer mon compte', 'Manage account'),
              () => go(3),
            ),
          ]),
        ],
      ),
    );

    Widget stack(List<Widget> widgets) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: widgets,
    );
    return LayoutBuilder(
      builder: (context, size) {
        final wide =
            size.maxWidth >= 670 &&
            MediaQuery.textScalerOf(context).scale(16) < 24;
        return RefreshIndicator(
          onRefresh: () => run(load),
          child: ListView(
            key: const PageStorageKey('parent-home'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.all(size.maxWidth >= 1000 ? 28 : 16),
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(18, 16, 10, 16),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(22),
                  gradient: const LinearGradient(
                    colors: [Color(0xffd8f3e8), Color(0xffedf9ee)],
                  ),
                  border: Border.all(color: line),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            header: true,
                            child: bold(
                              tr('Espace famille', 'Family space'),
                              24,
                              green,
                            ),
                          ),
                          if (learner != null) ...[
                            gap,
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                bold(
                                  "${learner['nickname']} · ${learner['grade']}",
                                  16,
                                ),
                                if (pending.isNotEmpty)
                                  badge(
                                    "${pending.length} ${tr('en attente', 'pending')}",
                                    bg: warm,
                                    fg: ink,
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    IconButton.filledTonal(
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: green,
                      ),
                      tooltip: tr('Actualiser', 'Refresh'),
                      onPressed: () => run(load),
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
              ),
              space,
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: stack([
                        family,
                        if (learner != null) ...[space, progress],
                      ]),
                    ),
                    space,
                    Expanded(
                      child: stack([
                        if (learner != null) ...[schedule, space],
                        shortcuts,
                      ]),
                    ),
                  ],
                )
              else ...[
                family,
                space,
                if (learner != null) ...[schedule, space, progress, space],
                shortcuts,
              ],
            ],
          ),
        );
      },
    );
  }
}

class _SubjectJournal extends StatelessWidget {
  final String subjectName;
  final List<Data> reports;
  final bool english;
  final ValueChanged<Data> reply;
  const _SubjectJournal({
    required super.key,
    required this.subjectName,
    required this.reports,
    required this.english,
    required this.reply,
  });

  @override
  Widget build(BuildContext context) {
    final latest = reports.first;
    return ExpansionTile(
      key: PageStorageKey(key),
      tilePadding: EdgeInsets.zero,
      title: bold(subjectName, 16, green),
      subtitle: txt(
        "${english ? 'Latest report' : 'Dernier bilan'} · ${dateStr(latest['start'])}",
        13,
        muted,
      ),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final b in reports) _report(b)],
    );
  }

  Widget _report(Data b) {
    final date = DateTime.tryParse(b['followup_at'] ?? '');
    final result = observationLabels[b['result']];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            bold(dateStr(b['start']), 15, green),
            for (final field in reportFields.entries)
              if ((b['report'][field.key] ?? '') != '') ...[
                gap,
                bold(field.value, 14),
                txt(b['report'][field.key].toString(), 14),
              ],
            if ((b['exercise'] ?? '') != '') ...[
              gap,
              bold(english ? 'Exercise' : 'Exercice', 14),
              txt(b['exercise'], 14),
              if (result != null)
                txt(result, 14, green)
              else if (date != null &&
                  b['state'] == 'Terminée' &&
                  (b['result'] ?? '') == '') ...[
                gap,
                if (!DateTime.now().isBefore(date))
                  button(
                    english ? 'Share result' : actionName('followup'),
                    () => reply(b),
                  )
                else
                  txt(
                    "${english ? 'Feedback from' : 'Retour possible le'} ${dateStr(b['followup_at'])}",
                    13,
                    muted,
                  ),
              ],
            ],
          ],
        ),
        padding: 12,
        color: paper,
      ),
    );
  }
}
