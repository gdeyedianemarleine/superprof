part of '../../main.dart';

Widget _catalogue(Data p, {String? selected}) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final b in p['badges'])
          badge(b['label'], icon: Icons.verified_outlined),
      ],
    ),
    if (p["professional"] case final Data fields) ...[
      gap,
      ProfessionalCard(fields: fields),
      gap,
    ],
    ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: bold('Matières et tarifs', 16, green),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final o in p['offers']) ...[
          panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (selected != null && o['id'] == selected) ...[
                  badge('Votre sélection', icon: Icons.check),
                  gap,
                ],
                bold("${o['subject']} · ${o['grade']}"),
                txt("${o['area']} · ${money(o['hourly'])}/h", 14),
                txt(
                  "Déplacement inclus dans les totaux · ${money(o['travel'])}",
                  13,
                  muted,
                ),
                gap,
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final price in o['prices'])
                      badge(
                        "${price['duration']} min · ${money(price['total'])}",
                        bg: Colors.white,
                        fg: ink,
                      ),
                  ],
                ),
              ],
            ),
            color: selected != null && o['id'] == selected ? mint : paper,
            padding: 12,
          ),
          gap,
        ],
        if (selected != null)
          txt(
            'Pour choisir une autre offre, modifiez votre recherche. Le devis concerne votre sélection.',
            13,
            muted,
          ),
        space,
        for (final b in p['badges']) ...[
          bold(b['label'], 14, green),
          txt(b['scope'], 13, muted),
          gap,
        ],
      ],
    ),
  ],
);

extension TutorShortlist on AppState {
  Future<void> savedTutors() async {
    final current = generation;
    List<Data>? response;
    await run(() async {
      final data = await api.call('me/favorites');
      response = List<Data>.from(data['items']);
    });
    final items = response;
    if (!mounted || current != generation || items == null || tab != 0) return;
    final result = await sheet<String>(
      'Mes favoris',
      (_) => _SavedTutors(api: api, items: items),
    );
    if (result == 'expired' && mounted && current == generation)
      await run(() async => throw SessionExpired());
  }

  Future<void> compareTutors() async {
    final searchId = feed.id;
    final homeId = home!['id'];
    final minutes = duration;
    final result = await sheet<String>(
      'Comparer les offres',
      (_) => _Comparison(
        feed: feed,
        searchId: searchId,
        minutes: minutes,
        area: home!['area'],
        location: "${home!['label']} · ${home!['area']}",
      ),
    );
    if (!mounted ||
        result == null ||
        tab != 0 ||
        feed.id != searchId ||
        home?['id'] != homeId ||
        minutes != duration)
      return;
    final item = feed.items.where((b) => b['id'] == result).firstOrNull;
    if (item != null) await detail(item);
  }
}

class _SaveFavorite extends StatefulWidget {
  const _SaveFavorite({
    required this.api,
    required this.profile,
    required this.searchId,
  });
  final Api api;
  final Data profile;
  final String searchId;
  @override
  State<_SaveFavorite> createState() => _SaveFavoriteState();
}

class _SaveFavoriteState extends State<_SaveFavorite> {
  bool busy = false, saved = false;
  Future<void> save() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final response = await widget.api.call('me/favorites', {
        'search': widget.searchId,
        'offer': widget.profile['offer'],
      });
      if (!mounted) return;
      if (response['tutor'] != widget.profile['tutor'] ||
          response['saved'] != true)
        throw 'Enregistrement non confirmé.';
      saved = true;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Profil enregistré dans Favoris. Aucun suivi des déplacements.',
          ),
        ),
      );
    } on SessionExpired {
      if (mounted) Navigator.pop(context, 'expired');
    } catch (e) {
      if (mounted)
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Ajout impossible'),
            content: Text(
              e is String ? e : 'Vérifiez votre connexion et réessayez.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Fermer'),
              ),
            ],
          ),
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: saved ? 'Profil enregistré dans Favoris' : 'Ajouter aux favoris',
    onPressed: busy || saved ? null : save,
    icon: busy
        ? const SizedBox.square(
            dimension: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Icon(saved ? Icons.favorite : Icons.favorite_border, color: green),
  );
}

class _SavedTutors extends StatefulWidget {
  const _SavedTutors({required this.api, required this.items});
  final Api api;
  final List<Data> items;
  @override
  State<_SavedTutors> createState() => _SavedTutorsState();
}

