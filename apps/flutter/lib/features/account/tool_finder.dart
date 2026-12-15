part of '../../main.dart';

typedef _Tool = ({
  String label,
  String keywords,
  IconData icon,
  Future<void> Function() open,
});

String _simplify(String input) => input
    .toLowerCase()
    .replaceAll(RegExp('[éèêë]'), 'e')
    .replaceAll(RegExp('[àâä]'), 'a')
    .replaceAll(RegExp('[ïî]'), 'i')
    .replaceAll(RegExp('[ôö]'), 'o')
    .replaceAll(RegExp('[ùûü]'), 'u')
    .replaceAll('ç', 'c')
    .trim();

extension ToolFinder on AppState {
  Future<void> openPlanRefunds() async {
    if (!parent) return;
    await _page(
      tr('Remboursements', 'Refunds'),
      PlanRefundDesk(api: api, history: true),
    );
  }

  Future<void> openAllowance() async {
    if (!parent) return;
    await _page(
      tr('Heures incluses', 'Included hours'),
      AllowanceDesk(api: api),
    );
  }

  Future<void> openBilling() async {
    if (!parent && role != 'admin') return;
    await _page(
      tr('Reçus et avoirs', 'Receipts and credits'),
      BillingDesk(api: api, admin: role == 'admin'),
    );
  }

  Future<void> openPlans() async {
    if (!parent && role != 'admin') return;
    await _page(
      tr('Formules et abonnements', 'Plans and subscriptions'),
      PlanDesk(api: api, admin: role == 'admin'),
    );
  }

  Future<void> openCampaigns() async {
    if (!parent && !teacher && role != 'admin') return;
    await _page(
      role == 'admin'
          ? 'Campagnes'
          : tr('Annonces et préférences', 'Announcements and preferences'),
      CampaignDesk(api: api, admin: role == 'admin'),
    );
  }

