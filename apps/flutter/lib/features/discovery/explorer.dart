part of '../../main.dart';

const _searchOrders = {
  'subjects': 'Matières en priorité',
  'near': 'Distance croissante',
  'price_asc': 'Prix total croissant',
  'price_desc': 'Prix total décroissant',
  'rating': 'Meilleures notes',
  'fresh': 'Position la plus récente',
  'relevance': 'Score personnalisé',
};
const _criteria = ['Proximité', 'Matières', 'Disponibilité', 'Avis', 'Budget'];

extension Discovery on AppState {
  List<String> get requestedSubjects {
    final catalog = (me?['subjects'] as List? ?? const [])
        .whereType<String>()
        .toSet();
    if (catalog.length == 1) return catalog.toList();
    return feed.selectedSubjects.where(catalog.contains).toList();
  }

  String get subjectSummary => requestedSubjects.length > 2
      ? '${requestedSubjects.length} matières'
      : requestedSubjects.join(' · ');

  Future<void> pickSubjects() async {
    final choices = (me!['subjects'] as List).whereType<String>().toSet();
    final draft = requestedSubjects.toSet();
    var query = '';
    final current = generation;
    final learner = child!;
    final result = await sheet<List<String>>(
      tr('Matières recherchées', 'Requested subjects'),
      (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final visible = choices.where((s) => s.toLowerCase().contains(query));
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              txt(
                "Choisissez une ou plusieurs matières pour ${learner['nickname']} en ${learner['grade']}.",
                15,
                muted,
              ),
              space,
              TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  labelText: 'Filtrer les matières',
                ),
                onChanged: (s) => set(() => query = s.trim().toLowerCase()),
              ),
              gap,
              if (draft.isNotEmpty)
                TextButton(
                  onPressed: () => set(draft.clear),
                  child: Text('Tout effacer · ${draft.length}/20'),
                ),
              if (visible.isEmpty)
                txt('Aucune matière trouvée. Modifiez le filtre.'),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(ctx).height * .38,
                ),
                child: SingleChildScrollView(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final name in visible)
                        FilterChip(
                          label: Text(name),
                          selected: draft.contains(name),
                          selectedColor: mint,
                          onSelected:
                              draft.length == 20 && !draft.contains(name)
                              ? null
                              : (checked) => set(() {
                                  if (checked) {
                                    draft.add(name);
                                  } else {
                                    draft.remove(name);
                                  }
                                }),
                        ),
                    ],
                  ),
                ),
              ),
              space,
              button(
                tr('Rechercher', 'Search'),
                draft.isEmpty ? null : () => Navigator.pop(ctx, draft.toList()),
                icon: Icons.search,
              ),
            ],
          );
        },
      ),
    );
    if (result == null ||
        !mounted ||
        generation != current ||
        learner['id'] != child?['id'] ||
        tab != 0)
      return;
    change(() {
      feed.selectedSubjects
        ..clear()
        ..addAll(result);
    });
    await search();
  }

  Future<void> search({String? replacement}) async {
    final subjects = requestedSubjects;
    if (home?['id'] == null ||
        child?['id'] == null ||
        (child?['grade'] as String? ?? '').trim().isEmpty ||
        subjects.isEmpty) {
      feed.stop();
      return;
    }
    subject = subjects.first;
    await feed.search({
      ...feed.preferences(planned: start != null),
      if (replacement != null) 'replacement': replacement,
      'home': home!['id'],
      'grade': child!['grade'],
      if (subjects.length == 1) 'subject': subject else 'subjects': subjects,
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
    final session = generation;
    var order = feed.sort, name = feed.publicName;
    var grid = feed.grid;
    int stars = feed.minRating;
    var weights = [...feed.weights];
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
            TextFormField(
              initialValue: name,
              decoration: const InputDecoration(
                labelText: 'Nom public du répétiteur',
              ),
              maxLength: 40,
              onChanged: (value) => name = value.trim(),
            ),
            DropdownButtonFormField<int>(
              initialValue: stars,
              decoration: const InputDecoration(labelText: 'Note minimale'),
              isExpanded: true,
              items: [
                for (int i = 0; i <= 5; i++)
                  DropdownMenuItem(
                    value: i,
                    child: Text(i == 0 ? 'Toutes les notes' : '$i / 5'),
                  ),
              ],
              onChanged: (v) => set(() => stars = v!),
            ),
            space,
            DropdownButtonFormField<String>(
              initialValue: order,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Trier par'),
              items: [
                for (final entry in _searchOrders.entries)
                  if (start == null || !['near', 'fresh'].contains(entry.key))
                    DropdownMenuItem(
                      value: entry.key,
                      child: Text(entry.value),
                    ),
              ],
              onChanged: (v) => set(() => order = v!),
            ),
            if (order == 'relevance') ...[
              space,
              txt(
                'Le score sur 100 combine la tranche de distance, la part des matières couvertes, la disponibilité confirmée par le calendrier ou le signal, la note moyenne (moitié des points sans avis) et la part du budget non dépensée.',
                14,
                muted,
              ),
              if (start != null)
                txt(
                  'En mode planifié, le poids de la proximité est redistribué proportionnellement.',
                  14,
                  muted,
                ),
              for (int i = 0; i < weights.length; i++) ...[
                gap,
                bold('${_criteria[i]} · ${weights[i]} %'),
                Slider(
                  value: weights[i].toDouble(),
                  max: 100,
                  divisions: 20,
                  onChanged: (v) => set(() => weights[i] = v.round()),
                ),
              ],
              txt(
                'Total ${weights.reduce((a, b) => a + b)} % · cible 100 %',
                14,
                muted,
              ),
              if (start != null && weights.first == 100)
                txt('Choisissez au moins un critère autre que la proximité.'),
              TextButton(
                onPressed: () => set(() => weights = [...Feed.standardWeights]),
                child: const Text('Poids par défaut'),
              ),
            ],
            SwitchListTile(
              value: grid,
              title: const Text('Grille sur écran large'),
              onChanged: (v) => set(() => grid = v),
            ),
            space,
            button(
              'Appliquer',
              budgetError == null &&
                      (order != 'relevance' ||
                          (weights.reduce((a, b) => a + b) == 100 &&
                              (start == null || weights.first < 100)))
                  ? () => Navigator.pop(ctx, true)
                  : null,
            ),
            gap,
            button('Réinitialiser', () {
              km = 5000;
              limit = 1000000;
              lang = '';
              order = 'subjects';
              stars = 0;
              name = '';
              grid = false;
              weights = Feed.standardWeights;
              Navigator.pop(ctx, true);
            }, secondary: true),
          ],
        ),
      ),
    );
    if (ok == true && mounted && generation == session && tab == 0) {
      change(() {
        feed.sort = order;
        feed.publicName = name;
        feed.minRating = stars;
        feed.weights = weights;
        feed.grid = grid;
        radius = km;
        budget = limit;
        language = lang.trim();
      });
      search();
    }
  }

  Future<void> select(int i) async {
    if (i == 1) return pickSubjects();
    final values = [
      homes.map((h) => "${h['label']} · ${h['area']}").toList(),
      me!['subjects'],
      children.map((x) => "${x['nickname']} · ${x['grade']}").toList(),
      ['60 min', '90 min', '120 min'],
    ];
    if (i == 0 || i == 2) {
      final index = await sheet<int>(
        i == 0 ? 'Où aura lieu le cours ?' : 'Élève et classe',
        (ctx) => Column(
          children: [
            for (int j = 0; j < values[i].length; j++)
              ListTile(
                title: txt(values[i][j]),
                subtitle: i == 0
                    ? txt(
                        homes[j]['confirmed'] == true
                            ? 'Point confirmé'
                            : 'Zone approximative',
                        13,
                        muted,
                      )
                    : null,
                selected: i == 0
                    ? (home?['id'] == homes[j]['id'])
                    : (child?['id'] == children[j]['id']),
                onTap: () => Navigator.pop(ctx, j),
              ),
            if (i == 0)
              TextButton.icon(
                icon: const Icon(Icons.gps_fixed),
                label: const Text('Utiliser ma position GPS'),
                onPressed: () => Navigator.pop(ctx, -1),
              ),
          ],
        ),
      );
      if (index == null || !mounted || tab != 0) return;
      if (index == -1) {
        await run(
          () => newAddress(
            preferred: serviceAreas.contains(home?['area'])
                ? home!['area']
                : null,
            preferGps: true,
          ),
        );
        return;
      }
      change(() {
        if (i == 0) {
          home = homes[index];
        } else {
          child = children[index];
        }
      });
      await search();
      return;
    }
    final v = await choose('Durée', values[3]);
    if (v == null || !mounted || tab != 0) return;
    change(() => duration = int.parse(v.split(' ').first));
    await search();
  }

  Widget selector(int i, {VoidCallback? onTap}) {
    final label = ['Lieu du cours', 'Matières', 'Élève · Classe', 'Durée'][i];
    final value = [
      "${home!['label']} · ${home!['area']}",
      subjectSummary,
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

  Widget modes({bool stretch = false}) {
    Widget option(bool now) {
      final selected = now == (start == null);
      return Semantics(
        selected: selected,
        child: TextButton.icon(
          style: TextButton.styleFrom(
            backgroundColor: selected ? green : Colors.transparent,
            foregroundColor: selected ? Colors.white : green,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            minimumSize: const Size(48, 44),
          ),
          onPressed: now
              ? () {
                  change(() => start = null);
                  search();
                }
              : plan,
          icon: Icon(
            now ? Icons.bolt_rounded : Icons.calendar_month_outlined,
            size: 19,
          ),
          label: Text(
            now
                ? tr('Maintenant', 'Now')
                : start == null
                ? tr('Planifier', 'Schedule')
                : dateStr(start!.toIso8601String()),
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      );
    }

    final vertical = stretch && MediaQuery.textScalerOf(context).scale(16) > 20;
    return panel(
      vertical
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [option(true), option(false)],
            )
          : Row(
              mainAxisSize: stretch ? MainAxisSize.max : MainAxisSize.min,
              children: [
                for (final now in [true, false])
                  if (stretch) Expanded(child: option(now)) else option(now),
              ],
            ),
      color: const Color(0xffe8f6f0),
      edge: const Color(0xffd2eae1),
      padding: 3,
      radius: 16,
    );
  }

  Widget locateNational({bool parent = true, bool compact = false}) {
    Future<void> locate() async {
      final current = generation;
      final area = await sheet<String>(
        'Se repérer en Côte d’Ivoire',
        (_) => NationalLocator(
          api: api,
          city: city,
          areas: serviceAreas,
          allowAddress: parent,
        ),
      );
      if (mounted && current == generation && parent && area != null)
        await run(() => newAddress(preferred: area));
    }

    final label = tr('Me situer', 'Locate me');
    const icon = Icon(Icons.my_location_outlined, size: 20);
    if (compact)
      return IconButton(
        tooltip: label,
        icon: icon,
        onPressed: locate,
        color: green,
      );
    return TextButton.icon(onPressed: locate, icon: icon, label: Text(label));
  }

  Widget _searchActions(Widget filters) => LayoutBuilder(
    builder: (context, box) {
      final compact =
          box.maxWidth < 375 || MediaQuery.textScalerOf(context).scale(16) > 19;
      return Row(
        children: [
          Flexible(fit: FlexFit.tight, child: filters),
          gap,
          locateNational(compact: compact),
          const SizedBox(
            height: 20,
            child: VerticalDivider(width: 10, color: line),
          ),
          ListenableBuilder(
            listenable: feed,
            builder: (_, _) {
              final showing = showMap && feed.items.isNotEmpty;
              final label = showing
                  ? tr('Liste', 'List')
                  : tr('Zones', 'Areas');
              final icon = Icon(
                showing ? Icons.view_list_outlined : Icons.layers_outlined,
                size: 20,
              );
              final action = feed.items.isEmpty
                  ? null
                  : () => change(() => showMap = !showMap);
              if (compact)
                return IconButton(
                  tooltip: label,
                  onPressed: action,
                  icon: icon,
                  color: green,
                );
              return TextButton.icon(
                onPressed: action,
                icon: icon,
                label: Text(label),
              );
            },
          ),
        ],
      );
    },
  );

  Widget useCurrentLocation() => TextButton.icon(
    onPressed: busy
        ? null
        : () => run(
            () => newAddress(
              preferred: serviceAreas.contains(home?['area'])
                  ? home!['area']
                  : null,
              preferGps: true,
            ),
          ),
    icon: const Icon(Icons.gps_fixed),
    label: Text(tr('Utiliser ma position GPS', 'Use my GPS position')),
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
        if (child != null) useCurrentLocation(),
        locateNational(),
        favorites,
        watchList,
      ]);
    if (requestedSubjects.isEmpty) {
      return page(tr('Trouver un répétiteur', 'Find a tutor'), [
        panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              selector(2),
              const Divider(color: line),
              selector(0),
              Wrap(
                spacing: 8,
                children: [useCurrentLocation(), locateNational()],
              ),
              const Divider(color: line),
              selector(3),
            ],
          ),
        ),
        space,
        txt(
          tr(
            'Vérifiez la classe et le lieu. Les répétiteurs qui enseignent le plus de matières demandées passent en premier. Pour un cours immédiat, la distance les départage.',
            'Check the grade and location. Tutors who cover more requested subjects appear first. For immediate lessons, closer tutors break ties.',
          ),
          15,
          muted,
        ),
        space,
        button(
          tr('Choisir les matières', 'Select subjects'),
          pickSubjects,
          icon: Icons.menu_book_outlined,
        ),
        Wrap(children: [favorites, watchList]),
      ]);
    }
    final filtered =
        feed.sort != 'subjects' ||
        feed.minRating > 0 ||
        feed.publicName.isNotEmpty ||
        budget != 1000000 ||
        language.isNotEmpty ||
        (start == null && radius != 5000);
    final filterBtn = TextButton.icon(
      onPressed: filters,
      style: TextButton.styleFrom(
        foregroundColor: green,
        backgroundColor: filtered ? mint : paper,
        minimumSize: const Size(48, 46),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      icon: const Icon(Icons.tune_rounded, size: 20),
      label: Text(
        budget != 1000000
            ? '≤ ${money(budget)}'
            : filtered
            ? tr('Filtres •', 'Filters •')
            : tr('Filtres', 'Filters'),
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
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
        modes(stretch: true),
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
                            bold(
                              "$subjectSummary · ${child!['grade']}",
                              15,
                              green,
                            ),
                            txt(
                              "${home!['area']} · $duration min${start == null ? ' · ${radius ~/ 1000} km' : ''}",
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
              _searchActions(filterBtn),
            ],
          ),
          padding: 8,
        ),
      ],
      if (feed.minRating > 0 ||
          feed.publicName.isNotEmpty ||
          language.isNotEmpty) ...[
        gap,
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            if (feed.minRating > 0)
              badge('Dès ${feed.minRating}/5', icon: Icons.star_rounded),
            if (feed.publicName.isNotEmpty)
              badge('Nom public', icon: Icons.person_search_rounded),
            if (language.isNotEmpty)
              badge(language, icon: Icons.translate_rounded),
          ],
        ),
      ],
      if (!home!['confirmed']) ...[
        gap,
        txt(
          'Zone approximative · Lieu à confirmer avant la demande',
          14,
          muted,
        ),
        useCurrentLocation(),
      ],
      SizedBox(height: desktop ? 20 : 10),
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
                    if (list.isNotEmpty && !feed.loading)
                      TextButton.icon(
                        onPressed: () => openTutorProfiles(reviewsOnly: true),
                        icon: const Icon(Icons.reviews_outlined),
                        label: Text(tr('Avis vérifiés', 'Verified reviews')),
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
              if (feed.sort != 'subjects')
                txt('Tri · ${_searchOrders[feed.sort]}', 14, muted),
              if (requestedSubjects.length > 1) ...[
                gap,
                txt(
                  feed.sort != 'subjects'
                      ? 'Chaque devis concerne une seule matière.'
                      : 'Priorité au nombre de matières enseignées en ${child!['grade']}, ${start == null ? 'puis à la proximité' : 'dans votre secteur'}. Chaque devis concerne une seule matière.',
                  14,
                  muted,
                ),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final name in requestedSubjects)
                      ActionChip(label: Text(name), onPressed: pickSubjects),
                  ],
                ),
              ],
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
              if (feed.grid && desktop)
                LayoutBuilder(
                  builder: (context, box) {
                    final columns = (box.maxWidth / 390).floor().clamp(1, 3);
                    return Wrap(
                      spacing: 16,
                      runSpacing: 16,
                      children: [
                        for (int i = 0; i < list.length; i++)
                          SizedBox(
                            width:
                                (box.maxWidth - 16 * (columns - 1)) / columns,
                            child: card(
                              list[i],
                              i == 0,
                              selected != null &&
                                  list[i]['zone'] == selected['id'],
                            ),
                          ),
                      ],
                    );
                  },
                )
              else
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
            if (!desktop || feed.grid)
              return ListView(
                controller: scroll,
                padding: const EdgeInsets.all(16),
                children: [
                  ...top,
                  if ((showMap || desktop) && list.isNotEmpty) ...[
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
            Align(
              alignment: Alignment.centerLeft,
              child: badge(
                "${child!['grade']} · $duration min",
                icon: Icons.school_outlined,
              ),
            ),
            space,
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
        color: const Color(0xffeffaf5),
        edge: const Color(0xffc4e9d8),
      );
    }
    final failed = feed.error.isNotEmpty || feed.offline;
    final shorter = duration == 120 ? 90 : 60;
    final wider = radius == 2000 ? 5000 : 10000;
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: failed ? warm : mint,
                radius: 24,
                child: Icon(
                  failed
                      ? Icons.cloud_off_outlined
                      : Icons.travel_explore_rounded,
                  size: 26,
                  color: green,
                ),
              ),
              space,
              Expanded(
                child: bold(
                  "${home!['area']}${start == null ? ' · ${radius ~/ 1000} km' : ''}",
                  15,
                  green,
                ),
              ),
            ],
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
              "$subjectSummary · ${child!['grade']} · $duration min${budget == 1000000 ? '' : ' · ${money(budget)} maximum'}",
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
                'Essayez une séance plus courte en gardant le même budget.',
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
      color: failed ? Colors.white : const Color(0xffeffaf5),
      edge: failed ? line : const Color(0xffc4e9d8),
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
                    bold("${r['subject']} · ${r['grade']}", 14, green),
                  ],
                ),
              ),
              if (first &&
                  ['subjects', 'near'].contains(feed.sort) &&
                  live &&
                  roomy &&
                  requestedSubjects.length == 1)
                badge(
                  'Le plus proche',
                  bg: warm,
                  fg: ink,
                  icon: Icons.near_me_rounded,
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (r['score'] != null || r.containsKey('rating')) ...[
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (r['score'] != null)
                  badge(
                    "Score · ${r['score']} / 100",
                    icon: Icons.tune_rounded,
                  ),
                if (r.containsKey('rating'))
                  badge(
                    r['rating'] == null
                        ? 'Aucun avis'
                        : "Note · ${r['rating'].toStringAsFixed(1)} / 5",
                    icon: Icons.star_rounded,
                    bg: paper,
                    fg: ink,
                  ),
              ],
            ),
            gap,
          ],
          if (requestedSubjects.length > 1) ...[
            badge(
              '${_matched(r).length}/${requestedSubjects.length} matières · ${_matched(r).map((x) => x['subject']).join(' · ')}',
              icon: Icons.school_outlined,
            ),
            gap,
            for (final match in _matched(r))
              TextButton(
                onPressed: () => detail({...r, ...match}),
                child: Text(
                  "${match['subject']} · ${money(match['price']['total'])} →",
                ),
              ),
          ],
          if (highlighted) ...[
            badge(
              'Zone sélectionnée',
              icon: Icons.check_circle,
              bg: green,
              fg: Colors.white,
            ),
            gap,
          ],
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              badge(
                r['band'] ?? 'Dessert votre quartier',
                icon: Icons.location_on_outlined,
              ),
              if (first &&
                  ['subjects', 'near'].contains(feed.sort) &&
                  live &&
                  !roomy &&
                  requestedSubjects.length == 1)
                badge(
                  'Le plus proche',
                  bg: warm,
                  fg: ink,
                  icon: Icons.near_me_rounded,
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
                      child: bold(money(r['price']['total']), 23, green),
                    ),
                    if (requestedSubjects.length > 1)
                      txt(r['subject'], 14, green),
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

  Future<void> openTutorProfiles({bool reviewsOnly = false}) async {
    if (!parent) return;
    final owner = generation;
    if (tab != 0) await visit(0);
    if (!mounted || owner != generation || !parent || tab != 0) return;
    if (child == null ||
        home == null ||
        requestedSubjects.isEmpty ||
        (child?['grade'] as String? ?? '').trim().isEmpty) {
      say('Choisissez un élève, sa classe, les matières et le lieu du cours.');
      return;
    }
    final session = feed.epoch;
    final learner = child!['id'];
    final place = home!['id'];
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(
            title: Text(reviewsOnly ? 'Avis vérifiés' : 'Profils compatibles'),
          ),
          body: SafeArea(
            child: TutorProfiles(
              feed: feed,
              subjects: List.of(requestedSubjects),
              grade: child!['grade'],
              area: home!['area'],
              duration: duration,
              reviewsOnly: reviewsOnly,
            ),
          ),
        ),
      ),
    );
    if (!mounted ||
        owner != generation ||
        !parent ||
        tab != 0 ||
        id == null ||
        feed.epoch != session ||
        child?['id'] != learner ||
        home?['id'] != place)
      return;
    final selected = _currentOffer(id);
    if (selected == null) {
      say('Cette offre a expiré. Actualisez la recherche.');
      return;
    }
    await detail(selected);
  }

  List<Data> _matched(Data row) =>
      (row['matches'] as List?)?.whereType<Data>().toList() ?? [row];

  Data? _currentOffer(String id) {
    for (final row in feed.items.whereType<Data>()) {
      if (row['id'] == id) return row;
      for (final match in _matched(row)) {
        if (match['id'] == id) return {...row, ...match};
      }
    }
    return null;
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
          final current = _currentOffer(id);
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
                for (final a in current['reviews']) ...[
                  txt("${a['rating']}/5 · ${a['review']}"),
                  if (a['reply'] != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 0, 8),
                      child: txt(
                        "Réponse du répétiteur · ${a['reply']}",
                        14,
                        green,
                      ),
                    ),
                ],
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
      final match = _currentOffer(id);
      if (match == null ||
          DateTime.tryParse(match['start'] ?? '')?.toUtc() != selected) {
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
          _currentOffer(id) == null) {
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
        if (_currentOffer(id) == null) {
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
        if (p['course'] is int &&
            p['travel'] is int &&
            p['course'] + p['travel'] == p['total'])
          TravelEstimate(
            course: p['course'],
            travel: p['travel'],
            teacher: false,
          ),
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
            TutorActivity(rates: p['activityRates'] as Data?),
            gap,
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

class TutorActivity extends StatelessWidget {
  const TutorActivity({super.key, this.rates});
  final Data? rates;

  String metric(String field) {
    final value = rates?[field];
    if (value is! int || value < 0 || value > 100)
      return 'Données insuffisantes';
    return '$value %';
  }

  @override
  Widget build(BuildContext context) => panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bold('Activité sur 90 jours', 16),
        gap,
        txt('Ponctualité · ${metric("punctuality")}', 14),
        txt('Taux de réponse · ${metric("response")}', 14),
        gap,
        txt(
          'Chaque taux nécessite au moins 5 observations et 3 familles distinctes.',
          13,
          muted,
        ),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Comment lire ces taux ?'),
          children: [
            txt(
              'La ponctualité compare l’arrivée signalée par le répétiteur à l’heure prévue des séances terminées avec démarrage par code. La position réelle n’est pas contrôlée.',
              14,
            ),
            gap,
            txt(
              'Les réponses incluent les acceptations, refus et contre-propositions. Une demande sans réponse est comptée après son échéance, sauf annulation du parent.',
              14,
            ),
          ],
        ),
      ],
    ),
    padding: 12,
    color: paper,
  );
}

