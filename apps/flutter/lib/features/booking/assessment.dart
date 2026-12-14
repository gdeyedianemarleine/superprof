part of '../../main.dart';

extension AssessmentView on AppState {
  Future<void> assessment(Data b) async {
    if ((!teacher && !parent) ||
        b['state'] != 'Terminée' ||
        b['blocked'] == true)
      return;
    final route = "bookings/${b['id']}/assessment";
    final initial = await api.call(route) as Data;
    final result = await sheet<String>(
      'Progression scolaire',
      (_) => AssessmentPanel(
        initial: initial,
        teacher: teacher,
        start: b['start'],
        request: (body) async => await api.call(route, body) as Data,
      ),
    );
    if (result == 'expired') throw SessionExpired();
  }
}

String _mark(num value) => value
    .toStringAsFixed(2)
    .replaceFirst(RegExp(r'\.?0+$'), '')
    .replaceAll('.', ',');

String _assessmentDate(String iso) {
  final date = DateTime.parse(iso).toUtc();
  return '${two(date.day)}/${two(date.month)}/${date.year} à ${two(date.hour)} h ${two(date.minute)}';
}

class AssessmentPanel extends StatefulWidget {
  const AssessmentPanel({
    super.key,
    required this.initial,
    required this.teacher,
    required this.start,
    required this.request,
  });
  final Data initial;
  final bool teacher;
  final String start;
  final Future<Data> Function(Data? body) request;
  @override
  State<AssessmentPanel> createState() => _AssessmentPanelState();
}

class _AssessmentPanelState extends State<AssessmentPanel> {
  late Data snapshot = widget.initial;
  final score = TextEditingController(), comment = TextEditingController();
  late int scale =
      snapshot['current']?['scale'] ??
      (history.isEmpty ? 20 : history.last['scale']);
  int limit = 6;
  bool busy = false, saved = false, retry = false;
  Data? confirmation;
  String? error;
  List<Data> get history => (snapshot['history'] as List).cast<Data>();
  bool get canRecord =>
      !saved &&
      widget.teacher &&
      snapshot['can_record'] == true &&
      snapshot['current'] == null;

  @override
  void dispose() {
    score.dispose();
    comment.dispose();
    super.dispose();
  }

  void review() {
    final raw = score.text.trim().replaceAll(',', '.');
    final value = num.tryParse(raw);
    setState(() {
      error = null;
      if (!RegExp(r'^[0-9]{1,3}(\.[0-9]{1,2})?$').hasMatch(raw) ||
          value == null ||
          value < 0 ||
          value > scale) {
        error =
            'Indiquez une note entre 0 et $scale, avec deux décimales au maximum.';
      } else if (comment.text.trim().isEmpty ||
          comment.text.trim().runes.length > 400) {
        error = 'Ajoutez un commentaire de 1 à 400 caractères.';
      } else {
        confirmation = {
          'score': value,
          'scale': scale,
          'comment': comment.text.trim(),
          'version': snapshot['version'],
        };
      }
    });
  }

