part of '../../main.dart';

extension Discovery on AppState {
  void search() {
    if (home == null || child == null) return;
    feed.search({
      'home': home!['id'],
      'grade': child!['grade'],
      'subject': subject,
      'duration': duration,
      'radius': radius,
      'budget': budget,
      'language': language,
      'start': start?.toUtc().toIso8601String(),
    });
  }

  Future<void> plan() async {
    final day = await showDatePicker(
      context: context,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 180)),
      initialDate: DateTime.now().add(const Duration(days: 1)),
      helpText: 'Jour du cours',
      confirmText: 'Choisir',
      cancelText: 'Annuler',
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 10, minute: 0),
      helpText: 'Heure à Abidjan',
      cancelText: 'Annuler',
    );
    if (time == null) return;
    change(
      () => start = DateTime.utc(
        day.year,
        day.month,
        day.day,
        time.hour,
        time.minute,
      ),
    );
    search();
  }

  Future<void> filters() async {
    int km = radius, limit = budget;
    String lang = language;
    final ok = await sheet<bool>(
      'Filtres',
      (ctx) => StatefulBuilder(
        builder: (ctx, set) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (start == null) ...[
              bold('Rayon de recherche'),
              gap,
              Wrap(
                spacing: 8,
                children: [
                  for (final i in [2000, 5000, 10000])
                    ChoiceChip(
                      label: Text('${i ~/ 1000} km'),
                      selected: km == i,
                      onSelected: (_) => set(() => km = i),
                    ),
                ],
              ),
              space,
            ],
            TextFormField(
              initialValue: limit == 1000000 ? '' : '$limit',
              decoration: const InputDecoration(
                labelText: 'Budget total maximal (F CFA)',
              ),
              keyboardType: TextInputType.number,
              onChanged: (s) => limit = int.tryParse(s) ?? 1000000,
            ),
            space,
            TextFormField(
              initialValue: lang,
              decoration: const InputDecoration(labelText: 'Langue'),
              onChanged: (s) => lang = s,
            ),
            space,
            button('Appliquer', () => Navigator.pop(ctx, true)),
            gap,
            button('Réinitialiser', () {
              km = 5000;
              limit = 1000000;
              lang = '';
              Navigator.pop(ctx, true);
            }, secondary: true),
          ],
        ),
      ),
    );
    if (ok == true) {
      change(() {
        radius = km;
        budget = limit;
        language = lang;
      });
      search();
    }
  }

  Future<void> select(int i) async {
    final values = [
      homes.map((h) => "${h['label']} · ${h['area']}").toList(),
      me!['subjects'],
      children.map((x) => "${x['nickname']} · ${x['grade']}").toList(),
      ['60 min', '90 min', '120 min'],
    ];
    final v = await choose(
      ['Où aura lieu le cours ?', 'Matière', 'Élève et classe', 'Durée'][i],
      values[i],
    );
    if (v == null) return;
    final n = values[i].indexOf(v);
    change(() {
      switch (i) {
        case 0:
          home = homes[n];
        case 1:
          subject = v;
        case 2:
          child = children[n];
        case 3:
          duration = int.parse(v.split(' ').first);
      }
    });
    search();
  }

  Widget selector(int i) {
    final label = ['Lieu du cours', 'Matière', 'Élève · Classe', 'Durée'][i];
    final value = [
      "${home!['label']} · ${home!['area']}",
      subject,
      "${child!['nickname']} · ${child!['grade']}",
      "$duration min",
    ][i];
    return InkWell(
      onTap: () => select(i),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 10),
        child: Row(
          children: [
            Icon(
              [
                Icons.location_on_outlined,
                Icons.menu_book_rounded,
                Icons.person_outline,
                Icons.schedule_rounded,
              ][i],
              color: green,
              size: 23,
            ),
            gap,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  txt(label, 13, muted),
                  const SizedBox(height: 3),
                  bold(value, 15),
                ],
              ),
            ),
            const Icon(Icons.keyboard_arrow_down_rounded, size: 19),
          ],
        ),
      ),
    );
  }

  Widget modes() => panel(
    Wrap(
      spacing: 3,
      children: [
        for (final i in [0, 1])
          TextButton.icon(
            style: TextButton.styleFrom(
              backgroundColor: (i == 0) == (start == null)
                  ? green
                  : Colors.white,
              foregroundColor: (i == 0) == (start == null) ? Colors.white : ink,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 15),
              minimumSize: const Size(48, 46),
            ),
            onPressed: i == 1
                ? plan
                : () {
                    change(() => start = null);
                    search();
                  },
            icon: Icon(
              i == 0 ? Icons.bolt_rounded : Icons.calendar_month_outlined,
              size: 20,
            ),
            label: Text(
              i == 0
                  ? 'Maintenant'
                  : start == null
                  ? 'Planifier'
                  : dateStr(start!.toIso8601String()),
              style: const TextStyle(
                fontVariations: [FontVariation.weight(750)],
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
      ],
    ),
    padding: 4,
    radius: 16,
  );
  Widget explorer(bool desktop) {
    if (home == null || child == null)
      return page('Préparer mon premier cours', [
        txt(
          'Votre téléphone est peut-être loin du lieu du cours. Confirmez le quartier.',
        ),
        button(
          child == null ? 'Ajouter un enfant' : 'Ajouter un lieu',
          () => run(child == null ? newChild : newAddress),
        ),
      ]);
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        bold('Trouver un répétiteur', desktop ? 32 : 26),
        const SizedBox(height: 5),
        txt('Des cours à domicile à ${home!['area']}, Abidjan', 16, muted),
      ],
    );
    final filterBtn = button(
      budget != 1000000 || language != '' || radius != 5000
          ? 'Filtres •'
          : 'Filtres',
      filters,
      secondary: true,
      icon: Icons.tune,
    );
    final top = <Widget>[
      if (desktop)
        Row(
          children: [
            Expanded(child: heading),
            modes(),
          ],
        )
      else ...[
        heading,
        space,
        modes(),
      ],
      space,
      panel(
        desktop
            ? Row(
                children: [
                  for (int i = 0; i < 4; i++) ...[
                    Expanded(flex: [12, 12, 10, 8][i], child: selector(i)),
                    if (i < 3)
                      const SizedBox(
                        height: 42,
                        child: VerticalDivider(width: 14, color: line),
                      ),
                  ],
                  gap,
                  filterBtn,
                  gap,
                ],
              )
            : Column(
                children: [
                  for (int i = 0; i < 4; i++) selector(i),
                  Wrap(
                    spacing: 8,
                    children: [
                      filterBtn,
                      button(
                        showMap ? 'Liste' : 'Carte',
                        () => change(() => showMap = !showMap),
                        secondary: true,
                        icon: Icons.map_outlined,
                      ),
                    ],
                  ),
                ],
              ),
        padding: desktop ? 12 : 8,
      ),
      if (!home!['confirmed'])
        txt('Depuis le centre du quartier · Point approximatif'),
      const SizedBox(height: 24),
    ];
    return ListenableBuilder(
      listenable: feed,
      builder: (context, _) {
        final list = feed.items;
        final results = <Widget>[
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              bold(
                '${list.length} répétiteur${list.length == 1 ? '' : 's'}',
                21,
              ),
              if (start == null)
                badge(
                  feed.offline ? 'Mise à jour interrompue' : 'En direct',
                  icon: Icons.circle,
                  bg: feed.offline ? warm : mint,
                  fg: feed.offline ? ink : green,
                ),
            ],
          ),
          space,
          if (feed.loading)
            const LinearProgressIndicator()
          else if (list.isEmpty)
            panel(
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  bold(
                    feed.error.isEmpty ? 'Aucune offre compatible' : feed.error,
                    18,
                  ),
                  space,
                  txt(
                    'Modifiez la matière, le budget ou le rayon, ou choisissez une autre date.',
                  ),
                  space,
                  button('Réessayer', search),
                  gap,
                  button('Planifier', plan, secondary: true),
                ],
              ),
            ),
          for (int i = 0; i < list.length; i++) ...[
            card(list[i], i == 0),
            space,
          ],
          if (list.isNotEmpty)
            txt(
              'Distances à vol d’oiseau, ordre estimé. Arrivée à confirmer avec le répétiteur.',
              14,
              muted,
            ),
          space,
        ];
        final map = DistrictMap(list, home!['area'], detail);
        if (!desktop)
          return ListView(
            controller: scroll,
            padding: const EdgeInsets.all(16),
            children: [
              ...top,
              if (showMap) ...[SizedBox(height: 340, child: map), space],
              ...results,
            ],
          );
        return Padding(
          padding: const EdgeInsets.fromLTRB(40, 26, 40, 24),
          child: Column(
            children: [
              ...top,
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: (MediaQuery.sizeOf(context).width * .35).clamp(
                        400,
                        468,
                      ),
                      child: ListView(controller: scroll, children: results),
                    ),
                    const SizedBox(width: 24),
                    Expanded(child: map),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget card(Data r, bool first) {
    final live = r['band'] != null;
    final roomy =
        MediaQuery.sizeOf(context).width > 600 &&
        MediaQuery.textScalerOf(context).scale(16) < 21;
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              avatar(r['name'], 60),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 5,
                      children: [
                        bold(r['name'], 20),
                        const Tooltip(
                          message: 'Identité et diplôme vérifiés',
                          child: Icon(Icons.verified, color: green, size: 18),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    txt("${r['subject']} · ${r['grade']}", 14, muted),
                  ],
                ),
              ),
              if (first && live && roomy)
                badge(
                  'Le plus proche',
                  bg: warm,
                  fg: ink,
                  icon: Icons.near_me_rounded,
                ),
            ],
          ),
          space,
          if (first && live && !roomy) ...[
            badge(
              'Le plus proche',
              bg: warm,
              fg: ink,
              icon: Icons.near_me_rounded,
            ),
            gap,
          ],
          Wrap(
            spacing: 16,
            runSpacing: 6,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.location_on_outlined,
                    size: 18,
                    color: green,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: bold(
                      r['band'] ?? 'Dessert votre quartier',
                      14,
                      green,
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.access_time_rounded, size: 16, color: muted),
                  const SizedBox(width: 5),
                  Flexible(
                    child: txt(
                      live
                          ? 'Signal il y a ${r['age']} s'
                          : dateStr(r['start']),
                      14,
                      muted,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const Divider(height: 30, color: line),
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 10,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    bold(money(r['price']['total']), 23),
                    txt('$duration min · Trajet inclus', 13, muted),
                  ],
                ),
                button(
                  'Voir le profil',
                  () => detail(r),
                  icon: Icons.arrow_forward_rounded,
                  secondary: !first,
                ),
              ],
            ),
          ),
        ],
      ),
      edge: first ? green : line,
    );
  }

  Future<void> detail(Data r) async {
    final id = r['id'];
    final selected = await sheet<bool>(
      'Profil du répétiteur',
      (ctx) => ListenableBuilder(
        listenable: feed,
        builder: (_, childWidget) {
          final current = feed.items.where((e) => e['id'] == id).firstOrNull;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  avatar(r['name'], 70),
                  space,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        bold(r['name'], 23),
                        txt("${r['subject']} · ${r['grade']}"),
                        txt(r['language'], 14, muted),
                      ],
                    ),
                  ),
                ],
              ),
              space,
              badge('Identité et diplôme vérifiés', icon: Icons.verified),
              space,
              txt(r['bio']),
              space,
              bold("${r['count']} avis"),
              for (final a in r['reviews'])
                txt("${a['rating']}/5 · ${a['review']}"),
              space,
              if (current == null) ...[
                txt(
                  'Le signal de ce répétiteur a expiré. Vous pouvez consulter ses prochains créneaux.',
                ),
                space,
                button('Indisponible', null),
              ] else ...[
                breakdown(current['price']),
                space,
                txt(
                  "${dateStr(current['start'])} · Arrivée à confirmer",
                  14,
                  muted,
                ),
                space,
                button('Consulter le devis', () => Navigator.pop(ctx, true)),
              ],
            ],
          );
        },
      ),
    );
    if (selected == true) {
      await run(() async {
        final q = await api.call('quotes', {'search': feed.id, 'offer': id});
        final confirm = await sheet<bool>(
          'Votre devis',
          (ctx) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              bold("${r['name']} · ${r['subject']}"),
              txt(
                "${child!['nickname']} · ${home!['label']} à ${home!['area']}",
              ),
              txt(dateStr(q['start'])),
              space,
              breakdown(q['price']),
              space,
              txt(
                'Valable jusqu’au ${dateStr(q['expires'])}. Paiement direct après la séance. Annulation gratuite avant le démarrage. Un adulte doit être présent. Après confirmation, le répétiteur pourra consulter et mémoriser votre adresse.',
                14,
                muted,
              ),
              space,
              button('Envoyer la demande', () => Navigator.pop(ctx, true)),
            ],
          ),
        );
        if (confirm == true) {
          await api.call('bookings', {'quote': q['id'], 'child': child!['id']});
          await visit(1);
        }
      });
    }
  }

  Widget breakdown(Data p) => panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        txt("${money(p['hourly'])}/h × ${p['duration']} min"),
        txt("Cours · ${money(p['course'])}"),
        txt("Déplacement · ${money(p['travel'])}"),
        const Divider(),
        bold("Total · ${money(p['total'])}", 21, green),
      ],
    ),
    color: paper,
  );
}
