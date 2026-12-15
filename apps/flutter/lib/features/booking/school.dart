part of '../../main.dart';

extension SchoolView on AppState {
  Future<void> schoolResults() async {
    final choices = <String, String>{};
    if (parent) {
      for (final c in children) {
        choices[c['id']] = "${c['nickname']} · ${c['grade']}";
      }
    } else if (teacher) {
      final seen = <String>{};
      for (final b in bookings) {
        if (b['state'] == 'Terminée' &&
            b['blocked'] != true &&
            b['learner_ref'] != null &&
            seen.add(b['learner_ref'])) {
          choices[b['id']] = "${b['nickname']} · ${b['grade']}";
        }
      }
    } else {
      return;
    }
    if (choices.isEmpty) {
      say(
        parent
            ? 'Ajoutez un enfant pour suivre ses résultats.'
            : 'Aucune séance terminée à afficher.',
      );
      return;
    }
    final result = await sheet<String>(
      'Résultats scolaires',
      (_) => SchoolPanel(
        api: api,
        parent: parent,
        choices: choices,
        initial: child?['id'],
        subjects: List<String>.from(me?['subjects'] ?? const []),
      ),
    );
    if (result == 'expired') throw SessionExpired();
  }
}

class SchoolPanel extends StatefulWidget {
  const SchoolPanel({
    super.key,
    required this.api,
    required this.parent,
    required this.choices,
    required this.subjects,
    this.initial,
  });
  final Api api;
  final bool parent;
  final Map<String, String> choices;
  final List<String> subjects;
  final String? initial;
  @override
  State<SchoolPanel> createState() => _SchoolPanelState();
}

class _SchoolPanelState extends State<SchoolPanel> {
  late String target = widget.choices.containsKey(widget.initial)
      ? widget.initial!
      : widget.choices.keys.first;
  final today = DateTime.now().toUtc();
  late String period = today.year.toString();
  bool waiting = false;
  Data? page;
  final limits = <Object, int>{};
  Widget more(Object section, int total) {
    final count = limits[section] ?? 10;
    if (total <= count) return const SizedBox.shrink();
    return TextButton(
      onPressed: () => setState(() => limits[section] = count + 10),
      child: Text('Afficher la suite ($count/$total)'),
    );
  }

  String? ranking(Data stats) {
    final average = stats['average'];
    if (average == null) return null;
    final others = (page!['stats'] as List).where(
      (s) =>
          s['source'] == stats['source'] &&
          s['average'] != null &&
          s['average'] != average,
    );
    if (others.isEmpty) return null;
    if (others.every((s) => s['average'] < average))
      return 'Meilleure moyenne pour cette source';
    if (others.every((s) => s['average'] > average))
      return 'Moyenne la plus basse pour cette source';
    return null;
  }

  String? error;
  String get route =>
      "school/${widget.parent ? 'learners' : 'lessons'}/$target";
  @override
  void initState() {
    super.initState();
    load();
  }

  String get params =>
      int.tryParse(period) == null ? 'period=$period' : 'year=$period';

