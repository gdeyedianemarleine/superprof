part of '../../main.dart';

extension FamilyLocations on AppState {
  Future<void> openLocations({bool map = false, bool favorites = false}) async {
    if (!parent || busy) return;
    final current = generation;
    final result = await Navigator.of(context).push<Data>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(tr('Lieux de cours', 'Lesson locations'))),
          body: SafeArea(
            child: HomeLocations(
              api: api,
              city: city,
              selected: home?['id'],
              map: map,
              favorites: favorites,
            ),
          ),
        ),
      ),
    );
    if (!mounted || current != generation || !parent || result == null) return;
    await run(() async {
      if (result['expired'] == true) throw SessionExpired();
      if (result['add'] == true) {
        await newAddress(preferred: result['area']);
        return;
      }
      final latest = await api.call('addresses') as List;
      if (!mounted || current != generation || !parent) return;
      final choice = latest.where((e) => e['id'] == result['id']).firstOrNull;
      if (choice == null)
        throw 'Ce lieu est indisponible. Actualisez vos lieux.';
      change(() {
        homes = latest;
        home = choice;
      });
      if (tab == 0 && child != null) await search();
      say('Lieu sélectionné pour les prochaines recherches.');
    });
  }
}

class HomeLocations extends StatefulWidget {
  const HomeLocations({
    super.key,
    required this.api,
    required this.city,
    this.selected,
    this.map = false,
    this.favorites = false,
  });
  final Api api;
  final String city;
  final String? selected;
  final bool map, favorites;
  @override
  State<HomeLocations> createState() => _HomeLocationsState();
}

class _HomeLocationsState extends State<HomeLocations> {
  late final session = widget.api.sessionId;
  late int tab = widget.map
      ? 1
      : widget.favorites
      ? 2
      : 0;
  bool busy = false;
  String? error, sector;
  List<Data> rows = [], zones = [];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load([Data? item]) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (session != widget.api.sessionId) throw SessionExpired();
      final Data result = await widget.api.call(
        'me/home-locations',
        item == null
            ? null
            : {
                'home': item['id'],
                'version': item['version'],
                'favorite': !item['favorite'],
              },
      );
      if (session != widget.api.sessionId) throw SessionExpired();
      rows = List<Data>.from(result['items']);
      zones = List<Data>.from(result['zones']);
      if (!zones.any((z) => z['area'] == sector)) sector = null;
    } on SessionExpired {
      if (mounted) Navigator.pop(context, <String, dynamic>{'expired': true});
    } catch (e) {
      rows = [];
      zones = [];
      error = e is String ? e : 'Impossible de charger les lieux.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> locate() async {
    final area = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 580),
      builder: (ctx) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          18,
          16,
          18,
          24 + MediaQuery.viewInsetsOf(ctx).bottom,
        ),
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                onPressed: () => Navigator.pop(ctx),
                tooltip: 'Fermer',
                icon: const Icon(Icons.close),
              ),
            ),
            NationalLocator(
              api: widget.api,
              city: widget.city,
              areas: zones.map((z) => z['area'] as String).toList(),
              allowAddress: true,
            ),
          ],
        ),
      ),
    );
    if (mounted && area != null && session == widget.api.sessionId) {
      Navigator.pop(context, <String, dynamic>{'add': true, 'area': area});
    }
  }

  Widget areaMap() {
    if (zones.isEmpty) return txt('Aucun secteur de cours actif.');
    final selected = sector ?? zones.first['area'] as String;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bold('Carte des secteurs actifs', 18),
        gap,
        txt(
          'Nord en haut. Les points représentent les centres publics des secteurs. Les domiciles et les répétiteurs restent masqués.',
          14,
          muted,
        ),
        space,
        _SectorMap(
          zones: zones,
          selected: selected,
          select: (s) => setState(() => sector = s),
        ),
        space,
        DropdownButtonFormField<String>(
          key: ValueKey(selected),
          initialValue: selected,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Secteur du cours'),
          onChanged: (value) => setState(() => sector = value),
          items: [
            for (final z in zones)
              DropdownMenuItem(
                value: z['area'] as String,
                child: Text(z['area'], overflow: TextOverflow.ellipsis),
              ),
          ],
        ),
        gap,
        button(
          'Préparer un lieu ici',
          busy
              ? null
              : () => Navigator.pop(context, <String, dynamic>{
                  'add': true,
                  'area': selected,
                }),
          icon: Icons.add_location_alt_outlined,
        ),
      ],
    );
  }

  Widget address(Data row) {
    final starred = row['favorite'] == true;
    final active = row['id'] == widget.selected;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: bold(row['label'], 17)),
                IconButton(
                  tooltip: starred
                      ? 'Retirer des favoris'
                      : 'Ajouter aux favoris',
                  onPressed: busy ? null : () => load(row),
                  icon: Icon(
                    starred ? Icons.star : Icons.star_outline,
                    color: green,
                  ),
                ),
              ],
            ),
            txt(row['area'], 15, muted),
            gap,
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                badge(
                  row['confirmed'] ? 'Point confirmé' : 'Zone approximative',
                  bg: row['confirmed'] ? mint : warm,
                ),
                if (active) badge('Sélectionné', icon: Icons.check),
              ],
            ),
            if (!active) ...[
              gap,
              button(
                'Utiliser ce lieu',
                busy
                    ? null
                    : () => Navigator.pop(context, <String, dynamic>{
                        'id': row['id'],
                      }),
                secondary: true,
              ),
            ],
          ],
        ),
        padding: 14,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visible = rows.where((r) => tab != 2 || r['favorite'] == true);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(child: bold('Où aura lieu le cours ?', 22)),
                IconButton(
                  tooltip: 'Actualiser',
                  onPressed: busy ? null : load,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            gap,
            txt(
              'Le choix d’un lieu s’applique aux recherches à venir. Vos cours déjà réservés conservent leur adresse.',
              14,
              muted,
            ),
            space,
            button(
              'Me situer ou chercher une ville',
              busy ? null : locate,
              icon: Icons.my_location,
            ),
            gap,
            button(
              'Ajouter un lieu manuellement',
              busy || zones.isEmpty
                  ? null
                  : () =>
                        Navigator.pop(context, <String, dynamic>{'add': true}),
              secondary: true,
              icon: Icons.add_location_alt_outlined,
            ),
            space,
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final option in ['Mes lieux', 'Carte', 'Favoris'].indexed)
                  ChoiceChip(
                    label: Text(option.$2),
                    selected: tab == option.$1,
                    onSelected: (_) => setState(() => tab = option.$1),
                  ),
              ],
            ),
            space,
            if (busy) const LinearProgressIndicator(),
            if (error != null) ...[
              txt(error!),
              TextButton(onPressed: load, child: const Text('Réessayer')),
            ] else if (!busy || rows.isNotEmpty || zones.isNotEmpty) ...[
              if (tab == 1)
                areaMap()
              else if (visible.isEmpty)
                txt(
                  tab == 2
                      ? 'Touchez l’étoile d’un lieu pour le retrouver ici.'
                      : 'Vous n’avez pas encore de lieu de cours.',
                )
              else
                for (final row in visible) address(row),
            ],
          ],
        ),
      ),
    );
  }
}

