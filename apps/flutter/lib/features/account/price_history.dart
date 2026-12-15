import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

const _labels = {
  '': 'Tous les changements',
  'created': 'Création',
  'edited': 'Modification',
  'paused': 'Suspension',
  'resumed': 'Réactivation',
};

class PriceHistory extends StatefulWidget {
  final Api api;
  const PriceHistory({super.key, required this.api});
  @override
  State<PriceHistory> createState() => _PriceHistoryState();
}

class _PriceHistoryState extends State<PriceHistory> {
  final query = TextEditingController();
  final scroll = ScrollController();
  String kind = '', applied = '';
  int page = 1;
  bool busy = false, more = false;
  String? error;
  List<Data> items = [];
  @override
  void initState() {
    super.initState();
    load(1);
  }

  @override
  void dispose() {
    query.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> load(int number, {bool search = false}) async {
    if (busy) return;
    setState(() {
      if (search) applied = query.text.trim();
      page = number;
      busy = true;
      error = null;
      items = [];
      more = false;
    });
    final route = Uri(
      path: 'me/price-history',
      queryParameters: {
        'page': '$page',
        if (kind != '') 'kind': kind,
        if (applied != '') 'q': applied,
      },
    ).toString();
    final session = widget.api.sessionId;
    try {
      final data = await widget.api.call(route);
      if (!mounted) return;
      if (session != widget.api.sessionId) throw SessionExpired();
      items = List<Data>.from(data['items']);
      more = data['more'] == true;
    } on SessionExpired {
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      error = e is String
          ? e
          : 'Impossible de charger les tarifs. Vérifiez votre connexion.';
    } finally {
      if (mounted) {
        setState(() => busy = false);
        if (scroll.hasClients) scroll.jumpTo(0);
      }
    }
  }

  void clear() {
    query.clear();
    kind = '';
    load(1, search: true);
  }

  Widget revision(Data row) {
    final before = row['before'] as Data?;
    final after = row['after'] as Data;
    final difference = after['hourly'] - (before?['hourly'] ?? after['hourly']);
    final stamp = DateTime.parse(row['created']).toUtc();
    String period(Data value) => "${value['durations'].join(' / ')} min";
    String radius(Data value) => "${value['radius'] ~/ 1000} km";
    String status(Data value) => value['active'] ? 'Active' : 'Suspendue';
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              badge(
                _labels[row['kind']] ?? 'Offre',
                bg: row['kind'] == 'paused' ? warm : mint,
              ),
              txt(
                "${two(stamp.day)}/${two(stamp.month)}/${stamp.year} · ${two(stamp.hour)} h ${two(stamp.minute)} · v${row['version']}",
                13,
                muted,
              ),
            ],
          ),
          gap,
          bold("${row['subject']} · ${row['grade']}", 18),
          txt(row['area'], 14, muted),
          gap,
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              bold("${money(after['hourly'])}/h", 19, green),
              if (difference != 0)
                txt(
                  "${difference > 0 ? '+' : ''}${money(difference)}/h",
                  15,
                  ink,
                ),
            ],
          ),
          txt("Déplacement · ${money(after['travel'])}", 14, muted),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(
              before == null
                  ? 'Conditions initiales'
                  : 'Comparer les conditions',
            ),
            children: [
              for (final (_, label, value)
                  in <(String, String, String Function(Data))>[
                    ('hourly', 'Tarif horaire', (v) => money(v['hourly'])),
                    ('travel', 'Déplacement', (v) => money(v['travel'])),
                    ('radius', 'Rayon', radius),
                    ('durations', 'Durées', period),
                    ('active', 'État', status),
                  ])
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      txt(label, 13, muted),
                      if (before != null && value(before) != value(after))
                        txt('Avant · ${value(before)}', 14, muted),
                      bold(value(after), 15, green),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
      padding: 16,
    );
  }

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 790),
      child: ListView(
        controller: scroll,
        padding: const EdgeInsets.all(16),
        children: [
          txt(
            'Les révisions enregistrées ici ne changent pas les tarifs déjà convenus. Heures d’Abidjan.',
            14,
            muted,
          ),
          space,
          TextField(
            controller: query,
            enabled: !busy,
            maxLength: 80,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              labelText: 'Matière, classe ou secteur',
              counterText: '',
              suffixIcon: IconButton(
                tooltip: 'Rechercher',
                onPressed: busy ? null : () => load(1, search: true),
                icon: const Icon(Icons.search),
              ),
            ),
            onSubmitted: (_) => load(1, search: true),
          ),
          gap,
          DropdownButtonFormField<String>(
            key: ValueKey(kind),
            isExpanded: true,
            initialValue: kind,
            decoration: const InputDecoration(labelText: 'Changement'),
            items: [
              for (final pair in _labels.entries)
                DropdownMenuItem(
                  value: pair.key,
                  child: Text(pair.value, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: busy
                ? null
                : (value) {
                    kind = value ?? '';
                    load(1, search: true);
                  },
          ),
          Wrap(
            alignment: WrapAlignment.end,
            children: [
              if (kind != '' || applied != '')
                TextButton(
                  onPressed: busy ? null : clear,
                  child: const Text('Réinitialiser'),
                ),
              TextButton.icon(
                onPressed: busy ? null : () => load(page),
                icon: const Icon(Icons.refresh),
                label: const Text('Actualiser'),
              ),
            ],
          ),
          if (busy)
            const LinearProgressIndicator()
          else if (error != null) ...[
            txt(error!),
            button('Réessayer', () => load(page)),
          ] else ...[
            if (items.isEmpty)
              panel(
                txt(
                  kind != '' || applied != ''
                      ? 'Aucune révision pour ces filtres.'
                      : 'Aucune révision enregistrée. Vos prochains changements apparaîtront ici.',
                ),
              ),
            for (final row in items) ...[revision(row), space],
            if (page > 1 || more)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (page > 1)
                    OutlinedButton(
                      onPressed: () => load(page - 1),
                      child: const Text('Précédent'),
                    ),
                  txt('Page $page'),
                  if (more)
                    OutlinedButton(
                      onPressed: () => load(page + 1),
                      child: const Text('Suivant'),
                    ),
                ],
              ),
          ],
        ],
      ),
    ),
  );
}
