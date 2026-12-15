part of '../../main.dart';

extension AccountView on AppState {
  String roleName() =>
      {
        'parent': 'Parent',
        'teacher': 'Répétiteur',
        'support': 'Assistance',
        'verifier': 'Vérification',
        'admin': 'Administration',
      }[role] ??
      '';
  Future<void> switcher() async {
    final view = tr('Mon compte', 'My account');
    final exit = tr('Se déconnecter', 'Sign out');
    final v = await choose(tr('Compte', 'Account'), [view, exit]);
    if (!mounted || v == null) return;
    if (v == view) {
      await run(() => visit(staff ? 1 : 3));
    } else if (v == exit) {
      await run(signOut);
    }
  }

  Future<void> signOut() async {
    await stopGps();
    try {
      await api.call('auth/logout', {});
    } on SessionExpired {
      // La session a déjà été révoquée.
    } catch (_) {
      throw 'Déconnexion serveur non confirmée. Vérifiez votre connexion et réessayez avant de quitter cet appareil.';
    }
    await reset();
    api.clearIdentity();
  }

  Future<void> signIn(String role, {bool resume = false}) async {
    final d = await form(
      tr('Accès par téléphone', 'Phone sign-in'),
      {'phone': 'Téléphone (+225)'},
      action: resume
          ? tr('Saisir mon code', 'Enter my code')
          : tr('Demander un code', 'Request a code'),
      note: resume
          ? tr(
              'Indiquez le numéro qui a reçu le code. Aucun nouveau SMS ne sera envoyé.',
              'Enter the number that received your code. No new SMS will be sent.',
            )
          : !['teacher', 'parent'].contains(role)
          ? 'Cet accès est réservé aux membres du personnel habilités. Saisissez votre numéro professionnel.'
          : tr(
              'Saisissez votre numéro ivoirien. Un code à usage unique sera envoyé par SMS. Lors de votre première connexion, votre compte sera créé après vérification.',
              'Enter your Ivorian phone number. We will send a one-time SMS code. New accounts are created after verification.',
            ),
    );
    if (d == null) return;
    var phone = (d['phone'] as String).replaceAll(RegExp(r'[ .-]'), '');
    if (phone.length == 10) phone = '+225$phone';
    if (!RegExp(r'^\+2250[157]\d{8}$').hasMatch(phone))
      throw 'Entrez 10 chiffres commençant par 01, 05 ou 07.';
    d['phone'] = phone;
    if (!resume) requireSms(await api.call('auth/challenges', d));
    if (!mounted) return;
    final pin = await form(
      tr('Code de vérification', 'Verification code'),
      {'code': tr('Code à 6 chiffres', '6-digit code')},
      note: tr(
        'Saisissez le code reçu par SMS.',
        'Enter the code received by SMS.',
      ),
      action: tr('Continuer', 'Continue'),
    );
    if (pin == null) return;
    pin['code'] = pin['code'].trim();
    if (!RegExp(r'^\d{6}$').hasMatch(pin['code']))
      throw 'Entrez les 6 chiffres reçus par SMS.';
    await api.call('auth/verify', {...d, ...pin, 'role': role});
    await load();
  }

  Future<void> emailPanel() async {
    final current = generation;
    final info = await api.call('me/email');
    if (!mounted || generation != current) return;
    final result = await sheet<String>(
      tr('Adresse e-mail', 'Email address'),
      (_) => EmailPanel(api: api, initial: info),
    );
    if (mounted && generation == current && result == 'expired')
      throw SessionExpired();
  }

  Future<void> alerts() async {
    final current = generation;
    await inbox.sync();
    if (!mounted || generation != current) return;
    await _page(
      'Notifications',
      AlertCenter(
        inbox: inbox,
        actionLabel: actionName,
        english: english,
        onPlans: parent ? openPlans : null,
        onRevenue: teacher ? () => run(showRevenue) : null,
      ),
    );
  }

  Future<void> newChild() async {
    final d = await form(tr('Ajouter un enfant', 'Add a child'), {
      'nickname': 'Surnom',
      'grade': 'Classe (ex. 3e)',
      'goal': 'Objectif facultatif',
    });
    if (d != null) {
      final created = await api.call('household/learners', d);
      child = {'id': created['id']};
      feed.selectedSubjects.clear();
      await load();
    }
  }