class _SavedTutorsState extends State<_SavedTutors> {
  late final items = List<Data>.of(widget.items);
  String? removing, error;
  Future<void> remove(String tutor) async {
    if (removing != null) return;
    setState(() {
      removing = tutor;
      error = null;
    });
    try {
      final response = await widget.api.call(
        'me/favorites/$tutor',
        null,
        'DELETE',
      );
      if (response['tutor'] != tutor || response['saved'] != false)
        throw 'Retrait non confirmé.';
      items.removeWhere((p) => p['tutor'] == tutor);
    } on SessionExpired {
      if (mounted) Navigator.pop(context, 'expired');
    } catch (e) {
      error = e is String ? e : 'Retrait impossible. Vérifiez votre connexion.';
    } finally {
      if (mounted) setState(() => removing = null);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      txt(
        'Vos favoris ne suivent aucun déplacement. Lancez une recherche pour vérifier les disponibilités.',
        14,
        muted,
      ),
      space,
      if (error != null)
        Semantics(
          liveRegion: true,
          child: txt(error!, 14, Theme.of(context).colorScheme.error),
        ),
      if (items.isEmpty)
        panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.favorite_outline, color: green),
              gap,
              bold('Aucun favori'),
              txt(
                'Touchez le cœur sur le profil d’un répétiteur pour le retrouver ici.',
                14,
                muted,
              ),
            ],
          ),
          color: paper,
        ),
      for (final p in items) ...[
        panel(
          Column(
            key: ValueKey(p['tutor']),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (p['available'] == true) ...[
                Row(
                  children: [
                    avatar(p['name'], 48),
                    gap,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          bold(p['name'], 18),
                          txt(p['language'], 14, muted),
                        ],
                      ),
                    ),
                  ],
                ),
                gap,
                if ((p['bio'] ?? '') != '') txt(p['bio']),
                gap,
                _catalogue(p),
              ] else
                bold('Profil indisponible'),
              TextButton.icon(
                onPressed: removing == null ? () => remove(p['tutor']) : null,
                icon: const Icon(Icons.favorite_outline),
                label: Text(
                  removing == p['tutor'] ? 'Retrait…' : 'Retirer des favoris',
                ),
              ),
            ],
          ),
          padding: 14,
        ),
        gap,
      ],
    ],
  );
}

class _Comparison extends StatefulWidget {
  const _Comparison({
    required this.feed,
    required this.searchId,
    required this.location,
    required this.minutes,
    required this.area,
  });
  final Feed feed;
  final String searchId, location, area;
  final int minutes;
  @override
  State<_Comparison> createState() => _ComparisonState();
}

class _ComparisonState extends State<_Comparison> {
  final selected = <String>{};
  bool reviewing = false, expired = false;
  List<Data> get offers {
    if (widget.feed.id != widget.searchId) return [];
    final tutors = <String>{};
    return widget.feed.items
        .whereType<Data>()
        .where(
          (b) =>
              b['id'] is String &&
              b['tutor'] is String &&
              b['price']?['duration'] == widget.minutes &&
              b['area'] == widget.area &&
              tutors.add(b['tutor']),
        )
        .toList();
  }

  @override
  void initState() {
    super.initState();
    widget.feed.addListener(refresh);
  }

  @override
  void dispose() {
    widget.feed.removeListener(refresh);
    super.dispose();
  }

  void refresh() {
    final ids = offers.map((b) => b['id']).toSet();
    setState(() {
      final before = selected.length;
      selected.retainAll(ids);
      if (before != selected.length) expired = true;
      if (selected.length < 2) reviewing = false;
    });
  }

  Widget row(Data b) {
    final checked = selected.contains(b['id']);
    final enabled = checked || selected.length < 3;
    return CheckboxListTile(
      key: ValueKey(b['id']),
      value: checked,
      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
      activeColor: green,
      onChanged: !enabled
          ? null
          : (value) => setState(() {
              expired = false;
              if (checked) {
                selected.remove(b['id']);
              } else if (selected.length < 3) {
                selected.add(b['id']);
              }
            }),
      title: Text(b['name']),
      subtitle: Text(
        "${b['subject']} · ${money(b['price']['total'])} · ${b['language']}",
      ),
    );
  }

  Widget offerCard(Data b) {
    final p = b['price'];
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 4,
            children: [bold(b['name'], 18), bold(money(p['total']), 20, green)],
          ),
          gap,
          bold(b['subject'], 14, green),
          txt(
            "Cours ${money(p['course'])} · Déplacement ${money(p['travel'])}",
            14,
            muted,
          ),
          txt("${b['language']} · ${b['count']} avis", 14),
          txt(b['band'] ?? 'Dessert votre quartier', 14),
          gap,
          button(
            'Profil de ${b['name']}',
            () => Navigator.pop(context, b['id']),
            secondary: true,
          ),
        ],
      ),
      padding: 14,
      color: paper,
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = offers;
    final offline = widget.feed.offline || widget.feed.error.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        badge(
          "${widget.location} · ${widget.minutes} min",
          icon: Icons.place_outlined,
        ),
        gap,
        if (list.isNotEmpty) bold("Classe · ${list.first['grade']}"),
        txt(
          'Même lieu et même durée. Déplacement inclus dans les totaux.',
          14,
          muted,
        ),
        if (expired || offline) ...[
          gap,
          Semantics(
            liveRegion: true,
            child: txt(
              offline
                  ? 'Mise à jour interrompue. Relancez la recherche.'
                  : 'Une offre n’est plus disponible et a été retirée.',
              14,
              muted,
            ),
          ),
        ],
        space,
        if (list.length < 2)
          txt(
            'Deux répétiteurs disponibles sont nécessaires pour comparer les offres.',
          )
        else if (reviewing) ...[
          for (final b in list.where((o) => selected.contains(o['id']))) ...[
            offerCard(b),
            gap,
          ],
          button(
            'Modifier la sélection',
            () => setState(() => reviewing = false),
            secondary: true,
          ),
        ] else ...[
          Semantics(
            liveRegion: true,
            child: bold(
              'Choisissez 2 à 3 répétiteurs · ${selected.length}/3',
              16,
              green,
            ),
          ),
          gap,
          button(
            'Comparer la sélection',
            selected.length >= 2 && !offline
                ? () => setState(() => reviewing = true)
                : null,
          ),
          gap,
          for (final b in list) row(b),
        ],
      ],
    );
  }
}
