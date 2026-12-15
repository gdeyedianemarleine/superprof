part of '../../main.dart';

extension RecentSearches on AppState {
  Future<void> searchHistory() async {
    final current = generation;
    bool active() => mounted && parent && current == generation;
    const route = 'me/search-history';
    String? cursor;
    while (active()) {
      Data? response;
      await run(() async {
        response = await api.call(
          cursor == null ? route : '$route?before=$cursor',
        );
      });
      final page = response;
      if (!active() || page == null) return;
      final rows = List<Data>.from(page['items']);
      final action = await sheet<String>(
        'Mes recherches récentes',
        (ctx) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            txt(
              '20 recherches au maximum, pendant cette session uniquement (8 h au plus). Les noms recherchés, les lieux et les créneaux ne sont pas repris.',
              14,
              muted,
            ),
            space,
            if (rows.isEmpty) bold('Aucune recherche récente'),
            for (final row in rows) ...[
              panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _recentCriteria(row['criteria']),
                    gap,
                    txt(dateStr(row['created']), 14, muted),
                    TextButton.icon(
                      onPressed: () => Navigator.pop(ctx, row['id']),
                      icon: const Icon(Icons.replay),
                      label: const Text('Reprendre ces critères'),
                    ),
                  ],
                ),
              ),
              gap,
            ],
            if (page['next'] != null)
              button(
                'Plus anciennes',
                () => Navigator.pop(ctx, 'next'),
                secondary: true,
              ),
            if (cursor != null)
              button(
                'Retour au début',
                () => Navigator.pop(ctx, 'first'),
                secondary: true,
              ),
            if (rows.isNotEmpty)
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'clear'),
                child: const Text('Effacer l’historique'),
              ),
          ],
        ),
      );
      if (action == null || !active()) return;
      if (action == 'clear') {
        final clear = await sheet<bool>(
          'Effacer les recherches de cette session ?',
          (ctx) => Column(
            children: [
              txt('Vos alertes, réservations et favoris seront conservés.'),
              space,
              button(
                'Confirmer la suppression',
                () => Navigator.pop(ctx, true),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Annuler'),
              ),
            ],
          ),
        );
        if (clear == true && active()) {
          await run(() async {
            await api.call(route, {}, 'DELETE');
            if (active()) say('Historique effacé.');
          });
        }
        return;
      }
      if (action == 'next' || action == 'first') {
        cursor = action == 'first' ? null : page['next'];
        continue;
      }
      final Data criteria = rows.firstWhere(
        (r) => r['id'] == action,
      )['criteria'];
      await _replaySearch(criteria);
      return;
    }
  }

  Future<void> _replaySearch(
    Data filters, {
    String? replacementChild,
    String? replacement,
  }) async {
    final replacing = replacementChild != null;
    final locations = homes
        .where((h) => !replacing || h['confirmed'] == true)
        .toList();
    final current = generation;
    bool active() => mounted && parent && current == generation;
    final eligible = children
        .where(
          (c) =>
              c['grade'] == filters['grade'] &&
              (!replacing || c['id'] == replacementChild),
        )
        .toList();
    final subjects = List<String>.from(filters['subjects']);
    if (!subjects.every((s) => me!['subjects'].contains(s))) {
      say('Une matière n’est plus proposée. Modifiez votre recherche.');
      return;
    }
    if (replacing && eligible.isEmpty) {
      say(
        'La classe de cet élève a changé ou sa fiche est indisponible. Lancez une nouvelle recherche.',
      );
      return;
    }
    if (replacing && locations.isEmpty) {
      say(
        'Confirmez un lieu de cours dans vos adresses avant de chercher un remplaçant.',
      );
      return;
    }
    if (eligible.isEmpty || locations.isEmpty) {
      say(
        'Ajoutez un lieu et un élève en ${filters["grade"]} avant de relancer cette recherche.',
      );
      return;
    }
    Data? learner, address;
    DateTime? when;
    final ok = await sheet<bool>(
      replacing ? 'Trouver un remplaçant' : 'Confirmer une nouvelle recherche',
      (ctx) => StatefulBuilder(
        builder: (ctx, set) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (replacing) ...[
              txt(
                'Choisissez un autre répétiteur dans les résultats. Chaque demande nécessite un nouveau devis et un nouvel accord.',
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Planifier pour plus tard'),
                value: filters['planned'],
                onChanged: (value) => set(() {
                  filters['planned'] = value;
                  when = null;
                }),
              ),
            ],
            _recentCriteria(filters),
            space,
            bold('Pour quel élève ?'),
            for (final c in eligible)
              ListTile(
                title: Text(c['nickname']),
                selected: c == learner,
                trailing: c == learner ? const Icon(Icons.check) : null,
                onTap: () => set(() => learner = c),
              ),
            bold('Où aura lieu le cours ?'),
            for (final h in locations)
              ListTile(
                title: Text("${h['label']} · ${h['area']}"),
                selected: h == address,
                trailing: h == address ? const Icon(Icons.check) : null,
                onTap: () => set(() => address = h),
              ),
            if (filters['planned'])
              button(
                when == null
                    ? 'Choisir un nouveau créneau'
                    : dateStr(when!.toIso8601String()),
                () async {
                  final day = await showDatePicker(
                    context: ctx,
                    firstDate: DateTime.now(),
                    lastDate: DateTime.now().add(const Duration(days: 180)),
                  );
                  if (day == null || !ctx.mounted || !active()) return;
                  final time = await showTimePicker(
                    context: ctx,
                    initialTime: const TimeOfDay(hour: 10, minute: 0),
                    helpText: 'Heure à Abidjan',
                  );
                  if (time == null || !ctx.mounted || !active()) return;
                  set(
                    () => when = DateTime.utc(
                      day.year,
                      day.month,
                      day.day,
                      time.hour,
                      time.minute,
                    ),
                  );
                },
                secondary: true,
              ),
            if (when != null && !when!.isAfter(DateTime.now()))
              txt('Choisissez un créneau à venir.'),
            space,
            txt(
              'Le point du lieu choisi servira à rechercher des offres à jour. Aucune réservation automatique.',
              14,
              muted,
            ),
            space,
            button(
              filters['planned']
                  ? 'Rechercher pour ce créneau'
                  : 'Rechercher maintenant',
              address != null &&
                      learner != null &&
                      (filters['planned'] == false ||
                          when?.isAfter(DateTime.now()) == true)
                  ? () => Navigator.pop(ctx, true)
                  : null,
            ),
          ],
        ),
      ),
    );
    if (!active() || ok != true) return;
    change(() {
      feed.resetPreferences();
      feed.selectedSubjects
        ..clear()
        ..addAll(subjects);
      feed.sort = filters['sort'] ?? 'subjects';
      feed.weights = List<int>.from(filters['weights'] ?? Feed.standardWeights);
      feed.minRating = filters['minRating'] ?? 0;
      duration = filters['duration'];
      radius = filters['radius'];
      language = filters['language'] ?? '';
      budget = filters['budget'];
      child = learner;
      home = address;
      start = when;
    });
    if (tab == 0) {
      await search(replacement: replacement);
    } else {
      await visit(0, replacement: replacement);
    }
  }
}

Widget _recentCriteria(Data f) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    bold("${f['subjects'].join(' · ')} · ${f['grade']}"),
    gap,
    txt(
      [
        f['planned']
            ? 'Sur rendez-vous'
            : "Maintenant · ${f['radius'] ~/ 1000} km",
        "${f['duration']} min",
        if (f['budget'] != 1000000) "≤ ${money(f['budget'])} CFA",
        if ((f['language'] ?? '') != '') f['language'],
        if (f['minRating'] != null) "Dès ${f['minRating']}/5",
        _searchOrders[f['sort'] ?? 'subjects'],
      ].join(' · '),
      14,
      muted,
    ),
  ],
);
