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
    final options = [
      'Mariam K. · Parent',
      'Awa K. · Répétitrice',
      'Yao D. · Vérificateur',
      'Inès B. · Assistance',
      'Fatou T. · Autre foyer',
      'Jean M. · Répétiteur',
      'Idriss D. · Répétiteur',
      'Aminata N. · Administration',
    ];
    final v = await choose('Démo locale · Changer de compte', [
      if (me != null) 'Mon compte',
      ...options,
      if (me != null) 'Se déconnecter',
    ]);
    if (v == null) return;
    await run(() async {
      if (v == 'Mon compte') {
        await visit(labels.length - 1);
        return;
      }
      if (me != null) {
        await reset();
        await api.call('auth/logout', {});
      }
      if (v != 'Se déconnecter') await demo(options.indexOf(v));
    });
  }

  Future<void> signIn(String role) async {
    final d = await form(
      'Accès par téléphone',
      {'phone': 'Téléphone (+225)'},
      action: 'Demander un code',
      note: 'Développement local · Aucun SMS envoyé.',
    );
    if (d == null) return;
    final code = await api.call('auth/challenges', d);
    final pin = await form(
      'Code de vérification',
      {'code': 'Code à 6 chiffres'},
      note: 'Code simulé · ${code['localCode']}',
      action: 'Continuer',
    );
    if (pin == null) return;
    await api.call('auth/verify', {...d, ...pin, 'role': role});
    await load();
  }

  Future<void> alerts() async {
    final events = await api.call('alerts');
    await sheet(
      'Notifications',
      (ctx) => Column(
        children: [
          if (events.isEmpty) txt('Aucune notification.'),
          for (final e in events)
            ListTile(
              title: txt(actionName(e['action'])),
              subtitle: Text(dateStr(e['created'])),
            ),
        ],
      ),
    );
  }

  Future<void> newChild() async {
    final d = await form('Ajouter un enfant', {
      'nickname': 'Surnom',
      'grade': 'Classe (ex. 3e)',
      'goal': 'Objectif facultatif',
    });
    if (d != null) {
      await api.call('household/learners', d);
      await load();
    }
  }

  Future<void> newAddress() async {
    final data = await pickHome(
      context,
      places: me?['public_places'] ?? const [],
    );
    if (data == null) return;
    final added = await api.call('addresses', data);
    home = {'id': added['id']};
    await load();
    say('Lieu enregistré.');
  }

  Future<void> profile() async {
    final d = await form(
      'Dossier enseignant',
      {
        'name': 'Prénom et initiale',
        'bio': 'Présentation',
        'language': 'Langues',
      },
      initial: me,
      note:
          'Enregistrer suspend la publication jusqu’à validation des justificatifs.',
    );
    if (d != null) {
      await api.call('tutors/applications', d);
      await load();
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
    final title =
        old?['subject__title'] ?? await choose('Matière', me!['subjects']);
    if (title == null) return;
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
      initial: {
        'grade': '3e',
        'area': 'Cocody',
        'radius': 5000,
        ...?old,
        'durations': old?['durations'].join(',') ?? '60,90,120',
      },
    );
    if (d == null) return;
    await api.call('me/offers', {
      ...d,
      'subject': title,
      for (final k in ['hourly', 'travel', 'radius']) k: int.parse(d[k]),
      'durations': (d['durations'] as String)
          .split(',')
          .map(int.parse)
          .toList(),
      'version': old?['version'] ?? 1,
    }, 'PUT');
    await load();
  }

  Future<void> calendar() async {
    final days = [
      'Lundi',
      'Mardi',
      'Mercredi',
      'Jeudi',
      'Vendredi',
      'Samedi',
      'Dimanche',
      'Exception datée',
    ];
    final day = await choose('Modifier la semaine type', days);
    if (day == null) return;
    final i = days.indexOf(day);
    final d = await form(
      day,
      {
        if (i == 7) 'date': 'Date AAAA-MM-JJ',
        'windows': 'Plages (ex. 08:00-12:00,14:00-18:00)',
      },
      note: 'Heure d’Abidjan. Laissez vide pour indiquer une indisponibilité.',
    );
    if (d == null) return;
    int minutes(String v) {
      final a = v.trim().split(':');
      return int.parse(a[0]) * 60 + int.parse(a[1]);
    }

    final slots = d['windows'] == ''
        ? []
        : (d['windows'] as String)
              .split(',')
              .map((e) => e.split('-').map(minutes).toList())
              .toList();
    final cal = Map.of(me!['calendar'] as Map);
    cal[d['date'] ?? '$i'] = slots;
    await api.call('me/calendar', {'calendar': cal}, 'PUT');
    await load();
  }

  Widget account() => page('Mon compte', [
    panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          bold(me!['name'], 20),
          txt('${roleName()} · Développement local'),
          space,
          button('Changer de compte', switcher),
        ],
      ),
    ),
    if (parent || teacher || role == 'support')
      button(
        role == 'support' ? 'Modération des avis' : 'Mes avis',
        () => run(moderationPanel),
        secondary: true,
      ),
    button('Sessions ouvertes', () => run(sessionsPanel), secondary: true),
    if (!staff)
      button('Changer de numéro', () => run(recoverPhone), secondary: true),
    if (!staff) button('Mes données', () => run(privacyPanel), secondary: true),
    if (parent) ...[
      bold('Enfants', 20),
      for (final c in children)
        panel(txt("${c['nickname']} · ${c['grade']} · ${c['goal']}")),
      button('Ajouter un enfant', () => run(newChild), secondary: true),
      bold('Lieux favoris', 20),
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
      button('Ajouter un lieu', () => run(newAddress), secondary: true),
    ],
    if (teacher) ...[
      bold('Dossier enseignant', 20),
      txt(me!['approved'] ? 'Profil validé' : me!['reason']),
      button('Modifier le dossier', () => run(profile)),
      button('Déposer un justificatif', () => run(upload), secondary: true),
      bold('Offres et agenda', 20),
      for (final o in offers)
        panel(
          ListTile(
            title: txt("${o['subject__title']} · ${o['grade']}"),
            subtitle: Text("${o['area']} · ${money(o['hourly'])}/h"),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => run(() => offer(o)),
          ),
        ),
      button('Ajouter une offre', () => run(() => offer())),
      button('Semaine et exceptions', () => run(calendar), secondary: true),
    ],
    button(
      'Consentements',
      () => run(() async {
        final history = await api.call('consents');
        await sheet(
          'Consentements',
          (ctx) => Column(
            children: [
              for (final kind in ['gps', 'marketing'])
                SwitchListTile(
                  title: txt(
                    kind == 'gps'
                        ? 'Localisation volontaire'
                        : 'Communications commerciales',
                  ),
                  value:
                      history
                          .where((c) => c['purpose'] == kind)
                          .lastOrNull?['granted'] ??
                      false,
                  onChanged: (v) async {
                    Navigator.pop(ctx);
                    if (!v && kind == 'gps') await stopGps();
                    await api.call('consents', {'purpose': kind, 'granted': v});
                    await load();
                  },
                ),
              for (final c in history)
                txt(
                  "${c['purpose']} · v${c['version']} · ${dateStr(c['created'])} · ${c['granted'] ? 'Accord' : 'Retrait'}",
                ),
            ],
          ),
        );
      }),
      secondary: true,
    ),
    button(
      'Se déconnecter',
      () => run(() async {
        await reset();
        await api.call('auth/logout', {});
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

  Future<void> activate(bool simulated) async {
    if (!simulated) {
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied)
        p = await Geolocator.requestPermission();
      if (p == LocationPermission.denied ||
          p == LocationPermission.deniedForever)
        throw 'GPS refusé. Les séances planifiées restent disponibles.';
    }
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
        final p = simulated
            ? null
            : await Geolocator.getCurrentPosition(
                locationSettings: const LocationSettings(
                  accuracy: LocationAccuracy.high,
                  timeLimit: Duration(seconds: 12),
                ),
              );
        if (live != session) return;
        if (p != null &&
            lastPosition != null &&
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
          'lat': p?.latitude ?? (me!['name'] == 'Jean M.' ? 5.36447 : 5.357687),
          'lon': p?.longitude ?? -3.99,
          'accuracy': p?.accuracy ?? 12,
          'measured': (p?.timestamp ?? DateTime.now())
              .toUtc()
              .toIso8601String(),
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
      gps = Timer.periodic(Duration(seconds: simulated ? 30 : 11), (_) async {
        try {
          await sample();
        } catch (e) {
          say(e);
        }
      });
  }

  Widget availability() => page('Ma disponibilité', [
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
            button('Me retirer', () => run(stopGps))
          else ...[
            button(
              'Accepter et activer le GPS',
              () => run(() => activate(false)),
            ),
            if (me!['fixture']) ...[
              gap,
              button(
                'Simuler à Cocody',
                () => run(() => activate(true)),
                secondary: true,
              ),
            ],
          ],
        ],
      ),
    ),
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
                        {'decision': 'Décision visible par le demandeur'},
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
                bold(x['name']),
                txt(x['bio']),
                for (final doc in x['docs'])
                  TextButton(
                    onPressed: () => run(() async {
                      final pdf = await api.call("documents/${doc['id']}");
                      await FilePicker.platform.saveFile(
                        fileName: 'piece.pdf',
                        bytes: base64Decode(pdf['data']),
                      );
                    }),
                    child: Text("Consulter · ${doc['kind']}"),
                  ),
                space,
                button(
                  x['approved'] ? 'Révoquer' : 'Valider les deux pièces',
                  () => run(() async {
                    final d = await form(
                      'Décision motivée',
                      {'reason': 'Motif'},
                      action: 'Confirmer',
                      note:
                          'Confirmez le contrôle de l’identité et du diplôme avant validation.',
                    );
                    if (d != null) {
                      await api.call("admin/applications/${x['id']}/decision", {
                        ...d,
                        'approve': !x['approved'],
                        'checked': true,
                        'version': x['version'],
                      });
                      await load();
                    }
                  }),
                ),
              ],
            ],
          ),
        ),
    ],
  );
}