int? _declaredYears(Data row) {
  final fields = row['qualifications'];
  final value = fields is Data ? fields['years'] : null;
  return value is int && value >= 0 && value <= 80 ? value : null;
}

bool _degreeListed(Data row) =>
    row['qualifications'] is Data &&
    row['qualifications']['degreeListed'] == true;

/// Toutes les données proviennent de la même recherche active.
class TutorProfiles extends StatefulWidget {
  const TutorProfiles({
    super.key,
    required this.feed,
    required this.subjects,
    required this.grade,
    required this.area,
    required this.duration,
    this.reviewsOnly = false,
  });
  final Feed feed;
  final List<String> subjects;
  final String grade, area;
  final int duration;
  final bool reviewsOnly;
  @override
  State<TutorProfiles> createState() => _TutorProfilesState();
}

class _TutorProfilesState extends State<TutorProfiles> {
  late final int epoch;
  late String subject;
  late bool rated;
  final chosen = <String>{};
  bool comparing = false;
  bool degree = false;
  int minimumYears = 0;

  @override
  void initState() {
    super.initState();
    epoch = widget.feed.epoch;
    subject = widget.subjects.first;
    rated = widget.reviewsOnly;
    widget.feed.addListener(refresh);
  }

  @override
  void dispose() {
    widget.feed.removeListener(refresh);
    super.dispose();
  }

