import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

const _kinds = {
  'school': 'Établissements',
  'program': 'Programmes',
  'exam': 'Examens blancs',
};
const _labels = {
  'title': 'Intitulé',
  'year': 'Année scolaire (AAAA-AAAA)',
  'locality': 'Commune',
  'cycle': 'Cycle',
  'grade': 'Classe',
  'series': 'Série (facultatif)',
  'competency': 'Compétence',
  'objective': 'Objectif pédagogique',
  'examDate': 'Date de l’examen (AAAA-MM-JJ)',
  'issuer': 'Organisme émetteur',
  'source': 'Référence publique du document',
  'documentDate': 'Date du document (AAAA-MM-JJ)',
  'agreement': 'Référence privée de la convention',
};

class CurriculumDesk extends StatefulWidget {
  const CurriculumDesk({super.key, required this.api, required this.admin});
  final Api api;
  final bool admin;
  @override
  State<CurriculumDesk> createState() => _CurriculumDeskState();
}

class _CurriculumDeskState extends State<CurriculumDesk> {
  late final String session;
  String get root => widget.admin ? 'admin/curriculum' : 'me/curriculum';
  final q = TextEditingController();
  final year = TextEditingController();
  String kind = 'program';
  String? history, error;
  int page = 1;
  Data? data;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
    load();
  }

  @override
  void dispose() {
    q.dispose();
    year.dispose();
    super.dispose();
  }

  Future<Data> request(String path, [Data? input]) async {
    if (session != widget.api.sessionId) throw SessionExpired();
    final Data response = await widget.api.call(path, input);
    if (session != widget.api.sessionId) throw SessionExpired();
    return response;
  }

  Future<void> load({int target = 1, Data? withdraw}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
      data = null;
      page = target;
    });
    try {
      if (withdraw != null) {
        await request('$root/${withdraw["id"]}', {
          'withdraw': true,
          'version': withdraw['version'],
        });
      }
      final route = Uri(
        path: history == null ? root : '$root/$history',
        queryParameters: {
          'page': '$target',
          if (history == null) ...{
            'kind': kind,
            if (q.text.trim().isNotEmpty) 'q': q.text.trim(),
            if (year.text.trim().isNotEmpty) 'year': year.text.trim(),
          },
        },
      );
      final fresh = await request(route.toString());
      if (!mounted) return;
      data = fresh;
      page = fresh['page'];
    } catch (e) {
      if (!mounted) return;
      if (e is SessionExpired || session != widget.api.sessionId) {
        Navigator.pop(context, true);
        return;
      }
      error = e is String ? e : 'Impossible de charger le référentiel.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit([Data? row]) async {
    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _Editor(
        kind: kind,
        row: row,
        subjects: List<String>.from(data!['subjects']),
        save: (body) =>
            request(row == null ? root : '$root/${row["id"]}', body),
      ),
    );
    if (!mounted) return;
    if (result == 'expired') {
      Navigator.pop(context, true);
    } else if (result == 'saved') {
      q.clear();
      year.clear();
      await load();
    }
  }

  Future<void> withdraw(Data row) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Retirer la publication ?'),
        content: const Text(
          'La fiche quittera le catalogue des familles et des répétiteurs. Les versions précédentes resteront accessibles à l’administration.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirmer'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) await load(target: page, withdraw: row);
  }

  Widget entry(Data row) {
    final d = row['details'];
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              badge(row['year']),
              if (widget.admin)
                badge(
                  '${row["published"] ? "Publié" : "Brouillon"} · v${row["version"]}',
                  bg: row['published'] ? mint : warm,
                ),
              if (d['partner'] == true && row['published'] == true)
                badge('Partenariat contrôlé'),
            ],
          ),
          gap,
          bold(row['title'], 18),
          gap,
          if (row['kind'] == 'school')
            txt(d['locality'])
          else ...[
            txt(
              [
                d['cycle'],
                d['grade'],
                d['series'],
                d['subject'],
              ].where((e) => e != '').join(' · '),
            ),
            if (row['kind'] == 'exam')
              bold('Examen · ${d["examDate"]}', 16, green),
            gap,
            txt('Compétence · ${d["competency"]}'),
            txt('Objectif · ${d["objective"]}'),
          ],
          gap,
          txt(
            'Source · ${d["issuer"]} · ${d["source"]} · ${d["documentDate"]}',
            13,
            muted,
          ),
          if (widget.admin && history == null)
            Wrap(
              spacing: 6,
              children: [
                TextButton(
                  onPressed: () => edit(row),
                  child: const Text('Réviser'),
                ),
                TextButton(
                  onPressed: () {
                    history = row['id'];
                    load();
                  },
                  child: const Text('Historique'),
                ),
                if (row['published'])
                  TextButton(
                    onPressed: () => withdraw(row),
                    child: const Text('Retirer'),
                  ),
              ],
            ),
        ],
      ),
      padding: 14,
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.api.sessionId == session ? data : null;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 850),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(
                  child: bold(
                    history == null
                        ? 'Référentiel pédagogique'
                        : 'Historique de la fiche',
                    22,
                  ),
                ),
                IconButton(
                  onPressed: busy ? null : () => load(target: page),
                  tooltip: 'Actualiser',
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            if (history != null)
              button(
                'Retour au catalogue',
                busy
                    ? null
                    : () {
                        history = null;
                        load();
                      },
                secondary: true,
              )
            else ...[
              txt(
                'Côte d’Ivoire · Publications documentées, contrôlées par l’équipe MINPROF.',
                14,
                muted,
              ),
              gap,
              Wrap(
                spacing: 6,
                children: [
                  for (final entry in _kinds.entries)
                    ChoiceChip(
                      label: Text(entry.value),
                      selected: kind == entry.key,
                      onSelected: busy
                          ? null
                          : (_) {
                              kind = entry.key;
                              q.clear();
                              load();
                            },
                    ),
                ],
              ),
              TextField(
                controller: q,
                enabled: !busy,
                decoration: const InputDecoration(
                  labelText: 'Rechercher dans le catalogue',
                ),
                onSubmitted: (_) => load(),
              ),
              TextField(
                controller: year,
                enabled: !busy,
                decoration: const InputDecoration(
                  labelText: 'Année scolaire (AAAA-AAAA)',
                ),
                onSubmitted: (_) => load(),
              ),
              gap,
              Wrap(
                spacing: 8,
                children: [
                  button('Filtrer', busy ? null : load, secondary: true),
                  if (widget.admin && d != null)
                    button('Ajouter une fiche', () => edit()),
                ],
              ),
            ],
            space,
            if (busy) const LinearProgressIndicator(),
            if (error != null) ...[
              txt(error!),
              button('Réessayer', () => load(target: page)),
            ],
            if (d != null) ...[
              if ((d['items'] as List).isEmpty)
                panel(txt('Aucune fiche pour cette sélection.')),
              for (final row in d['items']) ...[entry(row), gap],
              if (d['pages'] > 1)
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    IconButton(
                      tooltip: 'Page précédente',
                      onPressed: page > 1 ? () => load(target: page - 1) : null,
                      icon: const Icon(Icons.chevron_left),
                    ),
                    txt('$page / ${d["pages"]}'),
                    IconButton(
                      tooltip: 'Page suivante',
                      onPressed: page < d['pages']
                          ? () => load(target: page + 1)
                          : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Editor extends StatefulWidget {
  const _Editor({
    required this.kind,
    required this.row,
    required this.subjects,
    required this.save,
  });
  final String kind;
  final Data? row;
  final List<String> subjects;
  final Future<Data> Function(Data) save;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  final fields = {for (final key in _labels.keys) key: TextEditingController()};
  bool checked = false, partner = false, busy = false;
  String? subject, error;
  bool get school => widget.kind == 'school';
  @override
  void initState() {
    super.initState();
    final row = widget.row;
    if (row == null) return;
    final details = row['details'];
    for (final item in fields.entries) {
      item.value.text = row[item.key] ?? details[item.key] ?? '';
    }
    partner = details['partner'];
    if (widget.subjects.contains(details['subject']))
      subject = details['subject'];
  }

  @override
  void dispose() {
    for (final controller in fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> save(bool publish) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.save({
        'kind': widget.kind,
        'title': fields['title']!.text,
        'year': fields['year']!.text,
        'version': widget.row?['version'] ?? 0,
        'published': publish,
        'checked': checked,
        'agreement': partner ? fields['agreement']!.text : '',
        'details': <String, dynamic>{
          for (final key in _labels.keys)
            if (!const ['title', 'year', 'agreement'].contains(key))
              key: fields[key]!.text,
          'subject': subject ?? '',
          'partner': partner,
        },
      });
      if (mounted) Navigator.pop(context, 'saved');
    } on SessionExpired {
      if (mounted) Navigator.pop(context, 'expired');
    } catch (e) {
      if (mounted)
        setState(() {
          busy = false;
          error = e is String
              ? e
              : 'Enregistrement impossible. Rechargez le catalogue avant de réessayer.';
        });
    }
  }

  Widget field(String key) => TextField(
    controller: fields[key],
    enabled: !busy,
    decoration: InputDecoration(labelText: _labels[key]),
    maxLines: const ['objective', 'source', 'competency'].contains(key) ? 3 : 1,
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(_kinds[widget.kind]!),
    content: SizedBox(
      width: 540,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          txt(
            'Citez un document consultable. Aucune coordonnée personnelle ni lien privé.',
            14,
            muted,
          ),
          field('title'),
          field('year'),
          if (school) ...[
            field('locality'),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: partner,
              title: const Text('École partenaire'),
              onChanged: busy
                  ? null
                  : (x) => setState(() {
                      partner = x!;
                      checked = false;
                    }),
            ),
            if (partner) field('agreement'),
          ] else ...[
            field('cycle'),
            field('grade'),
            field('series'),
            DropdownButtonFormField<String>(
              initialValue: subject,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Matière active'),
              items: [
                for (final option in widget.subjects)
                  DropdownMenuItem(value: option, child: Text(option)),
              ],
              onChanged: busy ? null : (x) => setState(() => subject = x),
            ),
            if (widget.subjects.isEmpty)
              txt('Activez une matière avant de créer cette fiche.', 14, muted),
            field('competency'),
            field('objective'),
            if (widget.kind == 'exam') field('examDate'),
          ],
          field('issuer'),
          field('source'),
          field('documentDate'),
          if (widget.row?['published'] == true)
            txt(
              'Enregistrer en brouillon retire la publication actuelle.',
              14,
              muted,
            ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: checked,
            title: Text(
              partner
                  ? 'J’ai contrôlé la source et la convention de partenariat.'
                  : 'J’ai contrôlé la source et le contenu.',
            ),
            onChanged: busy ? null : (x) => setState(() => checked = x!),
          ),
          if (error != null) txt(error!),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      TextButton(
        onPressed: busy ? null : () => save(false),
        child: const Text('Brouillon'),
      ),
      FilledButton(
        onPressed: busy || !checked ? null : () => save(true),
        child: const Text('Publier'),
      ),
    ],
  );
}
