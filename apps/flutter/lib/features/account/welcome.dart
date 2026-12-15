part of '../../main.dart';

extension WelcomeScreen on AppState {
  Future<void> staffLogin() async {
    final roles = {
      tr('Administration', 'Administration'): 'admin',
      tr('Assistance', 'Support'): 'support',
      tr('Vérification', 'Verification'): 'verifier',
    };
    final label = await choose(
      tr('Accès du personnel', 'Staff access'),
      roles.keys.toList(),
    );
    if (label != null && mounted) await signIn(roles[label]!);
  }

  Widget welcome() {
    final intro = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        brand,
        const SizedBox(height: 32),
        badge('Côte d’Ivoire', icon: Icons.place_outlined),
        space,
        bold(
          tr(
            'Des cours à domicile, près de chez vous',
            'Home tutoring in your neighbourhood',
          ),
          30,
        ),
        space,
        txt(
          tr(
            'Choisissez les matières et la classe de votre enfant. Retrouvez les répétiteurs qui se déplacent dans votre quartier.',
            'Choose your child’s subjects and grade. Find tutors who can visit your neighbourhood.',
          ),
          16,
          muted,
        ),
      ],
    );
    final actions = panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (registrationAvailable) ...[
            if (problem.isNotEmpty) ...[txt(problem), gap],
            bold(tr('Inscription ou connexion', 'Sign up or sign in'), 21),
            gap,
            txt(
              tr(
                'Choisissez votre rôle pour recevoir un code par SMS.',
                'Select your role to receive a code by SMS.',
              ),
              14,
              muted,
            ),
            space,
            button(
              tr('Trouver un répétiteur', 'Find a tutor'),
              busy ? null : () => run(() => signIn('parent')),
              icon: Icons.search,
            ),
            gap,
            button(
              tr('Donner des cours', 'Become a tutor'),
              busy ? null : () => run(() => signIn('teacher')),
              secondary: true,
              icon: Icons.school_outlined,
            ),
            if (kIsWeb) ...[
              gap,
              TextButton(
                onPressed: busy ? null : () => run(staffLogin),
                child: Text(tr('Espace du personnel', 'Staff access')),
              ),
            ],
          ] else ...[
            bold(
              tr('Accès momentanément fermé', 'Access temporarily closed'),
              20,
            ),
            gap,
            Semantics(
              liveRegion: true,
              child: txt(
                problem.isEmpty
                    ? tr(
                        'Vous pourrez créer votre compte dès l’ouverture du service.',
                        'You can create an account when the service opens.',
                      )
                    : problem,
                15,
                muted,
              ),
            ),
            space,
            button(
              tr('Vérifier la disponibilité', 'Check availability'),
              busy ? null : () => run(() => boot(retry: true)),
              icon: Icons.refresh,
            ),
          ],
          if (busy && !registrationAvailable) ...[
            gap,
            const LinearProgressIndicator(),
          ],
        ],
      ),
    );
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: LayoutBuilder(
              builder: (context, c) {
                final wide =
                    c.maxWidth >= 860 &&
                    MediaQuery.textScalerOf(context).scale(16) <= 20;
                return Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: wide ? 970 : 464),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (wide)
                          Row(
                            children: [
                              Expanded(child: intro),
                              const SizedBox(width: 64),
                              Expanded(child: actions),
                            ],
                          )
                        else ...[
                          intro,
                          const SizedBox(height: 24),
                          actions,
                        ],
                        space,
                        languageChoice(),
                        if (registrationAvailable)
                          Wrap(
                            alignment: WrapAlignment.center,
                            children: [
                              TextButton(
                                onPressed: busy ? null : contactUs,
                                child: const Text('Contact'),
                              ),
                              for (final link in [
                                ('faq', 'FAQ'),
                                ('article', 'Blog'),
                                ('cgu', tr('Conditions', 'Terms')),
                                ('privacy', tr('Confidentialité', 'Privacy')),
                              ])
                                TextButton(
                                  onPressed: busy
                                      ? null
                                      : () => resources(
                                          category: link.$1,
                                          public: true,
                                        ),
                                  child: Text(link.$2),
                                ),
                            ],
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