  Future<void> exportPdf() async {
    if (!widget.parent || waiting) return;
    final session = widget.api.sessionId;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Enregistrer le bilan ?'),
        content: const SingleChildScrollView(
          child: Text(
            'Le PDF contient les notes et les moyennes de la période choisie. Il restera sur votre appareil après déconnexion. Conservez-le dans un espace privé.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Télécharger le PDF'),
          ),
        ],
      ),
    );
    if (!mounted || confirm != true || widget.api.sessionId != session) return;
    setState(() {
      waiting = true;
      error = null;
    });
    try {
      final result = await widget.api.call('$route?$params&export=pdf');
      if (!mounted ||
          session != widget.api.sessionId ||
          ModalRoute.of(context)?.isCurrent != true)
        return;
      await FilePicker.platform.saveFile(
        fileName: 'minprof-bilan-$period.pdf',
        bytes: base64Decode(result['content']),
      );
    } on SessionExpired {
      if (mounted) Navigator.pop(context, 'expired');
    } catch (e) {
      error = e is String
          ? e
          : 'Impossible de télécharger le bilan. Réessayez.';
    } finally {
      if (mounted) setState(() => waiting = false);
    }
  }

  Future<void> load() async {
    setState(() {
      waiting = true;
      page = null;
      limits.clear();
      error = null;
    });
    try {
      final result = await widget.api.call('$route?$params') as Data;
      if (mounted) setState(() => page = result);
    } on SessionExpired {
      if (mounted) Navigator.pop(context, 'expired');
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => waiting = false);
    }
  }

  Future<void> importCsv() async {
    setState(() {
      waiting = true;
      error = null;
    });
    try {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text("Importer pour ${widget.choices[target]}"),
          content: const SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Fichier CSV UTF-8 de 16 Ko et 50 résultats maximum. Première ligne obligatoire',
                ),
                SizedBox(height: 12),
                SelectableText(
                  'date;matiere;type;note;bareme;coefficient;appreciation',
                ),
                SizedBox(height: 12),
                Text(
                  'Date au format AAAA-MM-JJ. Type Devoir, Interrogation ou Examen. Pour une absence, indiquez ABS. Les lignes identiques sont ignorées. Le fichier sélectionné sera importé dans votre espace privé.',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Choisir le fichier'),
            ),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['csv'],
        withData: true,
      );
      if (result == null || !mounted) return;
      final bytes = result.files.single.bytes;
      if (bytes == null || bytes.length > 16000)
        throw 'Fichier inaccessible ou supérieur à 16 Ko.';
      final response = await widget.api.call(route, {
        'csv': utf8.decode(bytes),
      });
      if (!mounted) return;
      period = response['year'];
      await load();
    } on SessionExpired {
      if (mounted) Navigator.pop(context, 'expired');
    } on FormatException {
      if (mounted)
        setState(() => error = 'Utilisez un fichier CSV encodé en UTF-8.');
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => waiting = false);
    }
  }

  Future<void> editor([Data? report]) async {
    final response = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _SchoolEditor(
        api: widget.api,
        subjects: widget.subjects,
        report: report,
        label: widget.choices[target]!,
        route: report == null ? route : "school/lessons/${report['lesson']}",
      ),
    );
    if (!mounted) return;
    if (response == 'expired') {
      Navigator.pop(context, 'expired');
      return;
    }
    if (response != null) {
      if (report == null) period = response;
      await load();
    }
  }

  Widget chooser(
    String label,
    String selected,
    Map<String, String> options,
    ValueChanged<String> select,
  ) => DropdownButtonFormField<String>(
    key: ValueKey((label, selected)),
    initialValue: selected,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final opt in options.entries)
        DropdownMenuItem(
          value: opt.key,
          child: Text(opt.value, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: waiting
        ? null
        : (value) {
            if (value != null) {
              select(value);
              load();
            }
          },
  );
  Widget group(Data stats, List grades) {
    final rows = grades.where(
      (g) => g['subject'] == stats['subject'] && g['source'] == stats['source'],
    );
    final change = stats['change'];
    final section = (stats['subject'], stats['source']);
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          bold(stats['subject'], 17),
          txt(
            stats['source'] == 'teacher'
                ? 'Évaluations du répétiteur'
                : stats['source'] == 'import'
                ? 'Fichier scolaire du parent · non vérifié'
                : 'Déclarations du parent',
            14,
            muted,
          ),
          gap,
          bold(
            stats['average'] == null
                ? 'Aucune note'
                : "Moyenne · ${_mark(stats['average'])}/20",
            20,
            green,
          ),
          if (ranking(stats) case final String label) txt(label, 14, muted),
          if (change != null)
            txt(
              "Du premier au dernier résultat · ${change > 0 ? '+' : ''}${_mark(change)} pt",
            ),
          if (stats['decline'] == true)
            txt(
              'Baisse sur les deux dernières notes.',
              14,
              const Color(0xff944300),
            ),
          for (final item in rows.toList().reversed.take(
            limits[section] ?? 10,
          )) ...[
            space,
            txt("${item['day']} · ${item['kind']}", 14, muted),
            if (item['score'] == null)
              txt('Absence · hors moyenne')
            else ...[
              txt(
                "${_mark(item['score'])}/${item['scale']} · coefficient ${_mark(item['weight'])}",
              ),
              gap,
              LinearProgressIndicator(
                value: item['normalized'] / 20,
                semanticsLabel: 'Note sur vingt',
                semanticsValue: "${item['normalized']} sur 20",
                minHeight: 7,
                borderRadius: BorderRadius.circular(6),
              ),
            ],
            if (item['comment'] != '') txt(item['comment'], 14),
          ],
          more(section, rows.length),
        ],
      ),
      padding: 14,
    );
  }

  Widget attendance(Data summary) {
    final rows = summary['rows'] as List;
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          bold('Assiduité des cours à domicile', 17, green),
          gap,
          txt(
            'Réservations visibles dont l’heure prévue est passée sur la période.',
            14,
            muted,
          ),
          if (rows.isEmpty)
            txt('Aucune séance à présenter pour cette période.')
          else ...[
            gap,
            bold("Cours terminés · ${summary['completed']}", 16),
            txt("Réservations annulées · ${summary['cancelled']}"),
            txt("Autres états · ${summary['other']}"),
            const Divider(),
            txt("Séances avec litige signalé · ${summary['disputes']}"),
            txt("Séances avec absence signalée · ${summary['absences']}"),
            gap,
            txt(
              'Une séance peut avoir plusieurs signalements, même après clôture du dossier. Ces mentions ne prouvent ni la présence ni l’absence de l’élève.',
              14,
              muted,
            ),
            ExpansionTile(
              key: ValueKey((target, period, 'attendance')),
              tilePadding: EdgeInsets.zero,
              title: Text('Détail des séances (${rows.length})'),
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final item in rows.take(limits['attendance'] ?? 10)) ...[
                  gap,
                  bold("${dateStr(item['start'])} · ${item['subject']}", 15),
                  txt(item['state'], 14, muted),
                  if (item['dispute'] == true) txt('Litige signalé', 14),
                  if (item['absence'] == true) txt('Absence signalée', 14),
                  const Divider(),
                ],
                more('attendance', rows.length),
              ],
            ),
          ],
        ],
      ),
      padding: 14,
      color: paper,
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      chooser('Élève', target, widget.choices, (v) => target = v),
      space,
      chooser('Période', period, {
        'week': 'Cette semaine',
        'month': 'Ce mois',
        for (int i = today.year; i >= 2000; i--) "$i": "Année $i",
      }, (v) => period = v),
      gap,
      if (widget.parent && widget.subjects.isNotEmpty)
        button(
          'Déclarer un résultat',
          waiting ? null : () => editor(),
          icon: Icons.add,
        ),
      if (widget.parent)
        TextButton.icon(
          onPressed: waiting ? null : importCsv,
          icon: const Icon(Icons.upload_file),
          label: const Text('Importer un bulletin CSV'),
        ),
      if (waiting)
        const LinearProgressIndicator()
      else
        TextButton.icon(
          onPressed: load,
          icon: const Icon(Icons.refresh),
          label: const Text('Actualiser'),
        ),
      if (error != null) txt(error!),
      if (page case final Data data) ...[
        if (widget.parent && (data['grades'] as List).isNotEmpty)
          OutlinedButton.icon(
            onPressed: waiting ? null : exportPdf,
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: const Text('Bilan PDF'),
          ),
        txt("Mis à jour le ${dateStr(data['updated'])}", 13, muted),
        if (widget.parent && data['attendance'] is Data) ...[
          space,
          attendance(data['attendance']),
          space,
        ],
        txt(
          'Moyennes pondérées sur 20, calculées séparément pour chaque source.',
          14,
          muted,
        ),
        if ((data['stats'] as List).isEmpty)
          txt('Aucune note pour cette période.'),
        for (final stats in data['stats']) ...[
          space,
          group(stats, data['grades']),
        ],
        space,
        bold('Rapports validés', 19),
        if ((data['reports'] as List).isEmpty)
          txt('Aucun rapport sur cette période.'),
        for (final report in (data['reports'] as List).reversed.take(
          limits['reports'] ?? 10,
        ))
          ExpansionTile(
            key: ValueKey(report['lesson']),
            title: Text(report['subject']),
            subtitle: Text(report['day']),
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  bold('Rapport original', 15, green),
                  for (final row in (report['original'] as Map).entries)
                    txt("${row.key} · ${row.value}"),
                  for (final edit in report['additions']) ...[
                    space,
                    bold(
                      "Complément ${edit['revision']} · ${dateStr(edit['created'])}",
                      14,
                    ),
                    txt(edit['comment']),
                  ],
                  if (!widget.parent)
                    TextButton(
                      onPressed: () => editor(report),
                      child: const Text('Ajouter un complément'),
                    ),
                ],
              ),
            ],
          ),
        more('reports', (data['reports'] as List).length),
      ],
    ],
  );
}

