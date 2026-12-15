import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

const _kinds = {'job': 'Emploi', 'course': 'Formation', 'webinar': 'Webinaire'};
const _states = {
  'draft': 'Brouillon',
  'published': 'Publiée',
  'archived': 'Archivée',
  'pending': 'Déposée',
  'interview': 'Entretien',
  'accepted': 'Retenue',
  'declined': 'Refusée',
  'enrolled': 'Inscription confirmée',
  'completed': 'En attente d’attestation',
  'certified': 'Attestation délivrée',
};

class RecruitmentDesk extends StatefulWidget {
  const RecruitmentDesk({
    super.key,
    required this.api,
    this.teacher = false,
    this.initial = '',
  });
  final String initial;
  final Api api;
  final bool teacher;
  @override
  State<RecruitmentDesk> createState() => _Desk();
}

class _Desk extends State<RecruitmentDesk> {
  bool get teacher => widget.teacher;
  bool busy = false;
  String? error;
  int tab = 0, page = 1;
  bool get applications => tab == 1;
  Data? data;
  String? kind;
  Map<String, String> filters = {};
  final scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    if (teacher) {
      switch (widget.initial) {
        case 'jobs':
          kind = 'job';
        case 'progress':
          tab = 1;
          kind = 'course';
        case 'favorites':
          tab = 2;
        case 'subscription':
          tab = 3;
      }
    } else {
      switch (widget.initial) {
        case 'validation':
          filters = {'state': 'draft'};
        case 'applications':
          tab = 1;
        case 'candidates':
          tab = 1;
          kind = 'job';
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) filter();
          });
      }
    }
    load();
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  int loadId = 0;
  late final session = widget.api.sessionId;
  Future<void> load() async {
    final id = ++loadId;
    setState(() {
      busy = true;
      error = null;
      data = null;
    });
    try {
      final url = Uri(
        path: applications ? 'career-applications' : 'careers',
        queryParameters: {
          'page': '$page',
          if (kind != null) 'kind': kind!,
          if (tab == 2) 'favorites': '1',
          ...filters,
        },
      );
      if (session != widget.api.sessionId) throw SessionExpired();
      final fresh = await widget.api.call(url.toString());
      if (!mounted || id != loadId) return;
      if (session != widget.api.sessionId) throw SessionExpired();
      data = fresh as Data;
      page = data!['page'];
      if (scroll.hasClients) scroll.jumpTo(0);
    } on SessionExpired {
      if (mounted && id == loadId) Navigator.of(context).pop(true);
    } catch (e) {
      if (id == loadId) error = e.toString();
    } finally {
      if (mounted && id == loadId) setState(() => busy = false);
    }
  }

  Future<void> dialog(
    String title,
    Map<String, String> fields,
    Future<void> Function(Data) save, {
    String submit = 'Valider',
    String? note,
    Data? initial,
    bool choice = false,
  }) async {
    final values = <String, dynamic>{
      for (final k in fields.keys) k: initial?[k] ?? '',
      if (choice) 'kind': 'job',
    };
    bool sending = false;
    String? warning;
    final done = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => PopScope(
          canPop: !sending,
          child: AlertDialog(
            scrollable: true,
            title: Text(title),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (note != null) ...[txt(note, 14, muted), space],
                  if (choice) ...[
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final entry in _kinds.entries)
                          ChoiceChip(
                            label: Text(entry.value),
                            selected: values['kind'] == entry.key,
                            onSelected: sending
                                ? null
                                : (_) =>
                                      update(() => values['kind'] = entry.key),
                          ),
                      ],
                    ),
                    space,
                  ],
                  for (final f in fields.entries)
                    if (f.key != 'chapters' || values['kind'] == 'course') ...[
                      TextFormField(
                        key: ValueKey(f.key),
                        enabled: !sending,
                        initialValue: values[f.key],
                        decoration: InputDecoration(
                          labelText: f.value,
                          floatingLabelBehavior: FloatingLabelBehavior.always,
                        ),
                        keyboardType: f.key == 'years'
                            ? TextInputType.number
                            : null,
                        maxLines:
                            ['description', 'cv', 'chapters'].contains(f.key)
                            ? 5
                            : 1,
                        onChanged: (v) => values[f.key] = v.trim(),
                      ),
                      space,
                    ],
                  if (warning != null)
                    Semantics(
                      liveRegion: true,
                      child: txt(warning!, 14, Theme.of(ctx).colorScheme.error),
                    ),
                  if (sending) const LinearProgressIndicator(),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: sending ? null : () => Navigator.pop(ctx),
                child: const Text('Annuler'),
              ),
              FilledButton(
                onPressed: sending
                    ? null
                    : () async {
                        update(() {
                          sending = true;
                          warning = null;
                        });
                        try {
                          if (session != widget.api.sessionId)
                            throw SessionExpired();
                          await save({...values});
                          if (ctx.mounted) Navigator.pop(ctx, true);
                        } catch (e) {
                          if (ctx.mounted)
                            update(() {
                              sending = false;
                              warning = e.toString();
                            });
                        }
                      },
                child: Text(submit),
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted && done == true) await load();
  }

  void filter() => dialog(
    'Filtrer',
    {
      'q': applications
          ? 'Titre, école, diplôme ou référence'
          : 'Titre ou école',
      'subject': 'Matière',
      'area': 'Localité',
      'qualification': 'Qualification',
      if (applications) ...{
        'diploma': 'Diplôme',
        'years': 'Expérience minimale en années',
      },
    },
    (d) async {
      filters = {
        if (filters.containsKey('state')) 'state': filters['state']!,
        for (final k in d.keys)
          if (d[k] != '') k: d[k],
      };
      page = 1;
    },
    initial: filters,
    submit: 'Appliquer',
  );

  void create() => dialog(
    'Nouvelle annonce',
    {
      'title': 'Titre',
      'school': 'École ou organisme',
      'subject': 'Matière',
      'area': 'Localité',
      'qualification': 'Qualification demandée',
      'deadline': 'Date limite (AAAA-MM-JJ)',
      'description': 'Description et horaires',
      'chapters': 'Formation • une étape par ligne',
    },
    (d) async {
      d['chapters'] = d['kind'] == 'course'
          ? (d['chapters'] as String)
                .split('\n')
                .map((s) => s.trim())
                .where((s) => s.isNotEmpty)
                .toList()
          : [];
      await widget.api.call('careers', d);
      tab = 0;
      kind = null;
      filters = {};
      page = 1;
    },
    choice: true,
    submit: 'Créer le brouillon',
    note:
        'Tous les champs sont requis. Évitez les coordonnées privées. Vérifiez le brouillon avant publication.',
  );

  void command(String title, String path, Data payload, {String? note}) =>
      dialog(title, {}, (d) async {
        await widget.api.call(path, payload);
      }, note: note);

  void apply(Data post) => dialog(
    post['kind'] == 'job' ? 'Postuler' : 'Confirmer mon inscription',
    post['kind'] == 'job'
        ? {
            'diploma': 'Diplôme',
            'years': 'Années d’expérience',
            'cv': 'CV • parcours et compétences',
          }
        : {},
    (d) async {
      if (d.containsKey('years')) d['years'] = int.tryParse(d['years']) ?? -1;
      await widget.api.call("careers/${post['id']}", {'action': 'apply', ...d});
      tab = 1;
      filters = {};
      page = 1;
    },
    note: post['kind'] == 'job'
        ? 'Le CV texte est réservé à l’administration. Ne communiquez aucune coordonnée.'
        : post['title'],
  );

  Future<void> cv(String path) async {
    setState(() => busy = true);
    try {
      final result = await widget.api.call(path, {'action': 'cv'});
      if (mounted)
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            scrollable: true,
            title: const Text('CV confidentiel'),
            content: txt(result['cv']),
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
        ).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget card(Data row) {
    final Data post = applications ? row['post'] : row;
    final path = applications
        ? "career-applications/${row['id']}"
        : "careers/${row['id']}";
    final state = row['state'];
    Data action(String name) => {
      'action': name,
      if (applications) 'version': row['version'],
    };
    Widget act(String label, String name) => TextButton(
      onPressed: busy
          ? null
          : () => command('$label ?', path, action(name), note: post['title']),
      child: Text(label),
    );
    final steps = post['steps'] as int;
    final tracks = applications && steps > 0;
    final progress = tracks ? row['progress'] as int : 0;
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              badge(_kinds[post['kind']]!),
              badge(_states[state]!, bg: paper, fg: ink),
            ],
          ),
          gap,
          bold(post['title'], 19),
          txt("${post['school']} · ${post['area']}"),
          txt("${post['subject']} · ${post['qualification']}", 14, muted),
          gap,
          txt(post['description']),
          gap,
          txt("Date limite · ${post['deadline']}", 13, muted),
          if (!applications && !teacher && steps > 0)
            ExpansionTile(
              title: Text('$steps étapes'),
              children: [
                for (final step in post['chapters'])
                  ListTile(title: Text(step)),
              ],
            ),
          if (applications) ...[
            const Divider(),
            if (!teacher) txt("Référence · ${row['candidate']}"),
            if (post['kind'] == 'job')
              txt("${row['diploma']} · ${row['years']} an(s) d’expérience"),
            if (row['interview'] != null)
              bold(
                "Entretien · ${dateStr(row['interview'])} (Abidjan)",
                15,
                green,
              ),
            if (tracks) ...[
              gap,
              LinearProgressIndicator(value: progress / steps),
              gap,
              txt(
                '$progress / $steps étapes terminées · ${(100 * progress / steps).round()} %',
              ),
              if (teacher && progress < steps) ...[
                gap,
                panel(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      bold('À suivre · étape ${progress + 1}', 15, green),
                      gap,
                      txt(row['chapters'][progress]),
                    ],
                  ),
                  padding: 12,
                  color: mint,
                ),
              ],
              if (teacher)
                for (final (index, chapter)
                    in (row['chapters'] as List).indexed)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      index < progress
                          ? Icons.check_circle
                          : Icons.school_outlined,
                    ),
                    title: Text(chapter),
                  ),
              if (row['certified'] != null) ...[
                bold('Attestation de suivi', 17, green),
                txt(
                  "Formation suivie le ${dateStr(row['certified'])} · ${post['school']}",
                ),
                SelectableText(row['id']),
              ],
            ],
          ],
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              if (teacher && !applications) ...[
                TextButton.icon(
                  onPressed: busy
                      ? null
                      : () => command(
                          row['favorite']
                              ? 'Retirer des favoris ?'
                              : 'Ajouter aux favoris ?',
                          path,
                          {'action': 'favorite', 'enabled': !row['favorite']},
                        ),
                  icon: Icon(
                    row['favorite'] ? Icons.favorite : Icons.favorite_border,
                  ),
                  label: const Text('Favoris'),
                ),
                if (!row['applied'])
                  FilledButton(
                    onPressed: busy ? null : () => apply(post),
                    child: Text(
                      post['kind'] == 'job' ? 'Postuler' : 'S’inscrire',
                    ),
                  )
                else
                  badge('Déjà inscrit'),
              ],
              if (!teacher && !applications && state != 'archived') ...[
                if (state == 'draft') act('Valider et publier', 'publish'),
                act('Archiver', 'archive'),
              ],
              if (applications && teacher && tracks && progress < steps)
                TextButton(
                  onPressed: busy
                      ? null
                      : () => command(
                          'Confirmer cette étape ?',
                          path,
                          action('advance'),
                          note:
                              'Je confirme avoir terminé l’étape ${progress + 1} de la formation « ${post["title"]} ». Cette progression est déclarative. L’attestation nécessite une validation administrative.',
                        ),
                  child: Text('Valider l’étape ${progress + 1}'),
                ),
              if (applications && !teacher) ...[
                if (state == 'completed')
                  act('Délivrer l’attestation', 'certify'),
                if (post['kind'] == 'job')
                  TextButton(
                    onPressed: busy ? null : () => cv(path),
                    child: const Text('Consulter le CV'),
                  ),
                if (['pending', 'interview'].contains(state)) ...[
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => dialog(
                            'Entretien',
                            {'interview': 'AAAA-MM-JJ HH:MM (Abidjan)'},
                            (d) async {
                              final dt = DateTime.tryParse(
                                "${d['interview']}Z",
                              );
                              if (dt == null ||
                                  dt
                                          .toIso8601String()
                                          .substring(0, 16)
                                          .replaceFirst('T', ' ') !=
                                      d['interview'])
                                throw 'Date invalide.';
                              await widget.api.call(path, {
                                ...action('interview'),
                                'interview': dt.toIso8601String(),
                              });
                            },
                          ),
                    child: const Text('Planifier un entretien'),
                  ),
                  act('Retenir', 'accepted'),
                  act('Refuser', 'declined'),
                ],
              ],
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tabs = [
      'Annonces',
      teacher ? 'Mon suivi' : 'Candidatures',
      if (teacher) ...['Favoris', 'Abonnement'],
    ];
    final current = data;
    return ListView(
      controller: scroll,
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (int i = 0; i < tabs.length; i++)
              ChoiceChip(
                label: Text(tabs[i]),
                selected: i == tab,
                onSelected: busy
                    ? null
                    : (_) {
                        tab = i;
                        filters = {};
                        page = 1;
                        load();
                      },
              ),
            IconButton(
              tooltip: 'Actualiser',
              onPressed: busy ? null : load,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        gap,
        if (!teacher && !applications)
          Wrap(
            spacing: 6,
            children: [
              for (final status in ['draft', 'published', 'archived'])
                FilterChip(
                  label: Text(
                    status == 'draft' ? 'À valider' : _states[status]!,
                  ),
                  selected: filters['state'] == status,
                  onSelected: busy
                      ? null
                      : (enable) {
                          if (enable) {
                            filters['state'] = status;
                          } else {
                            filters.remove('state');
                          }
                          page = 1;
                          load();
                        },
                ),
            ],
          ),
        if (tab != 3)
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final k in _kinds.entries)
                FilterChip(
                  label: Text(k.value),
                  selected: kind == k.key,
                  onSelected: busy
                      ? null
                      : (selected) {
                          kind = selected ? k.key : null;
                          page = 1;
                          load();
                        },
                ),
              TextButton.icon(
                onPressed: busy ? null : filter,
                icon: const Icon(Icons.tune),
                label: const Text('Filtrer'),
              ),
              if (filters.isNotEmpty || kind != null)
                TextButton(
                  onPressed: busy
                      ? null
                      : () {
                          filters = {};
                          kind = null;
                          page = 1;
                          load();
                        },
                  child: const Text('Effacer les filtres'),
                ),
            ],
          ),
        space,
        if (!teacher)
          button('Nouvelle annonce', busy ? null : create, icon: Icons.add),
        if (teacher && tab == 3) ...[
          bold('Gérer mes alertes', 20),
          space,
          txt(
            'Recevez une notification dans votre boîte privée à chaque nouvelle publication. Vous pouvez retirer votre consentement à tout moment, sans modifier vos inscriptions ou vos candidatures.',
            15,
            muted,
          ),
          space,
        ],
        if (teacher && current != null && (tab == 3 || widget.initial.isEmpty))
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Alertes emploi et formation'),
            subtitle: const Text(
              'Abonnement gratuit aux publications dans MINPROF',
            ),
            value: current['subscribed'],
            onChanged: busy
                ? null
                : (v) => command(
                    v ? 'Activer les alertes ?' : 'Désactiver les alertes ?',
                    'careers/subscription',
                    {'enabled': v},
                    note: v
                        ? 'J’accepte de recevoir les nouvelles publications dans MINPROF. Aucun SMS ou e-mail ne sera envoyé.'
                        : 'Vous ne recevrez plus de nouvelles alertes. Les inscriptions et les favoris seront conservés.',
                  ),
          ),
        space,
        if (busy) const LinearProgressIndicator(),
        if (error != null) ...[txt(error!), button('Réessayer', load)],
        if (current != null && tab != 3) ...[
          txt(
            "${current['total']} résultat(s) · ${dateStr(current['updated'])}",
            14,
            muted,
          ),
          space,
          if (current['total'] == 0)
            txt('Aucun résultat pour cette sélection.'),
          for (final item in current['items']) ...[card(item), space],
          if (current['pages'] > 1)
            Wrap(
              children: [
                if (page > 1)
                  TextButton(
                    onPressed: busy
                        ? null
                        : () {
                            page--;
                            load();
                          },
                    child: const Text('Précédent'),
                  ),
                txt("$page / ${current['pages']}"),
                if (page < current['pages'])
                  TextButton(
                    onPressed: busy
                        ? null
                        : () {
                            page++;
                            load();
                          },
                    child: const Text('Suivant'),
                  ),
              ],
            ),
        ],
      ],
    );
  }
}
