part of '../../main.dart';

const _accountRoutes = {
  '/inscription',
  '/connexion',
  '/verification-otp',
  '/parent/compte/otp',
  '/parent/compte/connexion',
  '/repetiteur/inscription',
  '/repetiteur/inscription/otp',
  '/repetiteur/inscription/connexion',
};

extension VisitorScreens on AppState {
  Future<void> openAccess(String path) async {
    if (me != null || !registrationAvailable) return;
    final resume = path.endsWith('/otp') || path == '/verification-otp';
    final registering = path.endsWith('/inscription');
    String? selected = path.startsWith('/parent/')
        ? 'parent'
        : path.startsWith('/repetiteur/')
        ? 'teacher'
        : null;
    if (selected == null) {
      final roles = {
        tr('Parent d’élève', 'Parent'): 'parent',
        tr('Répétiteur', 'Tutor'): 'teacher',
      };
      final result = await choose(
        resume
            ? tr('Code déjà reçu', 'Code already received')
            : registering
            ? tr('Créer mon compte', 'Create my account')
            : tr('Me connecter', 'Sign in'),
        roles.keys.toList(),
      );
      selected = roles[result];
    }
    if (selected != null && mounted && me == null) {
      await signIn(selected, resume: resume);
    }
  }

  Future<void> visitorInfo(String path) async {
    final missing = path == '/erreur-404';
    final recovery = path == '/mot-de-passe-oublie';
    final title = missing
        ? tr('Page introuvable', 'Page not found')
        : recovery
        ? tr('Aide à la connexion', 'Sign-in help')
        : tr('À propos', 'About');
    await _page(
      title,
      Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 690),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Align(alignment: Alignment.centerLeft, child: brand),
              space,
              panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(
                      missing
                          ? Icons.explore_off_outlined
                          : recovery
                          ? Icons.sms_outlined
                          : Icons.school_outlined,
                      color: green,
                      size: 40,
                    ),
                    space,
                    bold(
                      missing
                          ? '404'
                          : recovery
                          ? tr(
                              'Un code par SMS suffit',
                              'Sign in with an SMS code',
                            )
                          : tr(
                              'Des cours à domicile en Côte d’Ivoire',
                              'Home tutoring in Côte d’Ivoire',
                            ),
                      22,
                    ),
                    gap,
                    txt(
                      missing
                          ? tr(
                              'Cette page a changé d’adresse ou n’existe plus.',
                              'This page has moved or no longer exists.',
                            )
                          : recovery
                          ? tr(
                              'MINPROF utilise un code à usage unique. Utilisez le numéro associé au compte et saisissez le dernier code reçu. Gardez ce code secret, même avec l’assistance.',
                              'MINPROF uses a one-time code. Use the phone number on your account and the latest code you received. Never share the code, even with support.',
                            )
                          : tr(
                              'MINPROF met en relation les familles et les répétiteurs. Les matières et le niveau guident la recherche. La proximité aide à départager les profils.',
                              'MINPROF connects families with tutors. Search by subject and grade, then compare nearby tutors.',
                            ),
                      15,
                      muted,
                    ),
                    if (!missing) ...[
                      space,
                      bold(
                        recovery
                            ? tr(
                                'Numéro inaccessible ?',
                                'Lost access to your number?',
                              )
                            : tr(
                                'Vos coordonnées restent privées',
                                'Your contact details stay private',
                              ),
                      ),
                      gap,
                      txt(
                        recovery
                            ? tr(
                                'Contactez votre opérateur pour récupérer votre ligne. Pour toute autre difficulté, écrivez à notre équipe sans joindre de code.',
                                'Contact your carrier to recover your line. For other issues, contact our team without sharing your code.',
                              )
                            : tr(
                                'Avant l’accord des deux parties, les coordonnées personnelles restent masquées. Les cours à distance nécessitent une demande du parent.',
                                'Personal details are hidden until both parties agree. Remote lessons require a parent request.',
                              ),
                        15,
                        muted,
                      ),
                    ],
                  ],
                ),
              ),
              space,
              if (recovery && me == null) ...[
                button(tr('Demander un code', 'Request a code'), () {
                  Navigator.pop(context);
                  run(() => openAccess('/connexion'));
                }),
                gap,
                button(tr('J’ai déjà un code', 'I have a code'), () {
                  Navigator.pop(context);
                  run(() => openAccess('/verification-otp'));
                }, secondary: true),
              ] else if (!missing)
                button(
                  tr('Explorer les matières', 'Browse subjects'),
                  publicSubjects,
                  icon: Icons.search,
                ),
              if (missing)
                button(
                  me == null
                      ? tr('Retour à l’accueil', 'Home')
                      : tr('Mon espace', 'My dashboard'),
                  () => Navigator.pop(context),
                ),
              gap,
              TextButton(
                onPressed: contactUs,
                child: Text(tr('Contacter MINPROF', 'Contact MINPROF')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
