part of '../../main.dart';

extension Discovery on AppState {
  Future<void> search() async {
    if (home == null || child == null || me?['subjects']?.isEmpty == true)
      return;
    await feed.search({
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
    String? budgetError;
    final ok = await sheet<bool>(
      tr('Filtres', 'Filters'),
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
              decoration: InputDecoration(
                labelText: 'Budget total maximal (F CFA)',
                helperText: 'Déplacement compris',
                errorText: budgetError,
              ),
              keyboardType: TextInputType.number,
              onChanged: (s) => set(() {
                final input = s.replaceAll(RegExp(r'[\s\u00a0\u202f]'), '');
                final parsed = int.tryParse(input);
                if (input.isEmpty) {
                  limit = 1000000;
                  budgetError = null;
                } else if (parsed == null || parsed <= 0 || parsed > 1000000) {
                  budgetError = 'Saisissez un montant de 1 à 1 000 000 F CFA.';
                } else {
                  limit = parsed;
                  budgetError = null;
                }
              }),
            ),
            space,
            TextFormField(
              initialValue: lang,
              decoration: const InputDecoration(labelText: 'Langue'),
              onChanged: (s) => lang = s,
            ),
            space,
            button(
              'Appliquer',
              budgetError == null ? () => Navigator.pop(ctx, true) : null,
            ),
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
        language = lang.trim();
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

  Widget selector(int i, {VoidCallback? onTap}) {
    final label = ['Lieu du cours', 'Matière', 'Élève · Classe', 'Durée'][i];
    final value = [
      "${home!['label']} · ${home!['area']}",
      subject,
      "${child!['nickname']} · ${child!['grade']}",
      "$duration min",
    ][i];
    return InkWell(
      onTap: onTap ?? () => select(i),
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
                  ? tr('Maintenant', 'Now')
                  : start == null
                  ? tr('Planifier', 'Schedule')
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
  Widget locateNational({bool parent = true}) => TextButton.icon(
    onPressed: () async {
      final area = await sheet<String>(
        'Se repérer en Côte d’Ivoire',
        (_) => NationalLocator(
          api: api,
          city: city,
          areas: serviceAreas,
          allowAddress: parent,
        ),
      );
      if (mounted && parent && area != null)
        await run(() => newAddress(preferred: area));
    },
    icon: const Icon(Icons.my_location_outlined),
    label: Text(tr('Me situer', 'Locate me')),
  );
  Widget explorer(bool desktop) {
    final watchList = IconButton(
      onPressed: showWaitlist,
      tooltip: 'Mes alertes de disponibilité',
      icon: const Icon(Icons.notifications_active_outlined, color: green),
    );
    final favorites = TextButton.icon(
      onPressed: savedTutors,
      icon: const Icon(Icons.favorite_border_rounded),
      label: Text(tr('Favoris', 'Favorites')),
    );
    if (me?['subjects']?.isEmpty == true) {
      return page('Catalogue indisponible', [
        txt('Aucune matière ouverte pour le moment.'),
        button('Actualiser', () => run(load)),
        locateNational(),
        favorites,
        watchList,
      ]);
    }
    if (home == null || child == null)
      return page(tr('Préparer mon premier cours', 'Prepare my first lesson'), [
        txt(
          'Votre téléphone est peut-être loin du lieu du cours. Confirmez le quartier.',
        ),
        button(
          child == null
              ? tr('Ajouter un enfant', 'Add a child')
              : tr('Ajouter un lieu', 'Add a location'),
          () => run(child == null ? newChild : newAddress),
        ),
        locateNational(),
        favorites,
        watchList,
      ]);
    final filtered =
        budget != 1000000 ||
        language.isNotEmpty ||
        (start == null && radius != 5000);
    final filterBtn = button(
      budget != 1000000
          ? '≤ ${money(budget)}'
          : filtered
          ? tr('Filtres •', 'Filters •')
          : tr('Filtres', 'Filters'),
      filters,
      secondary: true,
      icon: Icons.tune,
    );
    final top = <Widget>[
      if (desktop) ...[
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  bold(tr('Trouver un répétiteur', 'Find a tutor'), 32),
                  const SizedBox(height: 5),
                  txt(
                    tr(
                      'Des cours à domicile à ${home!['area']}, $city',
                      'Home lessons in ${home!['area']}, $city',
                    ),
                    16,
                    muted,
                  ),
                ],
              ),
            ),
            watchList,
            favorites,
            gap,
            modes(),
          ],
        ),
        space,
        panel(
          Row(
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
              locateNational(),
              filterBtn,
              gap,
            ],
          ),
          padding: 12,
        ),
      ] else ...[
        Row(
          children: [
            Expanded(
              child: bold(tr('Trouver un répétiteur', 'Find a tutor'), 24),
            ),
            watchList,
            IconButton(
              onPressed: savedTutors,
              tooltip: 'Favoris',
              icon: const Icon(Icons.favorite_border_rounded, color: green),
            ),
          ],
        ),
        gap,
        modes(),
        gap,
        panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                onTap: () async {
                  final index = await sheet<int>(
                    'Votre cours',
                    (ctx) => Column(
                      children: [
                        for (int i = 0; i < 4; i++)
                          selector(i, onTap: () => Navigator.pop(ctx, i)),
                      ],
                    ),
                  );
                  if (index != null && mounted) await select(index);
                },
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(
                    children: [
                      const Icon(Icons.location_on_outlined, color: green),
                      gap,
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            bold("${home!['label']} · ${home!['area']}"),
                            txt(
                              "$subject · ${child!['grade']} · $duration min",
                              14,
                              muted,
                            ),
                          ],
                        ),
                      ),
                      gap,
                      const Icon(
                        Icons.edit_outlined,
                        color: green,
                        size: 20,
                        semanticLabel: 'Modifier le cours',
                      ),
                    ],
                  ),
                ),
              ),
              const Divider(color: line, height: 10),
              Wrap(
                spacing: 4,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  filterBtn,
                  locateNational(),
                  ListenableBuilder(
                    listenable: feed,
                    builder: (_, _) => TextButton.icon(
                      onPressed: feed.items.isEmpty
                          ? null
                          : () => change(() => showMap = !showMap),
                      icon: Icon(
                        showMap
                            ? Icons.view_list_outlined
                            : Icons.layers_outlined,
                        size: 20,
                      ),
                      label: Text(
                        showMap && feed.items.isNotEmpty
                            ? tr('Liste', 'List')
                            : tr('Zones', 'Areas'),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          padding: 8,
        ),
      ],
      if (!home!['confirmed']) ...[
        gap,
        txt(
          'Zone approximative · Lieu à confirmer avant la demande',
          14,
          muted,
        ),
      ],
      SizedBox(height: desktop ? 24 : 16),
    ];
    return ListenableBuilder(
      listenable: feed,
      builder: (context, _) {
        final list = feed.items;
        final zones = feed.zones;
        return _ZoneFocus(
          key: ValueKey(feed.epoch),
          zones: zones,
          builder: (selected, chooseZone) {
            final results = <Widget>[
              Semantics(
                liveRegion: true,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    bold(
                      feed.loading
                          ? tr('Recherche…', 'Searching…')
                          : english
                          ? '${list.length} tutor${list.length == 1 ? '' : 's'}'
                          : '${list.length} répétiteur${list.length == 1 ? '' : 's'}',
                      20,
                    ),
                    if (list.length > 1 && !feed.loading)
                      TextButton.icon(
                        onPressed: compareTutors,
                        icon: const Icon(Icons.compare_arrows_rounded),
                        label: Text(tr('Comparer', 'Compare')),
                      ),
                    if (zones.isNotEmpty)
                      PopupMenuButton<String>(
                        tooltip: 'Choisir une zone',
                        icon: Icon(
                          Icons.layers_outlined,
                          color: selected == null ? ink : green,
                        ),
                        onSelected: (id) =>
                            chooseZone(selected?['id'] == id ? null : id),
                        itemBuilder: (_) => [
                          for (final zone in zones)
                            CheckedPopupMenuItem(
                              value: zone['id'],
                              checked: zone['id'] == selected?['id'],
                              child: Text(
                                "${zone['label']} · ${zone['count']}",
                              ),
                            ),
                        ],
                      ),
                    if (!feed.loading && list.isNotEmpty)
                      if (feed.offline || feed.error.isNotEmpty)
                        badge(
                          'Mise à jour interrompue',
                          icon: Icons.wifi_off_rounded,
                          bg: warm,
                          fg: ink,
                        )
                      else if (start == null)
                        badge('En direct', icon: Icons.circle),
                  ],
                ),
              ),
              if (selected != null)
                Semantics(
                  liveRegion: true,
                  child: Row(
                    children: [
                      Expanded(
                        child: txt(
                          "${selected['label']} · ${selected['count']} fiche${selected['count'] == 1 ? '' : 's'} en évidence",
                          14,
                          green,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Retirer la sélection',
                        onPressed: () => chooseZone(null),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
              if (list.isNotEmpty && (feed.offline || feed.error.isNotEmpty))
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    txt('Disponibilités à vérifier.', 14, muted),
                    TextButton(
                      onPressed: search,
                      child: const Text('Actualiser'),
                    ),
                  ],
                ),
              SizedBox(height: desktop ? 16 : 10),
              if (feed.loading)
                const LinearProgressIndicator()
              else if (list.isEmpty)
                emptyResults(),
              for (int i = 0; i < list.length; i++) ...[
                card(
                  list[i],
                  i == 0,
                  selected != null && list[i]['zone'] == selected['id'],
                ),
                space,
              ],
              if (list.isNotEmpty && start == null)
                txt(
                  'Distances à vol d’oiseau, ordre estimé. Arrivée à confirmer avec le répétiteur.',
                  14,
                  muted,
                ),
              space,
            ];
            final summary = ZoneSummary(
              zones: zones,
              area: home!['area'],
              selected: selected?['id'],
              onSelect: chooseZone,
            );
            if (!desktop)
              return ListView(
                controller: scroll,
                padding: const EdgeInsets.all(16),
                children: [
                  ...top,
                  if (showMap && list.isNotEmpty) ...[
                    SizedBox(height: 340, child: summary),
                    space,
                  ],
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
                          child: ListView(
                            controller: scroll,
                            children: results,
                          ),
                        ),
                        const SizedBox(width: 24),
                        Expanded(child: summary),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget emptyResults() {
    if (feed.error.startsWith('Cette matière n’est pas proposée')) {
      return panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            bold('Cours indisponible', 18),
            gap,
            txt(feed.error, 14, muted),
            space,
            button('Changer de matière', () => select(1)),
            gap,
            button('Choisir une autre durée', () => select(3), secondary: true),
            if (children.length > 1) ...[
              gap,
              button(
                'Choisir un autre élève',
                () => select(2),
                secondary: true,
              ),
            ],
          ],
        ),
      );
    }
    final failed = feed.error.isNotEmpty || feed.offline;
    final shorter = duration == 120 ? 90 : 60;
    final wider = radius == 2000 ? 5000 : 10000;
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Icon(
              failed ? Icons.cloud_off_outlined : Icons.manage_search_rounded,
              size: 32,
              color: green,
            ),
          ),
          gap,
          bold(
            failed
                ? tr('Recherche interrompue', 'Search interrupted')
                : tr('Aucune offre compatible', 'No matching offers'),
            18,
          ),
          gap,
          if (failed) ...[
            txt(
              feed.error.isNotEmpty && !feed.error.contains("Exception")
                  ? feed.error
                  : 'Les offres ne sont plus à jour. Vos critères sont conservés.',
              14,
              muted,
            ),
            space,
            button(tr('Réessayer', 'Retry'), search),
          ] else ...[
            txt(
              "Pour $duration min${budget == 1000000 ? '' : ' et un total de ${money(budget)} maximum'}, aucune offre ne correspond à vos critères.",
              15,
              muted,
            ),
            if (feed.id.isNotEmpty) ...[
              space,
              button(
                tr('Créer une alerte', 'Create alert'),
                createWaitAlert,
                icon: Icons.add_alert_outlined,
              ),
            ],
            if (duration > 60) ...[
              gap,
              txt(
                'Vous pouvez essayer une séance plus courte au même plafond. Seule la durée changera.',
                14,
                muted,
              ),
              space,
              button('Rechercher pour $shorter min', () {
                change(() => duration = shorter);
                search();
              }, secondary: true),
            ],
            gap,
            button(
              tr('Modifier les filtres', 'Edit filters'),
              filters,
              secondary: duration > 60,
            ),
            if (start == null && radius < wider) ...[
              gap,
              button('Élargir à ${wider ~/ 1000} km', () {
                change(() => radius = wider);
                search();
              }, secondary: true),
            ],
          ],
          gap,
          button(
            start == null
                ? tr('Planifier une séance', 'Schedule a lesson')
                : tr('Choisir une autre date', 'Pick another date'),
            plan,
            secondary: true,
          ),
          gap,
          button('Changer de matière', () => select(1), secondary: true),
        ],
      ),
    );
  }

  Widget card(Data r, bool first, bool highlighted) {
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
              avatar(r['name'], roomy ? 60 : 48),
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
          if (highlighted) ...[
            badge(
              'Zone sélectionnée',
              icon: Icons.check_circle,
              bg: green,
              fg: Colors.white,
            ),
            gap,
          ],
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
          Divider(height: roomy ? 30 : 18, color: line),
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
                    Semantics(
                      label: "${r['price']['total']} francs CFA",
                      excludeSemantics: true,
                      child: bold(money(r['price']['total']), 23),
                    ),
                    txt('$duration min · Trajet inclus', 13, muted),
                  ],
                ),
                button(
                  tr('Voir le profil', 'View profile'),
                  () => detail(r),
                  icon: Icons.arrow_forward_rounded,
                  secondary: !first,
                ),
              ],
            ),
          ),
        ],
      ),
      padding: roomy ? 20 : 14,
      color: highlighted ? const Color(0xffeaf9f2) : Colors.white,
      edge: highlighted || first ? green : line,
    );
  }

  Future<void> detail(Data r) async {
    final id = r['id'];
    final searchId = feed.id;
    final learner = child!['id'];
    final selected = await sheet<Object>(
      'Profil du répétiteur',
      (ctx) => ListenableBuilder(
        listenable: feed,
        builder: (_, childWidget) {
          final current = feed.items.where((e) => e['id'] == id).firstOrNull;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (current != null)
                _PublicTutor(
                  key: ValueKey((searchId, id, current['tutor'])),
                  api: api,
                  searchId: searchId,
                  item: current,
                )
              else
                bold(r['name'], 23),
              space,
              if (current != null) ...[
                bold("${current['count']} avis"),
                for (final a in current['reviews'])
                  txt("${a['rating']}/5 · ${a['review']}"),
                space,
              ],
              if (current == null) ...[
                txt(
                  start == null
                      ? 'Le signal de ce répétiteur a expiré. Revenez à la recherche pour planifier une séance.'
                      : 'Cette offre n’est plus disponible à cette heure. Choisissez une autre date dans la recherche.',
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
                if (home!['confirmed'])
                  button('Consulter le devis', () => Navigator.pop(ctx, true))
                else
                  button('Préciser le lieu', () => Navigator.pop(ctx, false)),
                gap,
                _SlotPicker(
                  key: ValueKey((searchId, id)),
                  api: api,
                  searchId: searchId,
                  offer: id,
                  duration: duration,
                  selected: start,
                  onSelected: (slot) => Navigator.pop(ctx, slot),
                ),
              ],
            ],
          );
        },
      ),
    );
    if (selected == 'expired' && mounted) {
      await run(() async => throw SessionExpired());
      return;
    }
    if (selected is DateTime) {
      if (!mounted ||
          searchId != feed.id ||
          child?['id'] != learner ||
          tab != 0)
        return;
      change(() => start = selected);
      final expectedEpoch = feed.epoch + 1;
      await search();
      if (!mounted ||
          feed.epoch != expectedEpoch ||
          tab != 0 ||
          child?['id'] != learner ||
          start != selected)
        return;
      if (feed.error.isNotEmpty) return;
      final match = feed.items
          .where(
            (item) =>
                item['id'] == id &&
                DateTime.tryParse(item['start'] ?? '')?.toUtc() == selected,
          )
          .firstOrNull;
      if (match == null) {
        say(
          'Cette offre n’est plus disponible sur ce créneau. Aucune demande envoyée.',
        );
        return;
      }
      await detail(match);
      return;
    }
    if (selected == false && mounted) {
      await run(newAddress);
      return;
    }
    if (selected == true && mounted) {
      final objective = await sheet<String>(
        'Objectif de la séance',
        (ctx) => _ObjectiveChoice(
          suggestion: child?['goal']?.toString().trim() ?? '',
          teacher: r['name'],
        ),
      );
      if (objective == null || !mounted) return;
      if (searchId != feed.id ||
          child?['id'] != learner ||
          !feed.items.any((e) => e['id'] == id)) {
        say('Cette offre n’est plus disponible. Vérifiez votre recherche.');
        return;
      }
      Data? response;
      await run(() async {
        response = await api.call('quotes', {
          'search': searchId,
          'offer': id,
          'child': learner,
          'objective': objective,
        });
      });
      final q = response;
      if (q == null) return;
      if (!mounted || searchId != feed.id || child?['id'] != learner) return;
      final confirm = await sheet<bool>(
        'Votre devis',
        (ctx) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            bold("${r['name']} · ${r['subject']}"),
            txt("${child!['nickname']} · ${home!['label']} à ${home!['area']}"),
            txt(dateStr(q['start'])),
            space,
            panel(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  bold('Objectif partagé après confirmation', 14, green),
                  gap,
                  txt(q['objective'] ?? objective),
                ],
              ),
              color: mint,
              padding: 14,
            ),
            space,
            breakdown(q['price']),
            space,
            txt(
              'Valable jusqu’au ${dateStr(q['expires'])}. Paiement direct après la séance. Annulation gratuite avant le démarrage. Un adulte doit être présent. Après confirmation et au plus tôt une heure avant le cours, le répétiteur pourra consulter et mémoriser votre adresse.',
              14,
              muted,
            ),
            space,
            button('Envoyer la demande', () => Navigator.pop(ctx, true)),
          ],
        ),
      );
      if (confirm == true &&
          mounted &&
          searchId == feed.id &&
          child?['id'] == learner) {
        if (!feed.items.any((e) => e['id'] == id)) {
          say('Cette offre n’est plus disponible. Relancez la recherche.');
          return;
        }
        await run(() async {
          await api.call('bookings', {'quote': q['id'], 'child': learner});
          await visit(1);
        });
      }
    }
  }

  Widget breakdown(Data p) => panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        txt("${p['duration']} min à ${money(p['hourly'])} CFA par heure"),
        txt("Cours · ${money(p['course'])}"),
        txt("Déplacement · ${money(p['travel'])}"),
        const Divider(),
        bold("Total · ${money(p['total'])} CFA", 21, green),
      ],
    ),
    color: paper,
  );
}

