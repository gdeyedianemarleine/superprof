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
  '/repetiteur/profil-professionnel': 3,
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

  void openPublicPage() {
    if (entryPath == '/contact') {
      entryPath = '/';
      _afterLoad(contactUs, guarded: false);
      return;
    }
    final category = publicCategories[entryPath];
    if (category == null) return;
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
    final page = dashboardTabs[path];
    if (page != null) {
      showMap = path == '/parent/recherche/carte';
      _afterLoad(() => visit(page));
      return;
    }
    final direct = <String, Future<void> Function()>{
      '/parent/recherche/historique': searchHistory,
      '/parent/recherche/favoris': savedTutors,
      '/parent/paiements/abonnement': openPlans,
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
