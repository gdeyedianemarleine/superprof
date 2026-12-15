part of '../../main.dart';

// Only launch read views. Object selection and sensitive actions stay in the UI.
const adminSections = {
  '/admin/pilotage-general': 'overview',
  '/admin/pilotage-general/nouvelles-inscriptions': 'insights',
  '/admin/repetiteurs': 'users',
  '/admin/repetiteurs/liste': 'users',
  '/admin/parents': 'users',
  '/admin/parents/liste': 'users',
  '/admin/parents/recherche': 'users',
  '/admin/reservations': 'reservations',
  '/admin/reservations/calendrier': 'reservations',
  '/admin/reservations/historique': 'reservations',
  '/admin/pedagogie': 'education',
  '/admin/geolocalisation': 'coverage',
  '/admin/geolocalisation/offre-demande': 'coverage',
  '/admin/finances': 'finance',
  '/admin/finances/rapports': 'insights',
  '/admin/securite-et-support/connexions': 'journal',
};

const publicCategories = {
  '/faq': 'faq',
  '/blog': 'article',
  '/conditions-d-utilisation': 'cgu',
  '/confidentialite': 'privacy',
};

const dashboardTabs = {
  '/parent/compte': 3,
  '/parent/compte/profil': 3,
  '/parent/enfants': 5,
  '/parent/recherche': 0,
  '/parent/recherche/liste': 0,
  '/parent/recherche/carte': 0,
  '/parent/reservation': 1,
  '/parent/reservation/historique': 1,
  '/parent/suivi-cours': 4,
  '/parent/suivi-cours/rapports': 4,
  '/parent/communication': 2,
  '/repetiteur/inscription/profil': 3,
  '/repetiteur/tarifs': 0,
  '/repetiteur/disponibilites': 0,
  '/repetiteur/reservations': 1,
  '/repetiteur/reservations/historique': 1,
  '/repetiteur/seances': 1,
  '/repetiteur/communication': 2,
};