class _ObjectiveChoice extends StatefulWidget {
  const _ObjectiveChoice({required this.suggestion, required this.teacher});
  final String suggestion, teacher;
  @override
  State<_ObjectiveChoice> createState() => _ObjectiveChoiceState();
}

class _ObjectiveChoiceState extends State<_ObjectiveChoice> {
  final input = TextEditingController();
  static const undecided = 'À préciser avec le répétiteur';
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = input.text.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        txt('Que souhaitez-vous travailler avec ${widget.teacher} ?', 16),
        gap,
        txt(
          'Seul le texte choisi sera partagé avec le répétiteur après confirmation du cours. Évitez les noms, les adresses et les coordonnées.',
          14,
          muted,
        ),
        space,
        TextField(
          controller: input,
          maxLength: 160,
          minLines: 2,
          maxLines: 4,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'Objectif du cours',
            hintText: 'Ex. Calculer une puissance électrique',
          ),
        ),
        if (widget.suggestion.isNotEmpty && input.text != widget.suggestion)
          TextButton.icon(
            onPressed: () {
              setState(() => input.text = widget.suggestion);
            },
            icon: const Icon(Icons.edit_note),
            label: const Text('Relire l’objectif du foyer'),
          ),
        gap,
        button(
          'Utiliser cet objectif',
          text.isEmpty || input.text.runes.length > 160
              ? null
              : () => Navigator.pop(context, text),
        ),
        gap,
        button(
          undecided,
          () => Navigator.pop(context, undecided),
          secondary: true,
        ),
      ],
    );
  }
}