  Future<void> findTool() async {
    if (!mounted ||
        busy ||
        staff ||
        me == null ||
        ModalRoute.of(context)?.isCurrent != true)
      return;
    final current = generation;
    final tools = <_Tool>[
      for (final i in [5, 0, 1, 2, 4, 3])
        (
          label: labels[i],
          keywords: switch (i) {
            0 =>
              parent
                  ? 'recherche matiere cours quartier carte distance'
                  : 'offres tarif planning gps',
            1 => 'reservation',
            2 => 'messagerie discussion',
            3 => 'profil reglages parametres',
            4 => 'progression rapport',
            _ => 'tableau de bord',
          },
          icon: icons[i],
          open: () => run(() => visit(i)),
        ),
      for (final focus in LessonFocus.values.where((e) => e.forRole(parent)))
        (
          label: english ? focus.en : focus.fr,
          keywords: switch (focus) {
            LessonFocus.help ||
            LessonFocus.tickets => 'litige assistance support réclamation',
            LessonFocus.unpaid => 'revenus paiement manquant',
            _ => 'séances',
          },
          icon: Icons.event_note_outlined,
          open: () => run(() => focusLessons(focus)),
        ),
      if (parent) ...[
        (
          label: tr('Partage familial', 'Family sharing'),
          keywords: 'responsable famille invitation delegation',
          icon: Icons.family_restroom,
          open: guardianAccess,
        ),
        (
          label: 'Profils compatibles',
          keywords: 'comparer avis vérifiés répétiteurs',
          icon: Icons.compare_arrows,
          open: openTutorProfiles,
        ),
        (
          label: tr('Mes lieux de cours', 'Lesson locations'),
          keywords:
              'geolocalisation gps adresses favorites carte commune quartier',
          icon: Icons.place_outlined,
          open: openLocations,
        ),
        (
          label: tr('Dossiers des enfants', 'Learner records'),
          keywords: 'eleve famille classe',
          icon: Icons.folder_shared_outlined,
          open: () => run(learnerDetails),
        ),
        (
          label: tr('Moyens de paiement', 'Payment methods'),
          keywords: 'mobile money Jèko carte bancaire',
          icon: Icons.credit_card,
          open: paymentOptions,
        ),
        (
          label: tr('Budget et dépenses', 'Budget and spending'),
          keywords: 'argent paiement recu depense',
          icon: Icons.savings_outlined,
          open: () => run(familyBudget),
        ),
        (
          label: tr('Favoris', 'Favourites'),
          keywords: 'repetiteur selection',
          icon: Icons.favorite_outline,
          open: savedTutors,
        ),
        (
          label: tr('Recherches récentes', 'Recent searches'),
          keywords: 'historique',
          icon: Icons.history,
          open: searchHistory,
        ),
        (
          label: tr('Forfaits de suivi', 'Lesson packages'),
          keywords: 'cours',
          icon: Icons.inventory_2_outlined,
          open: packages,
        ),
        (
          label: tr('Remboursements des abonnements', 'Subscription refunds'),
          keywords: 'versement avoir suivi demande',
          icon: Icons.currency_exchange,
          open: openPlanRefunds,
        ),
        (
          label: tr('Heures incluses', 'Included hours'),
          keywords: 'solde minutes abonnement forfait décompte',
          icon: Icons.timer_outlined,
          open: openAllowance,
        ),
        (
          label: tr('Reçus et avoirs', 'Receipts and credits'),
          keywords: 'facturation facture paiement PDF historique remboursement',
          icon: Icons.receipt_long_outlined,
          open: openBilling,
        ),
        (
          label: tr('Formules et abonnements', 'Plans and subscriptions'),
          keywords: 'prix essai devis',
          icon: Icons.card_membership,
          open: openPlans,
        ),
      ],
      if (teacher) ...[
        (
          label: 'Suivi de candidature',
          keywords: 'validation verification profil',
          icon: Icons.verified_outlined,
          open: verificationStatus,
        ),
        (
          label: tr('Élèves et progression', 'Learner progress'),
          keywords: 'liste attribuee eleve diagnostic rapport mensuel',
          icon: Icons.school_outlined,
          open: learners,
        ),
        (
          label: tr('Bilan personnel', 'Personal goals'),
          keywords: 'frais gains objectifs assiduité',
          icon: Icons.query_stats,
          open: teacherGoals,
        ),
        (
          label: tr('Tableau blanc', 'Whiteboard'),
          keywords: 'dessin schéma formule',
          icon: Icons.draw_outlined,
          open: whiteboard,
        ),
        (
          label: tr('Profil professionnel', 'Professional profile'),
          keywords: 'experience diplome parcours',
          icon: Icons.badge_outlined,
          open: professionalProfile,
        ),
        (
          label: tr('Historique des tarifs', 'Price history'),
          keywords: 'prix montant offres',
          icon: Icons.price_change_outlined,
          open: prices,
        ),
        (
          label: tr('Bibliothèque pédagogique', 'Teaching library'),
          keywords: 'qcm exercices cours',
          icon: Icons.library_books_outlined,
          open: library,
        ),
        (
          label: tr('Emploi et formation', 'Jobs and training'),
          keywords: 'candidature recrutement',
          icon: Icons.work_outline,
          open: careers,
        ),
        (
          label: tr('Demandes de retrait', 'Withdrawal requests'),
          keywords: 'statut paiement solde',
          icon: Icons.account_balance_wallet_outlined,
          open: withdrawals,
        ),
        (
          label: tr('Historique des reversements', 'Payout history'),
          keywords: 'revenus commission export',
          icon: Icons.receipt_long_outlined,
          open: payoutHistory,
        ),
        (
          label: tr('Reversements', 'Payouts'),
          keywords: 'revenus gains argent',
          icon: Icons.payments_outlined,
          open: () => run(showRevenue),
        ),
      ],
      (
        label: 'Mes invitations',
        keywords: 'candidature enseignant modification',
        icon: Icons.mark_email_unread_outlined,
        open: tutorInvitations,
      ),
      (
        label: tr('Référentiel scolaire', 'Curriculum'),
        keywords: 'ecole programme examens',
        icon: Icons.menu_book_outlined,
        open: curriculum,
      ),
      (
        label: tr('Objectifs scolaires', 'Learning goals'),
        keywords: 'progression bilans élève',
        icon: Icons.track_changes,
        open: studyGoals,
      ),
      (
        label: tr('Signaler un incident', 'Report an incident'),
        keywords: 'sécurité cours protection mineur assistance signalement',
        icon: Icons.health_and_safety_outlined,
        open: incidents,
      ),
      (
        label: tr('Assistant IA', 'AI assistant'),
        keywords: 'pedagogie brouillon révision planning rapport',
        icon: Icons.auto_awesome_outlined,
        open: assistant,
      ),
      (
        label: tr('Avis et réponses', 'Reviews and replies'),
        keywords: 'notation evaluation',
        icon: Icons.reviews_outlined,
        open: reviewDesk,
      ),
      (
        label: tr('Agenda des cours', 'Lesson calendar'),
        keywords: 'calendrier planning heures rappels ics',
        icon: Icons.calendar_month_outlined,
        open: agenda,
      ),
      (
        label: tr('Devoirs et corrections', 'Homework and feedback'),
        keywords: 'exercices suivi retard',
        icon: Icons.assignment_outlined,
        open: homework,
      ),
      (
        label: tr('Résultats scolaires', 'School results'),
        keywords: 'notes bulletin examens',
        icon: Icons.school_outlined,
        open: () => run(schoolResults),
      ),
      (
        label: tr('Annonces et préférences', 'Announcements and preferences'),
        keywords: 'newsletter marketing desabonnement',
        icon: Icons.campaign_outlined,
        open: openCampaigns,
      ),
      (
        label: tr('Ressources', 'Resources'),
        keywords: 'faq blog aide articles',
        icon: Icons.menu_book_outlined,
        open: () => resources(),
      ),
      (
        label: 'Notifications',
        keywords: 'alertes',
        icon: Icons.notifications_none,
        open: () => run(alerts),
      ),
      (
        label: tr('Sessions ouvertes', 'Active sessions'),
        keywords: 'appareil securite',
        icon: Icons.devices,
        open: () => run(sessionsPanel),
      ),
      (
        label: tr('Données personnelles', 'Personal data'),
        keywords: 'confidentialite droits copie',
        icon: Icons.security,
        open: () => run(privacyPanel),
      ),
    ];
    final chosen = await showDialog<_Tool>(
      context: context,
      builder: (_) => _ToolDialog(tools, english),
    );
    if (mounted && current == generation && chosen != null && !busy)
      await chosen.open();
  }
}