class _SchoolEditor extends StatefulWidget {
  const _SchoolEditor({
    required this.api,
    required this.route,
    required this.label,
    required this.subjects,
    this.report,
  });
  final Api api;
  final String route, label;
  final List<String> subjects;
  final Data? report;
  @override
  State<_SchoolEditor> createState() => _SchoolEditorState();
}

class _SchoolEditorState extends State<_SchoolEditor> {
  String? subject, error;
  String kind = 'Devoir', score = '', scale = '20', weight = '1', comment = '';
  DateTime day = DateTime.now().toUtc();
  bool absent = false, saving = false;
  final token = key();
  num? number(String input) => num.tryParse(input.replaceAll(',', '.').trim());
  Future<void> save() async {
    if (saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final report = widget.report;
      final n = number(score), max = int.tryParse(scale), coef = number(weight);
      if (report == null &&
          (subject == null ||
              max == null ||
              max < 1 ||
              max > 1000 ||
              coef == null ||
              !coef.isFinite ||
              coef <= 0 ||
              coef > 100 ||
              (!absent && (n == null || !n.isFinite || n < 0 || n > max))))
        throw 'Vérifiez la matière, la note, le barème et le coefficient.';
      if (report != null && comment.trim().isEmpty)
        throw 'Renseignez votre complément.';
      await widget.api.call(widget.route, {
        'token': token,
        'comment': comment.trim(),
        if (report != null)
          'revision': (report['additions'] as List).length + 1
        else ...{
          'subject': subject,
          'day': day.toIso8601String().split('T').first,
          'kind': kind,
          'score': absent ? null : n,
          'scale': max,
          'weight': coef,
        },
      });
      if (mounted) Navigator.pop(context, day.year.toString());
    } on SessionExpired {
      if (mounted) Navigator.pop(context, 'expired');
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Widget field(String label, String value, ValueChanged<String> change) =>
      TextFormField(
        initialValue: value,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: label),
        onChanged: change,
      );
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(
      20,
      20,
      20,
      MediaQuery.viewInsetsOf(context).bottom + 20,
    ),
    child: AbsorbPointer(
      absorbing: saving,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          bold(widget.label, 20),
          space,
          if (widget.report == null) ...[
            DropdownButtonFormField<String>(
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Matière'),
              items: [
                for (final s in widget.subjects)
                  DropdownMenuItem(
                    value: s,
                    child: Text(s, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) => subject = v,
            ),
            gap,
            Wrap(
              spacing: 6,
              children: [
                for (final k in ['Devoir', 'Interrogation', 'Examen'])
                  ChoiceChip(
                    label: Text(k),
                    selected: k == kind,
                    onSelected: (_) => setState(() => kind = k),
                  ),
              ],
            ),
            TextButton(
              onPressed: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: day,
                  firstDate: DateTime(2000),
                  lastDate: DateTime.now().toUtc(),
                );
                if (d != null && mounted) setState(() => day = d);
              },
              child: Text("Date · ${day.day}/${day.month}/${day.year}"),
            ),
            CheckboxListTile(
              value: absent,
              title: const Text('Absence sans note'),
              onChanged: (v) => setState(() => absent = v!),
            ),
            if (!absent) ...[
              field('Note', score, (v) => score = v),
              space,
              field('Barème', scale, (v) => scale = v),
              space,
              field('Coefficient', weight, (v) => weight = v),
              space,
            ],
          ] else ...[
            txt('Le rapport validé sera conservé avec ce complément.'),
            space,
          ],
          TextFormField(
            maxLength: 400,
            maxLines: 3,
            decoration: InputDecoration(
              labelText: widget.report == null
                  ? 'Appréciation facultative'
                  : 'Complément au rapport',
            ),
            onChanged: (v) => comment = v,
          ),
          if (error != null) txt(error!),
          gap,
          button('Enregistrer', saving ? null : save),
          TextButton(
            onPressed: saving ? null : () => Navigator.pop(context),
            child: const Text('Annuler'),
          ),
        ],
      ),
    ),
  );
}
