import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

const _issues = {
  'duplicate': 'Référence en double',
  'missing_reference': 'Référence manquante',
  'missing_local': 'Absent de MINPROF',
  'missing_statement': 'Absent du relevé',
  'amount_mismatch': 'Montant différent',
};
const _limit = 256000;
const _sizeError = 'Le relevé doit contenir au maximum 256 000 octets.';

Future<PlatformFile?> _pick() async {
  final result = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: ['csv'],
    withData: false,
    withReadStream: true,
  );
  return result?.files.single;
}

Future<void> _download(String name, String csv) async {
  await FilePicker.platform.saveFile(fileName: name, bytes: utf8.encode(csv));
}

Future<String> readStatement(PlatformFile file) async {
  if (!file.name.toLowerCase().endsWith('.csv'))
    throw 'Choisissez un fichier CSV.';
  if (file.size > _limit) throw _sizeError;
  final bytes = <int>[];
  await for (final chunk
      in file.readStream ?? Stream.value(file.bytes ?? <int>[])) {
    if (bytes.length + chunk.length > _limit) throw _sizeError;
    bytes.addAll(chunk);
  }
  final content = utf8.decode(bytes);
  final lines = const LineSplitter().convert(content);
  if (lines.isEmpty || lines.length > 2001)
    throw 'Un en-tête et 2 000 lignes maximum sont acceptés.';
  // Refuser les colonnes personnelles et les formules avant tout envoi.
  if (!RegExp(
    r'^("reference"|reference),("amount"|amount),("currency"|currency)$',
  ).hasMatch(lines.first)) {
    throw 'Utilisez l’en-tête reference,amount,currency';
  }
  const reference =
      r'(?:[Mm][Pp]-[0-9A-Fa-f]{32}|[0-9A-Fa-f]{8}-(?:[0-9A-Fa-f]{4}-){3}[0-9A-Fa-f]{12})?';
  final record = RegExp(
    '^("$reference"|$reference),'
    r'("[1-9][0-9]{0,8}"|[1-9][0-9]{0,8}),("XOF"|XOF)$',
  );
  for (var i = 1; i < lines.length; i++) {
    if (!record.hasMatch(lines[i]))
      throw 'Ligne ${i + 1} invalide. Vérifiez la référence, le montant entier et la devise XOF.';
  }
  return content;
}

// Ne jamais exporter de cellule arbitraire interprétable comme formule.
String differencesCsv(List items) {
  final lines = ['ligne,reference,ecart,minprof_xof,releve_xof'];
  for (final row in items) {
    final ref = row['reference'];
    final values = [row['line'], row['expected'], row['received']];
    if (ref is! String ||
        (ref.isNotEmpty && !RegExp(r'^MP-[A-F0-9]{32}$').hasMatch(ref)) ||
        !_issues.containsKey(row['issue']) ||
        values.any((v) => v != null && (v is! int || v < 0)))
      throw const FormatException();
    lines.add(
      [
        values[0] ?? '',
        ref,
        _issues[row['issue']],
        values[1] ?? '',
        values[2] ?? '',
      ].join(','),
    );
  }
  return '\uFEFF${lines.join('\r\n')}\r\n';
}

class ReconciliationPanel extends StatefulWidget {
  const ReconciliationPanel({
    super.key,
    required this.api,
    required this.start,
    required this.end,
    required this.fixture,
    this.pick = _pick,
    this.download = _download,
  });
  final Api api;
  final String start, end;
  final bool fixture;
  final Future<PlatformFile?> Function() pick;
  final Future<void> Function(String, String) download;
  @override
  State<ReconciliationPanel> createState() => _ReconciliationPanelState();
}

class _ReconciliationPanelState extends State<ReconciliationPanel> {
  late final String session;
  Data? report;
  String? csv, error;
  bool busy = false;
  int page = 0;
  String? filter;
  final scroll = ScrollController();
  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void checkSession() {
    if (!mounted || session != widget.api.sessionId) throw SessionExpired();
  }