/// Charge les créneaux uniquement à l'ouverture, jamais à chaque signal GPS.
class _SlotPicker extends StatefulWidget {
  const _SlotPicker({
    super.key,
    required this.api,
    required this.searchId,
    required this.offer,
    required this.duration,
    required this.selected,
    required this.onSelected,
  });
  final Api api;
  final String searchId, offer;
  final int duration;
  final DateTime? selected;
  final ValueChanged<DateTime> onSelected;
  @override
  State<_SlotPicker> createState() => _SlotPickerState();
}

class _SlotPickerState extends State<_SlotPicker> {
  bool loading = false, visible = false;
  String? error;
  Map<DateTime, List<DateTime>>? dates;
  int? total;
  static const weekdays = [
    'Lundi',
    'Mardi',
    'Mercredi',
    'Jeudi',
    'Vendredi',
    'Samedi',
    'Dimanche',
  ];
  Future<void> load() async {
    if (loading) return;
    setState(() {
      loading = true;
      visible = true;
      error = null;
    });
    try {
      final uri = Uri(
        path: 'searches/${widget.searchId}/slots',
        queryParameters: {'offer': widget.offer},
      );
      final result = await widget.api.call(uri.toString());
      if (!mounted) return;
      if (result is! Map ||
          result['offer'] != widget.offer ||
          result['duration'] != widget.duration ||
          result['timezone'] != 'Africa/Abidjan' ||
          result['slots'] is! List ||
          result['total'] is! int)
        throw 'Agenda indisponible. Réessayez.';
      final days = <DateTime, List<DateTime>>{};
      for (final raw in result['slots']) {
        final slot = DateTime.tryParse(raw)?.toUtc();
        if (slot == null) continue;
        final day = DateTime.utc(slot.year, slot.month, slot.day);
        (days[day] ??= []).add(slot);
      }
      dates = days;
      total = result['total'];
    } on SessionExpired {
      error = 'Session expirée. Fermez cette fiche et reconnectez-vous.';
    } catch (e) {
      error = e is String
          ? e
          : 'Impossible de charger l’agenda. Vérifiez votre connexion.';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  String dayTitle(DateTime day) =>
      '${weekdays[day.weekday - 1]} ${two(day.day)}/${two(day.month)}';
  String time(DateTime d) => '${two(d.hour)} h ${two(d.minute)}';
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        button(
          visible ? 'Masquer les créneaux' : 'Voir les créneaux',
          loading
              ? null
              : () {
                  if (!visible && dates == null) {
                    load();
                    return;
                  }
                  setState(() => visible = !visible);
                },
          icon: Icons.calendar_month_outlined,
          secondary: true,
        ),
        if (visible) ...[
          space,
          if (loading)
            const LinearProgressIndicator(
              semanticsLabel: 'Chargement des créneaux',
            )
          else if (error != null) ...[
            Semantics(
              liveRegion: true,
              child: txt(error!, 14, Theme.of(context).colorScheme.error),
            ),
            gap,
            button('Réessayer', load, secondary: true),
          ] else if (dates!.isEmpty)
            txt(
              'Aucun créneau compatible dans les sept prochains jours. Essayez une autre date via Planifier.',
              14,
              muted,
            )
          else ...[
            bold('Prochains créneaux · 7 jours', 17),
            gap,
            txt(
              '${widget.duration} min · ${money(total)} CFA avec déplacement',
              14,
              green,
            ),
            gap,
            txt(
              'Heure d’Abidjan. Choisir un horaire relance la recherche en mode planifié. Aucune séance ne sera réservée.',
              14,
              muted,
            ),
            for (final day in dates!.entries) ...[
              space,
              bold(dayTitle(day.key), 15),
              gap,
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final slot in day.value)
                    Semantics(
                      label: dayTitle(day.key),
                      button: true,
                      child: button(
                        time(slot),
                        widget.selected == slot
                            ? null
                            : () => widget.onSelected(slot),
                        secondary: true,
                        icon: widget.selected == slot ? Icons.check : null,
                      ),
                    ),
                ],
              ),
            ],
          ],
        ],
      ],
    );
  }
}

