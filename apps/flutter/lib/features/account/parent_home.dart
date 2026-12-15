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
    await api.call("household/learners/${learner['id']}", updated, 'PUT');
    if (session != generation || !mounted) return;
    if (learner['grade'] != updated['grade']) feed.selectedSubjects.clear();
    await load();
    if (session == generation)
      say(tr('Fiche mise à jour.', 'Learner updated.'));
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
          bold(tr('Mes enfants', 'My children'), 20),
          gap,
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final c in children)
                ChoiceChip(
                  label: Text("${c['nickname']} · ${c['grade']}"),
                  selected: c['id'] == learner?['id'],
                  onSelected: busy
                      ? null
                      : (_) => change(() {
                          if (child?['id'] != c['id'])
                            feed.selectedSubjects.clear();
                          child = c;
                        }),
                ),
              ActionChip(
                avatar: const Icon(Icons.add, size: 18),
                label: Text(addChild),
                onPressed: () => run(newChild),
              ),
            ],
          ),
          if (learner == null) ...[
            gap,
            txt(
              tr(
                'Ajoutez un surnom et une classe pour personnaliser la recherche.',
                'Add a nickname and grade to personalise your search.',
              ),
              14,
              muted,
            ),
          ] else ...[
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: Text(tr('Modifier la fiche', 'Edit learner')),
                onPressed: busy ? null : () => run(() => editLearner(learner)),
              ),
            ),
            if ((learner['goal'] ?? '') != '') ...[
              space,
              bold(tr('Objectif', 'Goal'), 14, green),
              txt(learner['goal']),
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
          bold(tr('Prochain cours', 'Next lesson'), 20),
          space,
          if (upcoming.isNotEmpty)
            reservation(upcoming.first)
          else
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
          bold(tr('Carnet de suivi', 'Learning journal'), 20),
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

    final shortcuts = panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          bold(tr('Accès rapides', 'Quick links'), 20),
          gap,
          for (final entry in <(IconData, String, VoidCallback)>[
            (
              Icons.folder_shared_outlined,
              tr('Dossiers des enfants', 'Learner records'),
              () => run(learnerDetails),
            ),
            (
              Icons.history,
              tr('Recherches récentes', 'Recent searches'),
              searchHistory,
            ),
            (
              Icons.school_outlined,
              tr('Résultats scolaires', 'School results'),
              () => run(schoolResults),
            ),
            (
              Icons.savings_outlined,
              tr('Budget et dépenses', 'Budget and spending'),
              () => run(familyBudget),
            ),
            (
              Icons.menu_book_outlined,
              tr('Ressources', 'Resources'),
              () => resources(),
            ),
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
              Icons.inventory_2_outlined,
              tr('Forfaits de suivi', 'Lesson packages'),
              packages,
            ),
            (
              Icons.manage_accounts_outlined,
              tr('Gérer mon compte', 'Manage account'),
              () => go(3),
            ),
          ])
            TextButton(
              onPressed: entry.$3,
              child: Row(
                children: [
                  Icon(entry.$1),
                  space,
                  Expanded(child: Text(entry.$2)),
                  const Icon(Icons.chevron_right, size: 18),
                ],
              ),
            ),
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
            size.maxWidth >= 850 &&
            MediaQuery.textScalerOf(context).scale(16) < 24;
        return RefreshIndicator(
          onRefresh: () => run(load),
          child: ListView(
            key: const PageStorageKey('parent-home'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.all(wide ? 28 : 16),
            children: [
              Row(
                children: [
                  Expanded(
                    child: bold(tr('Espace famille', 'Family space'), 26),
                  ),
                  IconButton(
                    tooltip: tr('Actualiser', 'Refresh'),
                    onPressed: () => run(load),
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              space,
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: stack([family, space, shortcuts])),
                    space,
                    Expanded(
                      child: stack([
                        if (learner != null) ...[schedule, space],
                        progress,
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