  List<Data> offers() {
    if (widget.feed.epoch != epoch || widget.feed.error.isNotEmpty) return [];
    final result = <Data>[];
    final seen = <String>{};
    for (final item in widget.feed.items.whereType<Data>()) {
      if ((degree && !_degreeListed(item)) ||
          (minimumYears > 0 && (_declaredYears(item) ?? -1) < minimumYears) ||
          item['area'] != widget.area ||
          item['grade'] != widget.grade ||
          item['tutor'] is! String ||
          (rated && (item['reviews'] as List? ?? const []).isEmpty))
        continue;
      final matches = (item['matches'] as List? ?? [item]).whereType<Data>();
      final compatible = matches
          .where(
            (m) =>
                m['subject'] == subject &&
                m['price']?['duration'] == widget.duration &&
                m['id'] is String,
          )
          .firstOrNull;
      if (compatible != null && seen.add(item['tutor']))
        result.add({...item, ...compatible});
    }
    return result;
  }

  void refresh() {
    if (!mounted) return;
    setState(() {
      chosen.retainAll(offers().map((r) => r['id']).toSet());
      if (chosen.length < 2) comparing = false;
    });
  }

  void resetFilter() {
    chosen.clear();
    comparing = false;
  }

  Widget profile(Data row) {
    final reviews = (row['reviews'] as List? ?? const [])
        .whereType<Data>()
        .toList();
    final total = row['count'] ?? reviews.length;
    final price = row['price'];
    final checked = chosen.contains(row['id']);
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            runSpacing: 4,
            spacing: 8,
            children: [
              bold(row['name'], 18),
              bold(money(price['total']), 17, green),
            ],
          ),
          gap,
          txt(
            "${row['subject']} · ${row['grade']} · ${row['band'] ?? 'Secteur desservi'}",
            14,
            muted,
          ),
          txt("Déplacement inclus · ${money(price['travel'])}", 14, muted),
          if (row['start'] != null)
            txt("Créneau proposé · ${dateStr(row['start'])} GMT", 14, muted),
          gap,
          if (_degreeListed(row))
            txt('Diplôme renseigné sur la fiche', 14, green),
          if (_declaredYears(row) case final int years)
            txt('Expérience déclarée · $years ${years > 1 ? "ans" : "an"}', 14),
          if (reviews.isNotEmpty) ...[
            bold('$total avis vérifiés', 15, green),
            if (total > reviews.length)
              txt(
                'Les ${reviews.length} plus récents sont affichés.',
                13,
                muted,
              ),
            for (final a in reviews.take(1)) ...[
              txt("${a['rating']}/5 · ${a['review']}"),
              if (a['reply'] != null) txt("Réponse · ${a['reply']}", 14, green),
            ],
            if (reviews.length > 1)
              ExpansionTile(
                key: ValueKey(row['id']),
                tilePadding: EdgeInsets.zero,
                title: const Text('Autres avis'),
                children: [
                  for (final a in reviews.skip(1))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: txt("${a['rating']}/5 · ${a['review']}"),
                      subtitle: a['reply'] == null
                          ? null
                          : txt("Réponse · ${a['reply']}", 14, green),
                    ),
                ],
              ),
          ] else
            txt('Aucun avis publié', 14, muted),
          if (!comparing)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: checked,
              onChanged: !checked && chosen.length == 3
                  ? null
                  : (_) => setState(() {
                      if (checked) {
                        chosen.remove(row['id']);
                      } else {
                        chosen.add(row['id']);
                      }
                    }),
              title: const Text('Retenir pour comparer'),
            ),
          gap,
          button(
            'Profil et créneaux',
            () => Navigator.pop(context, row['id']),
            secondary: true,
          ),
        ],
      ),
      padding: 14,
      color: checked ? mint : Colors.white,
    );
  }

  @override
  Widget build(BuildContext context) {
    final all = offers();
    final items = comparing
        ? all.where((r) => chosen.contains(r['id'])).toList()
        : all;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1100),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            bold(
              "${widget.grade} · ${widget.area} · ${widget.duration} min",
              18,
            ),
            gap,
            txt(
              'Comparez jusqu’à trois offres de même matière pour cet élève. Chaque avis concerne une séance terminée.',
              14,
              muted,
            ),
            gap,
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final name in widget.subjects)
                  ChoiceChip(
                    label: Text(name),
                    selected: subject == name,
                    onSelected: (_) => setState(() {
                      subject = name;
                      resetFilter();
                    }),
                  ),
                FilterChip(
                  label: const Text('Diplôme renseigné'),
                  selected: degree,
                  onSelected: (value) => setState(() {
                    degree = value;
                    resetFilter();
                  }),
                ),
                for (final years in [1, 3, 5])
                  FilterChip(
                    label: Text(
                      'Expérience ≥ $years ${years == 1 ? "an" : "ans"}',
                    ),
                    selected: minimumYears == years,
                    onSelected: (value) => setState(() {
                      minimumYears = value ? years : 0;
                      resetFilter();
                    }),
                  ),
                FilterChip(
                  label: const Text('Avec avis'),
                  selected: rated,
                  onSelected: (v) => setState(() {
                    rated = v;
                    resetFilter();
                  }),
                ),
              ],
            ),
            gap,
            if (degree || minimumYears > 0) ...[
              txt(
                'Filtres appliqués aux profils affichés selon les déclarations publiées par les répétiteurs. Les profils sans cette information sont écartés.',
                13,
                muted,
              ),
              gap,
            ],
            if (widget.feed.loading)
              const LinearProgressIndicator()
            else if (widget.feed.epoch != epoch || widget.feed.error.isNotEmpty)
              txt(
                'Cette recherche a changé ou est indisponible. Revenez aux résultats.',
              )
            else if (items.isEmpty)
              txt(
                degree || minimumYears > 0
                    ? 'Aucun profil ne correspond à ces filtres. Retirez un critère pour élargir la sélection.'
                    : rated
                    ? 'Aucun avis publié pour cette sélection. Désactivez « Avec avis » pour voir toutes les offres.'
                    : 'Aucune offre compatible dans cette recherche.',
              )
            else ...[
              if (widget.feed.offline)
                txt(
                  'Actualisation différée. Vérifiez le créneau avant toute demande.',
                  14,
                  muted,
                ),
              if (all.length > 1)
                button(
                  comparing
                      ? 'Modifier la sélection'
                      : 'Comparer · ${chosen.length}/3',
                  chosen.length < 2
                      ? null
                      : () => setState(() => comparing = !comparing),
                ),
              space,
              LayoutBuilder(
                builder: (context, box) {
                  final columns = box.maxWidth >= 920
                      ? 3
                      : box.maxWidth >= 610
                      ? 2
                      : 1;
                  final width = (box.maxWidth - 12 * (columns - 1)) / columns;
                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final row in items)
                        SizedBox(
                          key: ValueKey(row['id']),
                          width: width,
                          child: profile(row),
                        ),
                    ],
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}