  Future<void> submit({bool refresh = false}) async {
    if (busy || (!refresh && (!canRecord || confirmation == null))) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (!refresh) {
        final receipt = await widget.request(confirmation);
        if (!mounted) return;
        if (receipt['recorded'] != true)
          throw 'Actualisez pour vérifier la note.';
        setState(() {
          saved = true;
          confirmation = null;
          score.clear();
          comment.clear();
        });
      }
      final updated = await widget.request(null);
      if (!mounted) return;
      snapshot = updated;
      confirmation = null;
      limit = 6;
      retry = false;
      if (!canRecord) {
        score.clear();
        comment.clear();
      }
      scale = updated['current']?['scale'] ?? scale;
    } on SessionExpired {
      if (mounted && ModalRoute.of(context)?.isCurrent == true)
        Navigator.pop(context, 'expired');
    } catch (e) {
      retry = true;
      error = e is String
          ? e
          : 'Connexion interrompue. Actualisez pour vérifier si la note a été enregistrée.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget entry(Data row, {bool current = false}) {
    final value = row['score'] as num;
    final total = row['scale'] as int;
    final delta = row['delta'] as num?;
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (current) bold('Cette séance', 15, green),
          txt(_assessmentDate(row['date']), 14, muted),
          gap,
          bold('${_mark(value)} / $total', 23),
          gap,
          LinearProgressIndicator(
            value: value / total,
            minHeight: 7,
            borderRadius: BorderRadius.circular(6),
            color: green,
            backgroundColor: line,
            semanticsLabel: 'Note sur $total',
            semanticsValue: _mark(value),
          ),
          gap,
          txt(
            delta == null
                ? 'Première note sur $total dans cet historique.'
                : delta == 0
                ? 'Même note que la fois précédente sur $total.'
                : "${delta > 0 ? '+' : ''}${_mark(delta)} ${delta.abs() > 1 ? 'points' : 'point'} depuis la note précédente sur $total.",
            14,
            green,
          ),
          gap,
          txt(row['comment']),
        ],
      ),
      padding: 14,
      color: current ? mint : paper,
    );
  }

  Widget scales(Iterable<int> values) => Wrap(
    spacing: 8,
    runSpacing: 4,
    children: [
      for (final value in values)
        ChoiceChip(
          label: Text('Sur $value'),
          selected: scale == value,
          onSelected: busy || confirmation != null
              ? null
              : (_) => setState(() {
                  scale = value;
                  limit = 6;
                  error = null;
                }),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final current = snapshot['current'] as Data?;
    final available = history.map((r) => r['scale'] as int).toSet().toList()
      ..sort();
    final rows = history.reversed
        .where(
          (r) =>
              r['scale'] == scale &&
              (current == null || r['date'] != current['date']),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bold(snapshot['subject'], 20, green),
        if (saved)
          Semantics(
            liveRegion: true,
            child: txt('Évaluation enregistrée.', 15, green),
          ),
        gap,
        if (current != null)
          entry(current, current: true)
        else ...[
          txt('Séance du ${_assessmentDate(widget.start)}', 14, muted),
          gap,
          if (!canRecord)
            txt(
              saved
                  ? 'Actualisation de la note demandée.'
                  : 'Aucune évaluation pour cette séance.',
            )
          else if (confirmation case final data?) ...[
            bold("Note proposée · ${_mark(data['score'])} / $scale", 18),
            gap,
            txt(data['comment']),
            space,
            txt(
              'Le parent verra la note et le commentaire. Après enregistrement, vous ne pourrez plus les modifier.',
              14,
              muted,
            ),
            gap,
            button('Confirmer la note', busy ? null : () => submit()),
            gap,
            button(
              'Modifier',
              busy
                  ? null
                  : () => setState(() {
                      confirmation = null;
                      error = null;
                    }),
              secondary: true,
            ),
          ] else ...[
            bold('Barème de la séance'),
            scales(const [10, 20, 100]),
            gap,
            TextField(
              controller: score,
              enabled: !busy,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Note sur $scale',
                hintText: 'Ex. 8,5',
              ),
            ),
            space,
            txt(
              'Indiquez un acquis et un point à travailler. Évitez les noms, adresses et coordonnées.',
              14,
              muted,
            ),
            gap,
            TextField(
              controller: comment,
              enabled: !busy,
              minLines: 2,
              maxLines: 5,
              maxLength: 400,
              decoration: const InputDecoration(labelText: 'Commentaire'),
            ),
            button('Vérifier avant enregistrement', busy ? null : review),
          ],
        ],
        if (busy) const LinearProgressIndicator(),
        if (error != null) ...[
          gap,
          Semantics(
            liveRegion: true,
            child: txt(error!, 14, Theme.of(context).colorScheme.error),
          ),
        ],
        if (retry)
          TextButton(
            onPressed: busy ? null : () => submit(refresh: true),
            child: const Text('Actualiser les évaluations'),
          ),
        space,
        bold('Historique par barème', 18),
        gap,
        txt(
          widget.teacher
              ? 'Vos évaluations pour cet élève dans cette matière. Seules les notes de même barème sont comparées.'
              : 'Évaluations de cet élève dans cette matière. Seules les notes de même barème sont comparées.',
          14,
          muted,
        ),
        if (!canRecord && available.length > 1) scales(available),
        gap,
        if (rows.isEmpty) txt('Aucune autre note sur $scale.', 14, muted),
        for (final row in rows.take(limit)) ...[entry(row), gap],
        if (rows.length > limit)
          button(
            'Afficher les notes précédentes',
            () => setState(() => limit += 6),
            secondary: true,
          ),
      ],
    );
  }
}