extension Destinations on AppState {
  Future<void> _page(String title, Widget child) async {
    final current = generation;
    final expired = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: SafeArea(child: child),
        ),
      ),
    );
    if (expired == true && mounted && current == generation) {
      await reset();
      api.clearIdentity();
      say('Session terminée. Reconnectez-vous.');
    }
  }

  Future<void> agenda([AgendaView view = AgendaView.month]) async {
    if (staff) return;
    await _page(
      tr('Agenda des cours', 'Lesson calendar'),
      AgendaDesk(api: api, parent: parent, view: view),
    );
  }

  Future<void> homework() async {
    if (staff) return;
    await _page(
      tr('Devoirs et corrections', 'Homework and feedback'),
      HomeworkDesk(api: api, parent: parent),
    );
  }

  Future<void> guardianAccess() async {
    if (parent)
      await _page(
        tr('Partage familial', 'Family sharing'),
        GuardianDesk(api: api),
      );
  }

  Future<void> professionalProfile() async {
    if (teacher)
      await _page(
        tr('Profil professionnel', 'Professional profile'),
        ProfessionalDesk(api: api),
      );
  }

  Future<void> learners([String section = 'list']) async {
    if (teacher)
      await _page(
        tr('Élèves et progression', 'Learner progress'),
        LearnerProgress(api: api, section: section),
      );
  }

  Future<void> assistant([String? task]) async {
    if (!parent && !teacher && role != 'admin') return;
    await _page('Assistant IA', AdvisorDesk(api: api, initialTask: task));
  }

  Future<void> paymentOptions() async {
    if (!parent) return;
    await _page(
      'Moyens de paiement',
      PaymentOptions(
        api: api,
        admin: false,
        onLessons: () => run(() => focusLessons(LessonFocus.payments)),
      ),
    );
  }

  Future<void> tutorInvitations() async {
    if (!parent && !teacher) return;
    await _page('Mes invitations', TutorInvites(api: api, admin: false));
  }

  Future<void> verificationStatus() async {
    if (teacher)
      await _page(
        'Suivi de candidature',
        VerificationMonitor(api: api, admin: false),
      );
  }

  Future<void> careerSection(String section) async {
    if (teacher)
      await _page(
        'Emploi et formation',
        RecruitmentDesk(api: api, teacher: true, initial: section),
      );
  }

  Future<void> studyGoals() async {
    if (parent || teacher)
      await _page(
        tr('Objectifs scolaires', 'Learning goals'),
        StudyGoals(api: api, parent: parent),
      );
  }

  Future<void> curriculum() async {
    if (parent || teacher)
      await _page(
        tr('Référentiel scolaire', 'Curriculum'),
        CurriculumDesk(api: api, admin: false),
      );
  }

  Future<void> teacherGoals() async {
    if (teacher)
      await _page(
        tr('Bilan personnel', 'Personal goals'),
        TeacherGoals(api: api),
      );
  }

  Future<void> whiteboard() async {
    if (teacher)
      await _page(tr('Tableau blanc', 'Whiteboard'), const Whiteboard());
  }

  Future<void> incidents() async {
    if (parent || teacher)
      await _page(
        tr('Signaler un incident', 'Report an incident'),
        IncidentDesk(api: api, admin: false),
      );
  }

  Future<void> reviewDesk() async {
    if (parent || teacher || role == 'support') {
      await _page(
        tr('Avis et réponses', 'Reviews and replies'),
        ReviewDesk(api: api, role: role),
      );
    }
  }

  Future<void> withdrawals({bool pending = false}) async {
    if (teacher) {
      await _page(
        tr('Mes retraits', 'My withdrawals'),
        WithdrawalDesk(
          api: api,
          admin: false,
          initialState: pending ? 'pending' : 'available',
        ),
      );
    }
  }

  Future<void> payoutHistory() async {
    if (teacher) {
      await _page(
        tr('Historique des reversements', 'Payout history'),
        PayoutHistory(api: api, admin: false),
      );
    }
  }

  Future<void> prices() async {
    if (teacher)
      await _page(
        tr('Historique des tarifs', 'Price history'),
        PriceHistory(api: api),
      );
  }

  Future<void> resources({String? category, bool public = false}) async {
    if (!public && me == null) return;
    await _page(
      tr('Ressources', 'Resources'),
      CmsDesk(api: api, reader: true, public: public, category: category),
    );
  }

  Future<void> library() async {
    if (!teacher) return;
    await _page(
      tr('Bibliothèque pédagogique', 'Teaching library'),
      LibraryDesk(api: api),
    );
  }

  Future<void> contactUs() => _page('Contact', ContactForm(api: api));

  Future<void> careers() async {
    if (!teacher && role != 'admin') return;
    await _page(
      tr('Emploi et formation', 'Jobs and training'),
      RecruitmentDesk(api: api, teacher: teacher),
    );
  }

  void _afterLoad(Future<void> Function() action, {bool guarded = true}) {
    final session = generation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || session != generation) return;
      if (guarded) {
        run(action);
      } else {
        action();
      }
    });
  }

  Future<void> publicSubjects() => _page(
    tr('Matières proposées', 'Available subjects'),
    PublicSubjects(api: api),
  );

  void openPublicPage() {
    if (entryPath.length > 1 && entryPath.endsWith('/')) {
      entryPath = entryPath.substring(0, entryPath.length - 1);
    }
    final path = entryPath;
    if (path == '/' || path == '/index.html' || path == '/accueil') {
      entryPath = '/';
      return;
    }
    if (_accountRoutes.contains(path)) {
      entryPath = '/';
      if (me == null) _afterLoad(() => openAccess(path));
      return;
    }
    if (path == '/a-propos' ||
        path == '/mot-de-passe-oublie' ||
        path == '/erreur-404') {
      entryPath = '/';
      _afterLoad(() => visitorInfo(path), guarded: false);
      return;
    }
    if (path == '/profil-public-repetiteur') {
      entryPath = '/';
      final token = Uri.base.queryParameters['fiche'] ?? '';
      _afterLoad(
        () => _page(
          'Profil du répétiteur',
          PublicTutor(api: api, token: token, browse: publicSubjects),
        ),
        guarded: false,
      );
      return;
    }
    if (path == '/article') {
      entryPath = '/';
      final slug = Uri.base.queryParameters['slug'];
      if (slug != null && !RegExp(r'^[a-z0-9_-]{1,90}$').hasMatch(slug)) {
        _afterLoad(() => visitorInfo('/erreur-404'), guarded: false);
      } else {
        _afterLoad(
          () => _page(
            'Article',
            CmsDesk(
              api: api,
              public: true,
              reader: true,
              category: 'article',
              slug: slug,
            ),
          ),
          guarded: false,
        );
      }
      return;
    }
    if (entryPath == '/recherche-publique') {
      entryPath = '/';
      _afterLoad(publicSubjects, guarded: false);
      return;
    }
    if (entryPath == '/contact') {
      entryPath = '/';
      _afterLoad(contactUs, guarded: false);
      return;
    }
    final category = publicCategories[entryPath];
    if (category == null) {
      if (!RegExp(
        r'^/(admin|parent|repetiteur|support|verification)(/|$)',
      ).hasMatch(path)) {
        entryPath = '/';
        _afterLoad(() => visitorInfo('/erreur-404'), guarded: false);
      }
      return;
    }
    entryPath = '/';
    _afterLoad(
      () => resources(category: category, public: true),
      guarded: false,
    );
  }

  void openDestination() {
    openPublicPage();
    final path = entryPath;
    entryPath = '/';
    if (role == 'admin') {
      adminSection = adminSections[path] ?? 'overview';
      if (path == '/admin/parents/abonnements')
        _afterLoad(
          () => _page('Suivi des abonnements', SubscriptionMonitor(api: api)),
          guarded: false,
        );
      if (path == '/admin/finances/factures' ||
          path == '/admin/parents/paiements')
        _afterLoad(openBilling, guarded: false);
      if (path == '/admin/finances/demandes-retrait')
        _afterLoad(
          () => _page(
            'Demandes de retrait',
            WithdrawalDesk(api: api, admin: true),
          ),
          guarded: false,
        );
      if (path == '/admin/finances/historique-reversements')
        _afterLoad(
          () => _page(
            'Historique des reversements',
            PayoutHistory(api: api, admin: true),
          ),
          guarded: false,
        );
      if (path == '/admin/pedagogie/dossiers')
        _afterLoad(
          () => _page('Suivi pédagogique', LearningMonitor(api: api)),
          guarded: false,
        );
      if (path == '/admin/securite-et-support/tickets')
        _afterLoad(
          () => _page('Suivi de l’assistance', SupportMonitor(api: api)),
          guarded: false,
        );
      if (path == '/admin/securite-et-support')
        _afterLoad(
          () => _page('Suivi de l’assistance', SupportMonitor(api: api)),
          guarded: false,
        );
      if (path == '/admin/pedagogie/diagnostics')
        _afterLoad(
          () => _page(
            'Diagnostics pédagogiques',
            LearningMonitor(api: api, section: 'diagnostics'),
          ),
          guarded: false,
        );
      if (path == '/admin/pedagogie/progressions')
        _afterLoad(
          () => _page(
            'Progressions pédagogiques',
            LearningMonitor(api: api, section: 'progress'),
          ),
          guarded: false,
        );
      if (path == '/admin/finances/doubles-paiements')
        _afterLoad(
          () => _page('Paiements en double', DuplicateMonitor(api: api)),
          guarded: false,
        );
      if (path == '/admin/finances/budgets')
        _afterLoad(
          () => _page('Budgets mensuels', FinanceTargets(api: api)),
          guarded: false,
        );
      if (path == '/admin/geolocalisation/carte-nationale')
        _afterLoad(
          () => _page(
            'Carte de couverture',
            CoverageMapDesk(api: api, initialLayer: 'demand'),
          ),
          guarded: false,
        );
      if (path == '/admin/parents/profil-familial')
        _afterLoad(
          () => _page(
            'Dossiers familles',
            AccountRecords(api: api, role: 'parent'),
          ),
          guarded: false,
        );
      if (path == '/admin/repetiteurs/profil-complet')
        _afterLoad(
          () => _page(
            'Dossiers répétiteurs',
            AccountRecords(api: api, role: 'teacher'),
          ),
          guarded: false,
        );
      if (path == '/admin/geolocalisation/carte-agregee-offre')
        _afterLoad(
          () => _page(
            'Offre par zone',
            CoverageMapDesk(api: api, initialLayer: 'supply'),
          ),
          guarded: false,
        );
      if (path == '/admin/geolocalisation/carte-agregee-demande')
        _afterLoad(
          () => _page(
            'Demande par zone',
            CoverageMapDesk(api: api, initialLayer: 'demand'),
          ),
          guarded: false,
        );
      if (path == '/admin/geolocalisation/rapports-anonymises')
        _afterLoad(
          () => _page(
            'Rapport anonymisé',
            CoverageMapDesk(api: api, initialLayer: 'report'),
          ),
          guarded: false,
        );
      if (path == '/admin/repetiteurs/historique-prestations')
        _afterLoad(
          () => _page(
            'Historique des prestations',
            AccountRecords(api: api, role: 'teacher', section: 'services'),
          ),
          guarded: false,
        );
      if (path == '/admin/repetiteurs/historique-modifications')
        _afterLoad(
          () => _page(
            'Historique des modifications',
            AccountRecords(api: api, role: 'teacher', section: 'changes'),
          ),
          guarded: false,
        );
      if (path == '/admin/finances/carte-bancaire')
        _afterLoad(
          () => _page(
            'Moyens de paiement',
            PaymentOptions(api: api, admin: true),
          ),
          guarded: false,
        );
      if (path == '/admin/ia')
        _afterLoad(
          () => _page('Assistant IA', AdvisorDesk(api: api)),
          guarded: false,
        );
      if (path == '/admin/ia/configuration-agents')
        _afterLoad(
          () => _page(
            'Configuration de l’assistant',
            AdvisorDesk(api: api, manage: true),
          ),
          guarded: false,
        );
      if (path == '/admin/reservations/rapports')
        _afterLoad(
          () => _page(
            'Rapport des réservations',
            DemandReport(api: api, section: 'activity'),
          ),
          guarded: false,
        );
      if (path == '/admin/ia/analyse-avis')
        _afterLoad(
          () => _page(
            'Qualité des séances',
            QualityInsights(api: api, initialTab: 'reviews'),
          ),
          guarded: false,
        );
      if (path == '/admin/pedagogie/modeles-rapports')
        _afterLoad(
          () => _page('Modèles de rapports', ReportTemplates(api: api)),
          guarded: false,
        );
      if (path == '/admin/ia/synthese-rapports')
        _afterLoad(
          () => _page(
            'Synthèse des rapports',
            QualityInsights(api: api, initialTab: 'reports'),
          ),
          guarded: false,
        );
      if (path == '/admin/ia/rapports-activite')
        _afterLoad(
          () => _page(
            'Rapport d’activité',
            DemandReport(api: api, section: 'activity'),
          ),
          guarded: false,
        );
      if (path == '/admin/ia/prevision-demande')
        _afterLoad(
          () => _page(
            'Prévision de la demande',
            DemandReport(api: api, section: 'forecast'),
          ),
          guarded: false,
        );
      if (path == '/admin/reservations/demandes')
        _afterLoad(
          () => _page(
            'Demandes de réservation',
            DemandReport(api: api, section: 'requests'),
          ),
          guarded: false,
        );
      if (path == '/admin/repetiteurs/validation-candidature')
        _afterLoad(
          () => _page(
            'Suivi des candidatures',
            VerificationMonitor(api: api, admin: true),
          ),
          guarded: false,
        );
      if (path == '/admin/repetiteurs/creation')
        _afterLoad(
          () => _page(
            'Inviter un répétiteur',
            TutorInvites(api: api, admin: true),
          ),
          guarded: false,
        );
      if (path == '/admin/repetiteurs/modification')
        _afterLoad(
          () => _page(
            'Proposer une modification',
            TutorInvites(api: api, admin: true, edit: true),
          ),
          guarded: false,
        );
      if (path == '/admin/marketing/desabonnement')
        _afterLoad(
          () => _page('Désabonnements', MarketingOptouts(api: api)),
          guarded: false,
        );
      if (path == '/admin/recrutement/validation-annonces')
        _afterLoad(
          () => _page(
            'Validation des annonces',
            RecruitmentDesk(api: api, initial: 'validation'),
          ),
          guarded: false,
        );
      if (path == '/admin/recrutement/candidatures')
        _afterLoad(
          () => _page(
            'Candidatures',
            RecruitmentDesk(api: api, initial: 'applications'),
          ),
          guarded: false,
        );
      if (path == '/admin/recrutement/recherche-candidats')
        _afterLoad(
          () => _page(
            'Recherche de candidats',
            RecruitmentDesk(api: api, initial: 'candidates'),
          ),
          guarded: false,
        );
      if (path == '/admin/finances/charges')
        _afterLoad(
          () => _page('Journal des charges', CostLedger(api: api)),
          guarded: false,
        );
      if (path == '/admin/pedagogie/programmes')
        _afterLoad(
          () => _page(
            'Référentiel scolaire',
            CurriculumDesk(api: api, admin: true),
          ),
          guarded: false,
        );
      if (path == '/admin/securite-et-support/incidents')
        _afterLoad(
          () => _page(
            'Signalements confidentiels',
            IncidentDesk(api: api, admin: true),
          ),
          guarded: false,
        );
      if (path == '/admin/finances/supervision')
        _afterLoad(
          () => _page('Supervision financière', FinanceMonitor(api: api)),
          guarded: false,
        );
      if (path == '/admin/finances/validation-reversement')
        _afterLoad(
          () => _page('Reversements et commissions', PayoutDesk(api: api)),
          guarded: false,
        );
      if (path == '/admin/finances/controle')
        _afterLoad(
          () => _page('Contrôle des paiements', PaymentReview(api: api)),
          guarded: false,
        );
      if (path == '/admin/securite-et-support/configuration')
        _afterLoad(
          () => _page('État de la plateforme', PlatformStatus(api: api)),
          guarded: false,
        );
      if (path == '/admin/parents/remboursements' ||
          path == '/admin/finances/remboursements')
        _afterLoad(
          () =>
              _page('Remboursements des abonnements', PlanRefundDesk(api: api)),
          guarded: false,
        );
      if (path == '/admin/abonnements') _afterLoad(openPlans, guarded: false);
      if (path == '/admin/marketing' ||
          path == '/admin/marketing/calendrier-editorial')
        _afterLoad(openCampaigns, guarded: false);
      if (path == '/admin/cms')
        _afterLoad(
          () => _page('Publication', CmsDesk(api: api)),
          guarded: false,
        );
      if (path == '/admin/recrutement') _afterLoad(careers, guarded: false);
      return;
    }
    if (!(teacher && path.startsWith('/repetiteur/') ||
        parent && path.startsWith('/parent/')))
      return;
    final focus = const {
      '/parent/reservation/devis': LessonFocus.quotes,
      '/parent/reservation/modification': LessonFocus.reschedule,
      '/parent/paiements/seance': LessonFocus.payments,
      '/parent/communication/ticket': LessonFocus.help,
      '/parent/communication/suivi-ticket': LessonFocus.tickets,
      '/repetiteur/reservations/devis': LessonFocus.quotes,
      '/repetiteur/seances/otp-debut': LessonFocus.start,
      '/repetiteur/seances/rapport-parent': LessonFocus.reports,
      '/repetiteur/revenus/paiement-manquant': LessonFocus.unpaid,
    }[path];
    if (focus != null) {
      _afterLoad(() => focusLessons(focus));
      return;
    }
    final page = dashboardTabs[path];
    if (page != null) {
      showMap = path == '/parent/recherche/carte';
      _afterLoad(() => visit(page));
      return;
    }
    final direct = <String, Future<void> Function()>{
      '/repetiteur/revenus/retrait': withdrawals,
      '/repetiteur/revenus/statut-retrait': () => withdrawals(pending: true),
      '/repetiteur/revenus/historique': payoutHistory,
      '/repetiteur/communication/avis': reviewDesk,
      '/repetiteur/communication/reponse-avis': reviewDesk,
      '/parent/communication/avis-verifie': reviewDesk,
      '/parent/geolocalisation': openLocations,
      '/parent/geolocalisation/carte': () => openLocations(map: true),
      '/parent/geolocalisation/favoris-adresses': () =>
          openLocations(favorites: true),
      '/repetiteur/eleves/liste-attribuee': learners,
      '/repetiteur/eleves/diagnostic': () => learners('diagnostics'),
      '/repetiteur/eleves/rapport-mensuel': () => learners('monthly'),
      '/parent/paiements/carte': paymentOptions,
      '/parent/ia-parent': assistant,
      '/parent/ia-parent/recherche': () => assistant('search'),
      '/parent/ia-parent/budget': () => assistant('budget'),
      '/repetiteur/ia-pedagogique': assistant,
      '/repetiteur/ia-pedagogique/rapports': () => assistant('report'),
      '/repetiteur/ia-pedagogique/planning': () => assistant('planning'),
      '/repetiteur/inscription/suivi-validation': verificationStatus,
      '/repetiteur/outils-pedagogiques/hors-connexion': library,
      '/repetiteur/emploi-et-formation/candidature': () =>
          careerSection('jobs'),
      '/repetiteur/emploi-et-formation/favoris': () =>
          careerSection('favorites'),
      '/repetiteur/emploi-et-formation/progression-formation': () =>
          careerSection('progress'),
      '/repetiteur/emploi-et-formation/abonnement': () =>
          careerSection('subscription'),
      '/parent/profils': openTutorProfiles,
      '/parent/profils/avis-verifies': () =>
          openTutorProfiles(reviewsOnly: true),
      '/repetiteur/eleves/objectifs': studyGoals,
      '/parent/suivi-cours/objectifs': studyGoals,
      '/parent/programmes': curriculum,
      '/repetiteur/programmes': curriculum,
      '/repetiteur/revenus/bilan': teacherGoals,
      '/repetiteur/outils-pedagogiques/tableau-blanc': whiteboard,
      '/repetiteur/communication/incidents': incidents,
      '/parent/communication/incidents': incidents,
      '/parent/enfants/partage': guardianAccess,
      '/parent/reservation/calendrier': agenda,
      '/parent/suivi-cours/calendrier': agenda,
      '/parent/suivi-cours/prochaines-seances': () =>
          agenda(AgendaView.upcoming),
      '/parent/suivi-cours/historique': () => agenda(AgendaView.history),
      '/parent/suivi-cours/devoirs': homework,
      '/repetiteur/seances/planning': agenda,
      '/repetiteur/seances/historique': () => agenda(AgendaView.history),
      '/repetiteur/disponibilites/calendrier-externe': agenda,
      '/repetiteur/eleves/historique-seances': () => agenda(AgendaView.history),
      '/repetiteur/eleves/devoirs': homework,
      '/repetiteur/profil-professionnel': professionalProfile,
      '/repetiteur/profil-professionnel/historique-professionnel':
          professionalProfile,
      '/repetiteur/tarifs/historique': prices,
      '/parent/recherche/historique': searchHistory,
      '/parent/recherche/favoris': savedTutors,
      '/parent/paiements/abonnement': openPlans,
      '/parent/paiements/heures': openAllowance,
      '/parent/paiements/remboursement': openPlanRefunds,
      '/parent/paiements/suivi-remboursement': openPlanRefunds,
      '/parent/paiements/facture': openBilling,
      '/parent/paiements/historique': openBilling,
      '/parent/paiements': openBilling,
      '/parent/annonces': openCampaigns,
      '/repetiteur/annonces': openCampaigns,
      '/repetiteur/outils-pedagogiques': library,
      '/repetiteur/outils-pedagogiques/bibliotheque-cours': library,
      '/repetiteur/emploi-et-formation': careers,
    }[path];
    if (direct != null) {
      _afterLoad(direct, guarded: false);
      return;
    }
    final action = <String, Future<void> Function()>{
      '/parent/enfants/historique': learnerDetails,
      '/parent/paiements/budget': familyBudget,
      '/parent/paiements/alerte-budget': familyBudget,
      '/parent/resultats': schoolResults,
      '/parent/resultats/historique-annuel': schoolResults,
      '/repetiteur/eleves': schoolResults,
      '/repetiteur/revenus': showRevenue,
    }[path];
    if (action != null) _afterLoad(action);
  }
}
