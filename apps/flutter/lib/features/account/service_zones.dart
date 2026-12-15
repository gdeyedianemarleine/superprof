part of 'operations.dart';

class ZoneManager extends StatefulWidget {
  const ZoneManager({
    super.key,
    required this.api,
    required this.rows,
    required this.onRefresh,
    this.onExpired,
  });
  final Api api;
  final List rows;
  final VoidCallback onRefresh;
  final VoidCallback? onExpired;
  @override
  State<ZoneManager> createState() => _ZoneManagerState();
}

class _ZoneManagerState extends State<ZoneManager> {
  String query = '', district = '', sector = '', notice = '';
  bool busy = false;
  List results = [];
  Data? place;
  late final session = widget.api.sessionId;
  bool get alive => mounted && widget.api.sessionId == session;
  Future<void> submit({Data? row, bool search = false}) async {
    if (busy || !alive) return;
    setState(() {
      busy = true;
      notice = '';
    });
    try {
      if (search) {
        final data = await widget.api.call(
          Uri(path: 'locations', queryParameters: {'q': query}).toString(),
        );
        if (!alive) return;
        results = data['items'];
        if (results.isEmpty) notice = 'Aucun résultat. Essayez un autre nom.';
        return;
      }
      final label =
          row?['label'] ??
          [
            place!['name'],
            district,
            sector,
          ].where((s) => s.isNotEmpty).join(' · ');
      final suspend = row?['active'] == true;
      final approved = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: Text(
            suspend ? 'Suspendre ce secteur ?' : 'Ouvrir ce secteur ?',
          ),
          content: Text(
            '$label\n\n${suspend ? 'Les cours réservés sont conservés.' : 'Vérifiez la desserte locale. Les adresses devront être confirmées à moins de 5 km du repère choisi.'}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annuler'),
            ),
            button('Confirmer', () => Navigator.pop(ctx, true)),
          ],
        ),
      );
      if (!alive || approved != true) return;
      if (row == null) {
        await widget.api.call('admin/zones', {
          'place': place!['id'],
          'district': district,
          'sector': sector,
        });
      } else {
        await widget.api.call("admin/zones/${row['id']}", {
          'version': row['version'],
          'active': !suspend,
        });
      }
      if (alive) widget.onRefresh();
    } on SessionExpired {
      if (mounted) widget.onExpired?.call();
    } catch (e) {
      if (alive)
        notice = e is String
            ? e
            : 'Actualisez les secteurs pour vérifier la modification.';
    } finally {
      if (mounted)
        setState(() {
          busy = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      bold('Secteurs de desserte', 21),
      gap,
      txt(
        'Ajoutez une localité ou précisez un quartier. Utilisez uniquement des noms publics vérifiés. Les secteurs de base de l’instance restent ouverts.',
        14,
        muted,
      ),
      space,
      panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              enabled: !busy,
              decoration: const InputDecoration(
                labelText: 'Ville ou quartier',
                prefixIcon: Icon(Icons.place_outlined),
              ),
              onChanged: (v) => setState(() {
                query = v.trim();
                results = [];
                place = null;
                district = sector = notice = '';
              }),
            ),
            gap,
            button(
              'Chercher le repère',
              busy || query.length < 2 ? null : () => submit(search: true),
              secondary: true,
            ),
            for (final r in results)
              ListTile(
                selected: r['id'] == place?['id'],
                title: Text(r['name']),
                subtitle: Text(
                  "${r['kind']} · ${r['region']}\n${r['lat']}, ${r['lon']}",
                ),
                trailing: Icon(
                  r['id'] == place?['id']
                      ? Icons.check_circle
                      : Icons.radio_button_unchecked,
                ),
                onTap: busy
                    ? null
                    : () => setState(() {
                        place = r;
                        district = sector = '';
                      }),
              ),
            if (place != null) ...[
              space,
              TextField(
                key: ValueKey("district-${place!['id']}"),
                enabled: !busy,
                maxLength: 32,
                decoration: const InputDecoration(
                  labelText: 'Quartier facultatif',
                ),
                onChanged: (v) => setState(() => district = v.trim()),
              ),
              TextField(
                key: ValueKey("sector-${place!['id']}"),
                enabled: !busy,
                maxLength: 32,
                decoration: const InputDecoration(
                  labelText: 'Sous-quartier facultatif',
                ),
                onChanged: (v) => setState(() => sector = v.trim()),
              ),
              button(
                'Ouvrir le secteur',
                busy || district.isEmpty && sector.isNotEmpty
                    ? null
                    : () => submit(),
              ),
            ],
            if (busy) const LinearProgressIndicator(),
            if (notice.isNotEmpty)
              Semantics(liveRegion: true, child: Text(notice)),
            gap,
            txt(
              'GeoNames · CC BY 4.0  /  © contributeurs OpenStreetMap · ODbL',
              12,
              muted,
            ),
          ],
        ),
        padding: 14,
      ),
      space,
      bold('Secteurs ajoutés (${widget.rows.length})'),
      gap,
      for (final row in widget.rows) ...[
        panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              bold(row['label']),
              gap,
              badge(row['active'] ? 'Actif' : 'Suspendu'),
              gap,
              button(
                row['active'] ? 'Suspendre' : 'Réactiver',
                busy ? null : () => submit(row: row),
                secondary: true,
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