  Future<void> newAddress({String? preferred, bool preferGps = false}) async {
    if (serviceAreas.isEmpty) throw 'Aucun secteur disponible pour le moment.';
    final data = await pickHome(
      context,
      preferGps: preferGps,
      places: me?['public_places'] ?? const [],
      areas: [
        if (preferred != null) preferred,
        ...serviceAreas.where((a) => a != preferred),
      ],
    );
    if (data == null) return;
    final added = await api.call('addresses', data);
    home = {'id': added['id']};
    await load();
    say('Lieu enregistré.');
  }

  Future<void> profile() async {
    final sent = await sheet<String>(
      'Dossier enseignant',
      (_) => ApplicationForm(api: api, me: me!),
    );
    if (sent == 'expired') throw SessionExpired();
    if (sent == 'sent') {
      await load();
      say('Dossier transmis pour vérification.');
    }
  }

  Future<void> upload() async {
    final kind = await choose('Justificatif privé · PDF', [
      'Identité',
      'Diplôme',
    ]);
    if (kind == null) return;
    final file = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
      withData: true,
    );
    if (file != null) {
      await api.call('documents', {
        'kind': kind,
        'data': base64Encode(file.files.single.bytes!),
      });
      say('Pièce transmise.');
    }
  }

  Future<void> offer([Data? old]) async {
    if (serviceAreas.isEmpty) throw 'Aucun secteur disponible pour le moment.';
    final title =
        old?['subject__title'] ?? await choose('Matière', me!['subjects']);
    if (title == null) return;
    Data initial = {
      'grade': '3e',
      'area': serviceAreas.first,
      'radius': 5000,
      ...?old,
      'durations': old?['durations'].join(',') ?? '60,90,120',
    };
    String? warning;
    while (mounted) {
      final d = await form(
        title,
        {
          'grade': 'Classe',
          'area': 'Quartier',
          'hourly': 'Tarif horaire en F',
          'travel': 'Déplacement en F',
          'radius': 'Rayon en m (2000, 5000, 10000)',
          'durations': 'Durées en minutes, séparées par une virgule',
        },
        initial: initial,
        action: 'Prévisualiser',
        note:
            warning ??
            'Choisissez le secteur où vous donnez cours. Vérifiez les prix avant de confirmer.',
      );
      if (d == null || !mounted) return;
      initial = d;
      warning = null;
      try {
        final payload = <String, dynamic>{
          ...d,
          'area': d['area'].trim(),
          'grade': d['grade'].trim(),
          'subject': title,
          for (final k in ['hourly', 'travel', 'radius'])
            k: int.parse(d[k].replaceAll(' ', '')),
          'durations': (d['durations'] as String)
              .split(',')
              .map((s) => int.parse(s.trim()))
              .toList(),
          'version': old?['version'] ?? 1,
        };
        if (!await confirmOffer(context, api, payload)) continue;
        await api.call('me/offers', payload, 'PUT');
        break;
      } on FormatException {
        warning = 'Saisissez des montants et des durées en chiffres entiers.';
      } on String catch (message) {
        if (message.contains('Offre modifiée')) {
          await load();
          say(message);
          return;
        }
        warning = message;
      }
    }
    if (mounted) await load();
  }

  Future<void> calendar() async {
    final current = generation;
    final profile = await api.call('me');
    if (!mounted || current != generation) return;
    final saved = await editSchedule(context, api, profile);
    if (!mounted || current != generation) return;
    await load();
    if (saved == true) say('Agenda enregistré.');
  }

  Widget account() => page(tr('Mon compte', 'My account'), [
    panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          bold(me!['name'], 20),
          txt(roleName()),
          space,
          button(tr('Se déconnecter', 'Sign out'), () => run(signOut)),
          gap,
          languageChoice(),
        ],
      ),
    ),
    if (parent || teacher || role == 'admin')
      panel(
        Column(
          children: [
            if (teacher || parent)
              ListTile(
                leading: const Icon(
                  Icons.mark_email_unread_outlined,
                  color: green,
                ),
                title: const Text('Mes invitations'),
                onTap: tutorInvitations,
              ),
            if (teacher)
              ListTile(
                leading: const Icon(Icons.verified_outlined, color: green),
                title: const Text('Suivi de candidature'),
                onTap: verificationStatus,
              ),
            if (parent || role == 'admin')
              ListTile(
                leading: const Icon(Icons.card_membership, color: green),
                title: Text(
                  tr('Formules et abonnements', 'Plans and subscriptions'),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: openPlans,
              ),
            ListTile(
              leading: const Icon(Icons.campaign_outlined, color: green),
              title: Text(
                role == 'admin'
                    ? 'Campagnes'
                    : tr(
                        'Annonces et préférences',
                        'Announcements and preferences',
                      ),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: openCampaigns,
            ),
          ],
        ),
        padding: 6,
      ),
    if (parent || teacher)
      button(
        tr('Signaler un incident', 'Report an incident'),
        incidents,
        secondary: true,
      ),
    if (parent || teacher || role == 'support')
      button(
        tr('Avis et réponses', 'Reviews and replies'),
        reviewDesk,
        secondary: true,
      ),
    if (parent || teacher || role == 'support')
      button(
        role == 'support'
            ? 'Modération des avis'
            : tr('Mes avis', 'My reviews'),
        () => run(moderationPanel),
        secondary: true,
      ),
    if (parent || teacher || role == 'support')
      button(
        role == 'support'
            ? 'Modération des messages'
            : tr('Mes messages signalés', 'My reported messages'),
        () => run(messageCasesPanel),
        secondary: true,
      ),
    button(
      tr('Sessions ouvertes', 'Active sessions'),
      () => run(sessionsPanel),
      secondary: true,
    ),
    if (!staff)
      button(
        tr('Changer de numéro', 'Change phone number'),
        () => run(recoverPhone),
        secondary: true,
      ),
    if (parent || teacher)
      button(
        tr('Adresse e-mail', 'Email address'),
        () => run(emailPanel),
        secondary: true,
        icon: Icons.mail_outline,
      ),
    if (!staff)
      button(
        tr('Mes données', 'My data'),
        () => run(privacyPanel),
        secondary: true,
      ),
    if (parent)
      button(
        tr('Forfaits de suivi', 'Lesson plans'),
        packages,
        secondary: true,
        icon: Icons.event_repeat,
      ),
    if (parent) ...[
      bold(tr('Enfants', 'Children'), 20),
      button(
        tr('Partage familial', 'Family sharing'),
        guardianAccess,
        secondary: true,
        icon: Icons.family_restroom,
      ),
      for (final c in children)
        panel(txt("${c['nickname']} · ${c['grade']} · ${c['goal']}")),
      button(
        tr('Ajouter un enfant', 'Add a child'),
        () => run(newChild),
        secondary: true,
      ),
      bold(tr('Lieux favoris', 'Saved places'), 20),
      for (final h in homes)
        panel(
          Row(
            children: [
              Expanded(child: txt("${h['label']} · ${h['area']}")),
              IconButton(
                tooltip: 'Retirer ce lieu',
                onPressed: () => run(() async {
                  await api.call("addresses/${h['id']}", {}, 'DELETE');
                  await load();
                }),
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
        ),
      button(
        tr('Ajouter un lieu', 'Add a location'),
        () => run(newAddress),
        secondary: true,
      ),
    ],
    if (teacher) ...[
      bold('Dossier enseignant', 20),
      button(
        tr('Profil professionnel', 'Professional profile'),
        professionalProfile,
        secondary: true,
        icon: Icons.badge_outlined,
      ),
      txt(me!['approved'] ? 'Profil validé' : me!['reason']),
      button('Modifier le dossier', () => run(profile)),
      button('Déposer un justificatif', () => run(upload), secondary: true),
      bold('Offres et agenda', 20),
      button(
        tr('Historique des tarifs', 'Price history'),
        prices,
        secondary: true,
        icon: Icons.price_change_outlined,
      ),
      for (final o in offers)
        panel(
          ListTile(
            title: txt("${o['subject__title']} · ${o['grade']}"),
            subtitle: Text("${o['area']} · ${money(o['hourly'])}/h"),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => run(() => offer(o)),
          ),
        ),
      button(tr('Ajouter une offre', 'Add an offer'), () => run(() => offer())),
      button(
        tr('Semaine et exceptions', 'Weekly schedule and exceptions'),
        () => run(calendar),
        secondary: true,
      ),
    ],
    button(
      tr('Consentements', 'Consent'),
      () => run(() async {
        await sheet<void>(
          tr('Consentements', 'Consent'),
          (_) => ConsentPanel(api: api, onGpsRevoked: stopGps),
        );
        if (mounted) await load();
      }),
      secondary: true,
    ),
  ]);
  Future<void> stopGps() async {
    gps?.cancel();
    gps = null;
    final id = live;
    live = null;
    lastPosition = null;
    if (id != null && teacher) {
      try {
        await api.call('me/presence/$id', {}, 'DELETE');
      } catch (_) {}
    }
  }

  Future<void> activate() async {
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied)
      p = await Geolocator.requestPermission();
    if (p == LocationPermission.denied || p == LocationPermission.deniedForever)
      throw 'GPS refusé. Les séances planifiées restent disponibles.';
    await api.call('consents', {'purpose': 'gps', 'granted': true});
    final data = await api.call('me/presence', {});
    live = data['id'];
    until = DateTime.parse(data['end']);
    seq = 0;
    final session = live;
    bool sending = false;
    Future<void> sample() async {
      if (sending || live != session) return;
      if (DateTime.now().isAfter(until!)) {
        await stopGps();
        change(() {});
        return;
      }
      sending = true;
      try {
        final p = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 12),
          ),
        );
        if (live != session) return;
        if (lastPosition != null &&
            p.timestamp.difference(lastPosition!.timestamp).inSeconds < 30 &&
            Geolocator.distanceBetween(
                  p.latitude,
                  p.longitude,
                  lastPosition!.latitude,
                  lastPosition!.longitude,
                ) <
                100)
          return;
        await api.call('me/presence/$session', {
          'seq': ++seq,
          'lat': p.latitude,
          'lon': p.longitude,
          'accuracy': p.accuracy,
          'measured': p.timestamp.toUtc().toIso8601String(),
        }, 'PUT');
        lastPosition = p;
      } finally {
        sending = false;
      }
    }

    try {
      await sample();
    } catch (e) {
      await stopGps();
      rethrow;
    }
    if (live == session)
      gps = Timer.periodic(const Duration(seconds: 11), (_) async {
        try {
          await sample();
        } catch (e) {
          say(e);
        }
      });
  }

  Widget availability() => page(tr('Ma disponibilité', 'My availability'), [
    panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          bold(
            live == null
                ? 'Hors ligne'
                : 'Disponible · ${until!.difference(DateTime.now()).inMinutes.clamp(0, 60)} min restantes',
            22,
            green,
          ),
          space,
          txt(
            'Pendant 60 minutes au premier plan, votre position permet de classer les offres. Précision maximale acceptée de 150 m. Seule une tranche de distance est visible. Le capteur reste actif sur Disponibilité et Séances. Touchez Me retirer pour arrêter.',
          ),
          space,
          if (live != null)
            button(tr('Me retirer', 'Go offline'), () => run(stopGps))
          else ...[
            button(
              tr('Accepter et activer le GPS', 'Allow and enable GPS'),
              () => run(activate),
            ),
          ],
        ],
      ),
    ),
    locateNational(parent: false),
    button('Mes demandes (${bookings.length})', () => run(() => visit(1))),
    button(
      'Dossier, offres et agenda',
      () => run(() => visit(3)),
      secondary: true,
    ),
  ]);
  Widget operations() => page(
    role == 'support' ? 'Litiges attribués' : 'Dossiers attribués',
    [
      button('Actualiser', () => run(load), secondary: true),
      if (role == 'support')
        button(
          'Demandes de confidentialité',
          () => run(privacyQueue),
          secondary: true,
        ),
      if (admin.isEmpty) txt('Aucun dossier attribué.'),
      for (final x in admin)
        panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (role == 'support') ...[
                if (x['priority'] == true)
                  badge('Prioritaire · Protection', bg: warm, fg: ink),
                bold(x['state']),
                SelectableText(x['id']),
                if (x['kind'] == 'absence') ...[
                  bold('Déclaration d’absence'),
                  txt(x['reason']),
                  space,
                  bold('Réponse de l’autre participant'),
                  if (x['replied_at'] != null) ...[
                    txt(dateStr(x['replied_at'])),
                    txt(x['reply']),
                  ] else
                    txt('Aucune réponse reçue.'),
                  space,
                ] else
                  txt(x['reason']),
                for (final h in x['history'])
                  txt("${dateStr(h['created'])} · ${actionName(h['action'])}"),
                space,
                if (x['state'] != 'Clôturé')
                  button(
                    'Traiter',
                    () => run(() async {
                      final state = await choose('État', [
                        'En cours',
                        'Décision',
                        'Recours',
                        'Clôturé',
                      ]);
                      if (state == null) return;
                      final d = await form(
                        'Motivation',
                        {
                          'decision': x['kind'] == 'absence'
                              ? 'Décision visible par les deux participants'
                              : 'Décision visible par le demandeur',
                        },
                        note: state == 'Clôturé' && x['priority'] == true
                            ? 'La clôture du signalement libère les créneaux concernés sans rouvrir le contact ni modifier les règlements.'
                            : null,
                      );
                      if (d != null) {
                        await api.call("admin/tickets/${x['id']}", {
                          ...d,
                          'state': state,
                          'version': x['version'],
                        });
                        await load();
                      }
                    }),
                  ),
              ] else ...[
                verificationCard(x),
              ],
            ],
          ),
        ),
    ],
  );
}
