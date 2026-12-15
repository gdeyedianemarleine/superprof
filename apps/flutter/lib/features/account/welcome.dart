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
    final media = MediaQuery.of(context);
    final wide = media.size.width >= 920 && media.textScaler.scale(16) <= 20;
    final compact = media.size.height < 500 || media.textScaler.scale(16) > 24;
    final intro = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 16,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            brand,
            badge('Côte d’Ivoire', icon: Icons.place_outlined),
          ],
        ),
        SizedBox(height: wide ? 28 : 16),
        Semantics(
          header: true,
          child: Text(
            tr(
              'Des cours à domicile, près de chez vous',
              'Home tutoring in your neighbourhood',
            ),
            style: TextStyle(
              fontSize: wide ? 40 : 26,
              height: 1.13,
              letterSpacing: -.7,
              color: ink,
              fontWeight: FontWeight.w800,
              fontVariations: const [FontVariation.weight(840)],
            ),
          ),
        ),
        const SizedBox(height: 12),
        txt(
          tr(
            'Indiquez la classe, les matières et votre quartier pour trouver un répétiteur qui se déplace chez vous.',
            'Choose a grade, subjects and neighbourhood to find a tutor who comes to your home.',
          ),
          wide ? 17 : 14,
          muted,
        ),
        if (!compact) ...[space, const Neighbourhood()],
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
      padding: wide ? 32 : 18,
      radius: 24,
    );
    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xfffdfbf4), paper, Color(0xffe1f5ee)],
          ),
        ),
        child: SizedBox.expand(
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: wide ? 40 : 18,
                  vertical: wide ? 40 : 18,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: wide ? 1056 : 480),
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
                          space,
                          actions,
                        ],
                        SizedBox(height: wide ? 40 : 16),
                        languageChoice(),
                        if (registrationAvailable)
                          Wrap(
                            alignment: WrapAlignment.center,
                            children: [
                              TextButton.icon(
                                onPressed: busy ? null : publicSubjects,
                                icon: const Icon(Icons.search),
                                label: Text(
                                  tr('Voir les matières', 'Browse subjects'),
                                ),
                              ),
                              TextButton(
                                onPressed: busy ? null : contactUs,
                                child: const Text('Contact'),
                              ),
                              TextButton(
                                onPressed: busy
                                    ? null
                                    : () => visitorInfo('/a-propos'),
                                child: Text(tr('À propos', 'About')),
                              ),
                              TextButton(
                                onPressed: busy
                                    ? null
                                    : () => visitorInfo('/mot-de-passe-oublie'),
                                child: Text(
                                  tr('Aide à la connexion', 'Sign-in help'),
                                ),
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
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