// Projection équirectangulaire pour les centres publics de desserte uniquement.
class _SectorMap extends StatelessWidget {
  const _SectorMap({
    required this.zones,
    required this.selected,
    required this.select,
  });
  final List<Data> zones;
  final String selected;
  final ValueChanged<String> select;
  @override
  Widget build(BuildContext context) {
    final points = [
      for (final z in zones)
        Offset((z['lon'] as num).toDouble(), -(z['lat'] as num).toDouble()),
    ];
    var bounds = Rect.fromPoints(points.first, points.first);
    for (final point in points) {
      bounds = bounds.expandToInclude(Rect.fromPoints(point, point));
    }
    final index = zones.indexWhere((z) => z['area'] == selected);
    return SizedBox(
      height: 252,
      child: LayoutBuilder(
        builder: (_, box) {
          final sx = (box.maxWidth - 48) / bounds.width;
          final sy = (box.maxHeight - 48) / bounds.height;
          final scale = sx.isInfinite && sy.isInfinite
              ? 1.0
              : sx < sy
              ? sx
              : sy;
          return ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: ColoredBox(
              color: mint,
              child: InteractiveViewer(
                minScale: 1,
                maxScale: 12,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _SectorDots(
                          points
                              .map(
                                (p) =>
                                    (p - bounds.center) * scale +
                                    box.biggest.center(Offset.zero),
                              )
                              .toList(),
                          index,
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (tap) {
                          var nearest = 24.0;
                          int? found;
                          for (final p in points.indexed) {
                            final pos =
                                (p.$2 - bounds.center) * scale +
                                box.biggest.center(Offset.zero);
                            final dist = (tap.localPosition - pos).distance;
                            if (dist < nearest) {
                              nearest = dist;
                              found = p.$1;
                            }
                          }
                          if (found != null) select(zones[found]['area']);
                        },
                      ),
                    ),
                    const Positioned(
                      top: 8,
                      right: 10,
                      child: IgnorePointer(
                        child: Icon(Icons.north, color: ink, size: 18),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SectorDots extends CustomPainter {
  const _SectorDots(this.points, this.index);
  final List<Offset> points;
  final int index;
  @override
  void paint(Canvas canvas, Size size) {
    final dot = Paint()..color = green;
    for (final point in points) {
      canvas.drawCircle(point, 5, dot);
    }
    if (index >= 0) {
      canvas.drawCircle(points[index], 13, Paint()..color = Colors.white);
      canvas.drawCircle(points[index], 10, Paint()..color = ink);
      canvas.drawCircle(points[index], 4, Paint()..color = warm);
    }
  }

  @override
  bool shouldRepaint(_SectorDots old) =>
      old.index != index || old.points != points;
}
