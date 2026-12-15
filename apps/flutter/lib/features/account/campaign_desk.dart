import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

const _topics = {
  'newsletter': 'Lettre d’information',
  'announcement': 'Annonces',
};
const _roles = {
  'all': 'Tous les rôles clients',
  'parent': 'Parents',
  'teacher': 'Répétiteurs',
};
const _states = {
  'template': 'Modèle',
  'ended': 'Terminée',
  'active': 'En cours',
  'scheduled': 'Programmée',
  'cancelled': 'Retirée',
};

class CampaignDesk extends StatefulWidget {
  const CampaignDesk({super.key, required this.api, required this.admin});
  final Api api;
  final bool admin;
  @override
  State<CampaignDesk> createState() => _Desk();
}

class _Desk extends State<CampaignDesk> {
  String get base => widget.admin ? 'admin/campaigns' : 'campaigns';
  int page = 1;
  bool busy = false, more = false;
  String? error;
  Data? prefs;
  List<Data> items = [];
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> assisted() async {
    if (busy || prefs?['granted'] != true) return;
    final session = widget.api.sessionId;
    final version = prefs!['version'];
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Désabonnement avec vérification'),
        scrollable: true,
        content: const Text(
          'Les annonces et la lettre d’information seront interrompues immédiatement. L’administration recevra une demande de vérification sans vos coordonnées. Vous pourrez modifier vos préférences à tout moment.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Me désabonner et demander le contrôle'),
          ),
        ],
      ),
    );
    if (!mounted || ok != true || busy) return;
    setState(() => busy = true);
    try {
      if (session != widget.api.sessionId) throw SessionExpired();
      await widget.api.call('me/marketing-optout-request', {
        'version': version,
      });
      if (!mounted) return;
      if (session != widget.api.sessionId) throw SessionExpired();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Désabonnement effectué. Demande transmise.'),
        ),
      );
      page = 1;
    } on SessionExpired {
      if (mounted) Navigator.pop(context, true);
      return;
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e is String
                  ? e
                  : 'Demande non confirmée. Vérifiez vos préférences.',
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
    if (mounted) await load();
  }

  Future<void> load({Data? update, String? cancel}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (cancel != null)
        await widget.api.call('$base/$cancel', {'action': 'cancel'});
      if (!mounted) return;
      final data = await widget.api.call('$base?page=$page', update);
      items = (data['items'] as List).cast<Data>();
      more = data['more'];
      prefs = data['preferences'];
    } catch (e) {
      error = '$e';
      items = [];
      more = false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit([Data? row]) async {
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _Editor(api: widget.api, row: row, admin: widget.admin),
    );
    if (ok == true && mounted) {
      page = 1;
      await load();
    }
  }

  Future<void> open(Data row) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final data = await widget.api.call('$base/${row['id']}', {
        'action': 'open',
      });
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: Text(row['title']),
          content: SelectableText(data['body']),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Fermer'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) {
        setState(() => busy = false);
        await load();
      }
    }
  }

  Future<void> withdraw(Data row) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Retirer cette publication ?'),
        content: Text(row['title']),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Retirer'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) await load(cancel: row['id']);
  }

  Widget card(Data row) => panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            badge(_topics[row['category']]!),
            badge(
              widget.admin
                  ? _states[row['state']]!
                  : row['opened'] == true
                  ? 'Lu'
                  : 'Nouveau',
              bg: paper,
            ),
          ],
        ),
        gap,
        bold(row['title'], 18),
        if (row['start'] != null)
          txt(
            "Du ${dateStr(row['start'])} au ${dateStr(row['end'])} GMT",
            13,
            muted,
          ),
        if (widget.admin) ...[
          gap,
          txt(
            "${_roles[row['audience']]} · ${row['city'] == null ? 'Toutes les villes' : row['city_name']}",
          ),
          if (row['start'] != null)
            txt("Ouvertures uniques · ${row['opened']}", 14, muted),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Voir le texte'),
            children: [SelectableText(row['body'])],
          ),
          Wrap(
            children: [
              TextButton(
                onPressed: () => edit(row),
                child: const Text('Utiliser comme modèle'),
              ),
              if (!['cancelled', 'ended'].contains(row['state']))
                TextButton(
                  onPressed: () => withdraw(row),
                  child: const Text('Retirer'),
                ),
            ],
          ),
        ] else
          TextButton(onPressed: () => open(row), child: const Text('Lire')),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 760),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(
                child: bold(
                  widget.admin ? 'Calendrier éditorial' : 'Mes nouveautés',
                  23,
                ),
              ),
              IconButton(
                tooltip: 'Actualiser',
                onPressed: busy ? null : () => load(),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          gap,
          if (busy)
            const LinearProgressIndicator()
          else if (error != null) ...[
            txt(error!),
            button('Réessayer', () => load()),
          ] else ...[
            if (widget.admin) ...[
              txt(
                'Diffusion dans MINPROF uniquement, aux personnes abonnées. Les horaires sont ceux d’Abidjan.',
                14,
                muted,
              ),
              space,
              button('Nouvelle campagne', () => edit(), icon: Icons.add),
            ] else if (prefs != null) ...[
              txt(
                'Les communications commerciales sont facultatives. Vos alertes de cours restent actives.',
                14,
                muted,
              ),
              space,
              if (_topics.keys.any((k) => prefs![k] == true)) ...[
                txt(
                  [
                    for (final key in _topics.keys)
                      if (prefs![key] == true) _topics[key]!,
                    if (prefs!['city'] != null) prefs!['city_name'],
                  ].join(' · '),
                ),
                gap,
              ],
              button('Mes préférences', () => edit(prefs)),
              if (prefs!['granted'] == true)
                TextButton(
                  onPressed: () {
                    page = 1;
                    load(
                      update: {
                        'city': null,
                        'announcement': false,
                        'newsletter': false,
                        'version': prefs!['version'],
                      },
                    );
                  },
                  child: const Text('Me désabonner de tout'),
                ),
              if (prefs!['granted'] == true)
                TextButton(
                  onPressed: assisted,
                  child: const Text(
                    'Me désabonner avec vérification administrative',
                  ),
                ),
            ],
            space,
            if (items.isEmpty)
              txt(
                widget.admin
                    ? 'Aucune campagne sur cette page.'
                    : 'Aucune nouveauté disponible.',
                15,
                muted,
              ),
            for (final item in items) ...[card(item), space],
            Wrap(
              children: [
                if (page > 1)
                  TextButton(
                    onPressed: () {
                      page--;
                      load();
                    },
                    child: const Text('Précédent'),
                  ),
                if (more)
                  TextButton(
                    onPressed: () {
                      page++;
                      load();
                    },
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

class _Editor extends StatefulWidget {
  const _Editor({required this.api, required this.admin, this.row});
  final Api api;
  final bool admin;
  final Data? row;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final title = TextEditingController(text: widget.row?['title']);
  late final body = TextEditingController(text: widget.row?['body']);
  final search = TextEditingController();
  late String category = widget.row?['category'] ?? 'announcement',
      role = widget.row?['audience'] ?? 'all';
  late int? city = widget.row?['city'];
  late String name = widget.row?['city_name'] ?? '';
  late final topics = {
    for (final key in _topics.keys) key: widget.row?[key] == true,
  };
  List<Data> cities = [];
  String? error;
  bool busy = false;
  String mode = 'template';
  DateTime? start, end;
  @override
  void dispose() {
    title.dispose();
    body.dispose();
    search.dispose();
    super.dispose();
  }

  Future<void> findCity() async {
    setState(() {
      busy = true;
      error = null;
      cities = [];
    });
    try {
      final data = await widget.api.call(
        Uri(
          path: 'locations',
          queryParameters: {'q': search.text.trim()},
        ).toString(),
      );
      cities = (data['items'] as List)
          .cast<Data>()
          .where((e) => e['kind'] == 'ville')
          .toList();
      if (cities.isEmpty)
        error = 'Aucune ville trouvée. Précisez la recherche.';
    } catch (e) {
      error = '$e';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> pick(bool first) async {
    final now = DateTime.now().toUtc();
    final day = await showDatePicker(
      context: context,
      firstDate: now,
      lastDate: DateTime(now.year + (first ? 2 : 3)),
      initialDate: first
          ? start ?? now
          : end ?? (start ?? now).add(const Duration(days: 7)),
    );
    if (day == null || !mounted) return;
    final hour = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 9, minute: 0),
    );
    if (hour == null || !mounted) return;
    final value = DateTime.utc(
      day.year,
      day.month,
      day.day,
      hour.hour,
      hour.minute,
    );
    setState(() {
      if (first) {
        start = value;
        end = null;
      } else {
        end = value;
      }
    });
  }

  Future<void> save() async {
    if (widget.admin &&
        (title.text.trim().isEmpty || body.text.trim().isEmpty)) {
      setState(() => error = 'Renseignez le titre et le texte.');
      return;
    }
    if (widget.admin &&
        mode != 'template' &&
        (end == null || mode == 'scheduled' && start == null)) {
      setState(() => error = 'Choisissez les dates de diffusion.');
      return;
    }
    if (search.text.trim().isNotEmpty) {
      setState(() => error = 'Sélectionnez une ville ou effacez la recherche.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (widget.admin) {
        await widget.api.call('admin/campaigns', {
          'title': title.text.trim(),
          'body': body.text.trim(),
          'category': category,
          'audience': role,
          'city': city,
          'start': mode == 'scheduled' ? start!.toIso8601String() : null,
          'end': mode == 'template' ? null : end!.toIso8601String(),
        });
      } else {
        await widget.api.call('campaigns', {
          ...topics,
          'city': city,
          'version': widget.row!['version'],
        });
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted)
        setState(() {
          busy = false;
          error = '$e';
        });
    }
  }

  Widget options(
    Map<String, String> choices,
    String current,
    ValueChanged<String> changed,
  ) => Wrap(
    spacing: 6,
    children: [
      for (final entry in choices.entries)
        ChoiceChip(
          label: Text(entry.value),
          selected: entry.key == current,
          onSelected: (_) => changed(entry.key),
        ),
    ],
  );
  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.admin ? 'Nouvelle campagne' : 'Mes préférences'),
    content: SizedBox(
      width: 540,
      child: AbsorbPointer(
        absorbing: busy,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.admin) ...[
              options(_topics, category, (v) => setState(() => category = v)),
              TextField(
                controller: title,
                maxLength: 100,
                decoration: const InputDecoration(labelText: 'Titre'),
              ),
              TextField(
                controller: body,
                maxLength: 3000,
                minLines: 3,
                maxLines: 8,
                decoration: const InputDecoration(labelText: 'Texte'),
              ),
              bold('Destinataires'),
              options(_roles, role, (v) => setState(() => role = v)),
            ] else ...[
              txt(
                'J’accepte de recevoir les communications commerciales sélectionnées dans MINPROF. Les ouvertures sont comptabilisées une fois par compte.',
              ),
              for (final entry in _topics.entries)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(entry.value),
                  value: topics[entry.key],
                  onChanged: (v) =>
                      setState(() => topics[entry.key] = v == true),
                ),
            ],
            space,
            bold(widget.admin ? 'Ville ciblée' : 'Ville d’intérêt facultative'),
            txt(
              city == null
                  ? (widget.admin
                        ? 'Toutes les villes'
                        : 'Publications nationales uniquement')
                  : name,
            ),
            if (city != null)
              TextButton(
                onPressed: () => setState(() {
                  city = null;
                  name = '';
                }),
                child: const Text('Retirer la ville'),
              ),
            TextField(
              controller: search,
              maxLength: 80,
              onSubmitted: (_) => findCity(),
              decoration: InputDecoration(
                labelText: 'Chercher une ville',
                suffixIcon: IconButton(
                  onPressed: findCity,
                  tooltip: 'Rechercher',
                  icon: const Icon(Icons.search),
                ),
              ),
            ),
            for (final place in cities)
              ListTile(
                title: Text(place['name']),
                subtitle: Text(place['region']),
                onTap: () => setState(() {
                  city = place['id'];
                  name = place['name'];
                  cities = [];
                  search.clear();
                }),
              ),
            if (widget.admin) ...[
              bold('Horaires d’Abidjan (GMT)'),
              options(
                const {
                  'template': 'Modèle privé',
                  'now': 'Maintenant',
                  'scheduled': 'Programmer',
                },
                mode,
                (v) => setState(() => mode = v),
              ),
              if (mode == 'scheduled')
                TextButton(
                  onPressed: () => pick(true),
                  child: Text(
                    start == null
                        ? 'Choisir le début'
                        : 'Début · ${dateStr(start!.toIso8601String())}',
                  ),
                ),
              if (mode != 'template')
                TextButton(
                  onPressed: () => pick(false),
                  child: Text(
                    end == null
                        ? 'Choisir la fin'
                        : 'Fin · ${dateStr(end!.toIso8601String())}',
                  ),
                ),
            ],
            if (busy) const LinearProgressIndicator(),
            if (error != null) txt(error!, 14, Colors.red.shade900),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      FilledButton(
        onPressed: busy ? null : save,
        child: Text(
          widget.admin
              ? (mode == 'template'
                    ? 'Enregistrer le modèle'
                    : mode == 'now'
                    ? 'Diffuser'
                    : 'Programmer la diffusion')
              : (topics.values.contains(true)
                    ? 'Accepter et enregistrer'
                    : 'Me désabonner'),
        ),
      ),
    ],
  );
}