class _PublicTutor extends StatefulWidget {
  const _PublicTutor({
    required super.key,
    required this.api,
    required this.searchId,
    required this.item,
  });
  final Api api;
  final String searchId;
  final Data item;

  @override
  State<_PublicTutor> createState() => _PublicTutorState();
}

class _PublicTutorState extends State<_PublicTutor> {
  late Future<Data> profile = load();

  Future<Data> load() async {
    final uri = Uri(
      path: 'searches/${widget.searchId}/profile',
      queryParameters: {'offer': widget.item['id']},
    );
    final p = await widget.api.call(uri.toString());
    if (p is! Data ||
        p['offer'] != widget.item['id'] ||
        p['tutor'] != widget.item['tutor'] ||
        p['offers'] is! List ||
        p['badges'] is! List) {
      throw 'Profil indisponible';
    }
    return p;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Data>(
    future: profile,
    builder: (_, snapshot) {
      final item = widget.item;
      final p = snapshot.data ?? item;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              avatar(p['name'], 66),
              space,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    bold(p['name'], 22),
                    txt("${item['subject']} · ${item['grade']}"),
                    txt(p['language'], 14, muted),
                  ],
                ),
              ),

              if (snapshot.hasData)
                _SaveFavorite(
                  api: widget.api,
                  profile: p,
                  searchId: widget.searchId,
                ),
            ],
          ),
          gap,
          if (p['bio'] != '') txt(p['bio']),
          gap,
          if (snapshot.hasError)
            OutlinedButton(
              onPressed: () => setState(() => profile = load()),
              child: const Text('Détails indisponibles · Réessayer'),
            )
          else if (!snapshot.hasData)
            const LinearProgressIndicator(
              semanticsLabel: 'Chargement du profil',
            )
          else ...[
            _catalogue(p, selected: item['id']),
          ],
        ],
      );
    },
  );
}

class _ZoneFocus extends StatefulWidget {
  const _ZoneFocus({
    required super.key,
    required this.zones,
    required this.builder,
  });
  final List<Data> zones;
  final Widget Function(Data?, ValueChanged<String?>) builder;

  @override
  State<_ZoneFocus> createState() => _ZoneFocusState();
}

class _ZoneFocusState extends State<_ZoneFocus> {
  String? zoneId;

  @override
  void didUpdateWidget(_ZoneFocus oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.zones.any((z) => z['id'] == zoneId)) zoneId = null;
  }

  @override
  Widget build(BuildContext context) => widget.builder(
    widget.zones.where((z) => z['id'] == zoneId).firstOrNull,
    (id) => setState(() => zoneId = id),
  );
}