  Future<void> run(Future<void> Function() fn) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      checkSession();
      await fn();
      checkSession();
    } on SessionExpired {
      if (mounted && ModalRoute.of(context)?.isCurrent == true)
        Navigator.pop(context, true);
    } on FormatException {
      error = 'Fichier ou réponse illisible. Vérifiez le format UTF-8.';
    } catch (e) {
      error = e is String
          ? e
          : 'Opération impossible. Vérifiez votre connexion et réessayez.';
    } finally {
      if (mounted) {
        setState(() => busy = false);
        if (error != null && scroll.hasClients) scroll.jumpTo(0);
      }
    }
  }

  Future<void> pick() async {
    final file = await widget.pick();
    if (file == null) return;
    csv = null;
    csv = await readStatement(file);
  }

  Future<void> compare() async {
    final result =
        await widget.api.call('admin/reconciliation', {
              'start': widget.start,
              'end': widget.end,
              'csv': csv,
            })
            as Data;
    if (result['start'] != widget.start ||
        result['end'] != widget.end ||
        widget.fixture ||
        result['fixture'] != false ||
        result['currency'] != 'XOF')
      throw const FormatException();
    differencesCsv(result['items']);
    checkSession();
    report = result;
    csv = null;
    page = 0;
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  String countText(int n, String singular, String plural) =>
      '$n ${n == 1 ? singular : plural}';
  String date(String value) => value.split('-').reversed.join('/');
  String moneyOrDash(dynamic value) => value == null ? '—' : money(value);

  Widget item(Data row) => panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bold(_issues[row['issue']]!, 16),
        if (row['line'] != null) txt("Ligne ${row['line']}", 14, muted),
        if (row['reference'] != '') SelectableText(row['reference']),
        gap,
        txt("MINPROF · ${moneyOrDash(row['expected'])}"),
        txt("Relevé · ${moneyOrDash(row['received'])}"),
      ],
    ),
    padding: 14,
    color: paper,
  );

  @override
  Widget build(BuildContext context) {
    final data = report;
    final all = data?['items'] as List? ?? [];
    final counts = <String, int>{};
    for (final row in all) {
      counts.update(row['issue'], (n) => n + 1, ifAbsent: () => 1);
    }
    final items = filter == null
        ? all
        : all.where((r) => r['issue'] == filter).toList();
    return SafeArea(
      child: FractionallySizedBox(
        heightFactor: 0.92,
        child: ListView(
          controller: scroll,
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              children: [
                Expanded(child: bold('Rapprochement Jèko', 21)),
                IconButton(
                  tooltip: 'Fermer',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            gap,
            bold('Du ${date(widget.start)} au ${date(widget.end)}', 16, green),
            txt(
              'Confirmations serveur à Abidjan · XOF. Les filtres du détail des séances ne sont pas appliqués.',
              14,
              muted,
            ),
            space,
            if (error != null) ...[
              Semantics(
                liveRegion: true,
                child: txt(error!, 15, Theme.of(context).colorScheme.error),
              ),
              space,
            ],
            if (busy) const LinearProgressIndicator(),
            if (data == null) ...[
              bold('Relevé des paiements réussis'),
              gap,
              txt(
                'Préparez un fichier CSV UTF-8 limité à cette période. Utilisez uniquement les trois colonnes suivantes, séparées par des virgules.',
                14,
              ),
              gap,
              const SelectableText('reference,amount,currency'),
              gap,
              txt(
                'Référence MINPROF (UUID ou MP-), montant entier en francs CFA, devise XOF. Maximum 2 000 lignes et 256 000 octets.',
                14,
                muted,
              ),
              space,
              button(
                csv == null ? 'Choisir le fichier CSV' : 'Changer le fichier',
                busy ? null : () => run(pick),
                secondary: true,
                icon: Icons.upload_file,
              ),
              space,
              if (csv != null) ...[
                bold(
                  "${countText(const LineSplitter().convert(csv!).length - 1, 'ligne', 'lignes')} à analyser",
                  16,
                  green,
                ),
                gap,
                txt(
                  'Le relevé sera transmis au serveur pour comparaison, sans conservation ni modification des paiements.',
                  14,
                ),
                gap,
                button('Analyser le relevé', busy ? null : () => run(compare)),
              ],
            ] else ...[
              bold(
                items.isEmpty
                    ? 'Aucun écart détecté'
                    : "${countText(items.length, 'écart', 'écarts')} à vérifier",
                20,
                green,
              ),
              gap,
              txt(
                "${countText(data['rows'], 'ligne importée', 'lignes importées')} · ${countText(data['verified'], 'paiement vérifié', 'paiements vérifiés')} dans MINPROF · ${countText(data['matched'], 'correspondance', 'correspondances')}",
                15,
              ),
              space,
              if (counts.length > 1) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final key in [null, ...counts.keys])
                      ChoiceChip(
                        selected: filter == key,
                        label: Text(
                          key == null
                              ? 'Tous (${all.length})'
                              : '${_issues[key]} (${counts[key]})',
                        ),
                        onSelected: busy
                            ? null
                            : (selected) {
                                setState(() {
                                  filter = selected ? key : null;
                                  page = 0;
                                });
                              },
                      ),
                  ],
                ),
                gap,
              ],
              if (items.isNotEmpty) ...[
                button(
                  filter == null
                      ? 'Exporter les écarts'
                      : 'Exporter les écarts filtrés',
                  busy
                      ? null
                      : () => run(
                          () => widget.download(
                            'ecarts-jeko-${widget.start}-${widget.end}-${filter ?? 'tous'}.csv',
                            differencesCsv(items),
                          ),
                        ),
                  icon: Icons.download,
                ),
                gap,
              ],
              button(
                'Nouveau relevé',
                busy
                    ? null
                    : () => setState(() {
                        report = null;
                        filter = null;
                        error = null;
                      }),
                secondary: true,
              ),
              space,
              for (final row in items.skip(page * 10).take(10)) ...[
                item(row),
                gap,
              ],
              if (items.length > 10)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final step in [-1, 1])
                      button(
                        step == -1 ? 'Précédent' : 'Suivant',
                        busy ||
                                page + step < 0 ||
                                (page + step) * 10 >= items.length
                            ? null
                            : () {
                                setState(() => page += step);
                                scroll.jumpTo(0);
                              },
                        secondary: true,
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

const _categories = {
  'due': 'Reste à régler',
  'declared': 'Déclaré par la famille',
  'confirmed': 'Reçu selon l’enseignant',
  'jeko': 'Confirmé par Jèko',
  'pending': 'Jèko en cours',
  'disputed': 'En litige ou suspendu',
  'review': 'À rapprocher',
};

String periodSummaryCsv(Data data) {
  if (data['fixture'] != false || data['currency'] != 'XOF')
    throw const FormatException();
  final lines = ['debut,fin,categorie,seances,montant_brut_xof'];
  final totals = data['totals'] as Data;
  for (final date in [data['start'], data['end']]) {
    if (date is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date))
      throw const FormatException();
  }
  for (final entry in _categories.entries) {
    final row = totals[entry.key];
    final count = row?['count'], amount = row?['amount'];
    if (count is! int || count < 0 || amount is! int || amount < 0)
      throw const FormatException();
    lines.add(
      [data['start'], data['end'], entry.value, count, amount].join(','),
    );
  }
  return '\uFEFF${lines.join('\r\n')}\r\n';
}

class FinanceSummary extends StatelessWidget {
  const FinanceSummary({super.key, required this.data});
  final Data data;

  @override
  Widget build(BuildContext context) {
    if (data['fixture'] != false || data['currency'] != 'XOF')
      return const SizedBox.shrink();
    final totals = data['totals'] as Data;
    int sum(Iterable<String> keys) => keys.fold<int>(
      0,
      (value, key) => value + (totals[key]['amount'] as int),
    );
    final gross = sum(_categories.keys);
    final review = sum(['disputed', 'review']);
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          txt('Volume brut de la période · tous statuts', 14, green),
          bold(money(gross), 26),
          gap,
          txt('Litiges et rapprochements · ${money(review)}'),
          if (gross > 0) ...[
            gap,
            LinearProgressIndicator(
              value: review / gross,
              semanticsLabel: 'Part du brut en litige ou à rapprocher',
              minHeight: 8,
              color: const Color(0xffab5200),
              backgroundColor: Colors.white,
            ),
          ],
          gap,
          button(
            'Exporter la synthèse CSV',
            () async {
              try {
                final content = periodSummaryCsv(data);
                await _download(
                  'seances-${data['start']}-${data['end']}.csv',
                  content,
                );
              } catch (_) {
                if (context.mounted)
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Export impossible. Actualisez la synthèse et réessayez.',
                      ),
                    ),
                  );
              }
            },
            icon: Icons.download,
            secondary: true,
          ),
        ],
      ),
      color: mint,
      padding: 16,
    );
  }
}