class _ToolDialog extends StatefulWidget {
  final List<_Tool> options;
  final bool english;
  const _ToolDialog(this.options, this.english);
  @override
  State<_ToolDialog> createState() => _ToolDialogState();
}

class _ToolDialogState extends State<_ToolDialog> {
  String query = '';
  List<_Tool> matching(String value) {
    final terms = _simplify(value).split(RegExp(r'\s+'));
    return widget.options.where((item) {
      final text = _simplify('${item.label} ${item.keywords}');
      return terms.every(text.contains);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final list = matching(query);
    final english = widget.english;
    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.all(12),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540, maxHeight: 560),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: english ? 'Find a tool' : 'Chercher un outil',
                        prefixIcon: const Icon(Icons.search),
                      ),
                      onChanged: (value) => setState(() => query = value),
                      onSubmitted: (value) {
                        final selected = matching(value).firstOrNull;
                        if (selected != null) Navigator.pop(context, selected);
                      },
                    ),
                  ),
                  IconButton(
                    tooltip: english ? 'Close' : 'Fermer',
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: line),
            Expanded(
              child: list.isEmpty
                  ? SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: Semantics(
                        liveRegion: true,
                        child: txt(
                          english
                              ? 'No results. Try a different word.'
                              : 'Aucun outil trouvé. Essayez un autre mot.',
                        ),
                      ),
                    )
                  : ListView.builder(
                      key: ValueKey(query),
                      itemCount: list.length,
                      itemBuilder: (context, i) {
                        final item = list[i];
                        return ListTile(
                          leading: Icon(item.icon, color: green),
                          title: Text(item.label),
                          trailing: const Icon(
                            Icons.chevron_right,
                            color: muted,
                          ),
                          onTap: () => Navigator.pop(context, item),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
