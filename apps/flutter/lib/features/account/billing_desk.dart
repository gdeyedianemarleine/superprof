import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../network.dart';
import 'fne_desk.dart';
import '../../ui.dart';

Future<void> _save(String name, Uint8List bytes) async {
  await FilePicker.platform.saveFile(fileName: name, bytes: bytes);
}

class BillingDesk extends StatefulWidget {
  const BillingDesk({
    super.key,
    required this.api,
    required this.admin,
    this.save = _save,
  });
  final Api api;
  final bool admin;
  final Future<void> Function(String name, Uint8List bytes) save;
  @override
  State<BillingDesk> createState() => _BillingState();
}

class _BillingState extends State<BillingDesk> {
  static const kinds = {'all': 'Tout', 'receipt': 'Reçus', 'credit': 'Avoirs'};
  static const months = [
    'Janvier',
    'Février',
    'Mars',
    'Avril',
    'Mai',
    'Juin',
    'Juillet',
    'Août',
    'Septembre',
    'Octobre',
    'Novembre',
    'Décembre',
  ];
  final now = DateTime.now().toUtc();
  late DateTime period = DateTime.utc(now.year, now.month);
  late final String session = widget.api.sessionId;
  String kind = 'all';
  int page = 1;
  bool busy = false;
  Data? report;
  String? error;
  String get month => '${period.year}-${two(period.month)}';
  String route([String? export, String? number]) => Uri(
    path: widget.admin ? 'admin/billing' : 'me/billing',
    queryParameters: {
      'month': month,
      'kind': kind,
      if (export == null) 'page': '$page',
      if (export != null) 'export': export,
      if (number != null) 'number': number,
    },
  ).toString();

  @override
  void initState() {
    super.initState();
    load();
  }

  void verify() {
    if (widget.api.sessionId != session) throw SessionExpired();
  }

  Future<void> load({int target = 1}) async {
    if (busy) return;
    setState(() {
      busy = true;
      report = null;
      error = null;
      page = target;
    });
    try {
      verify();
      final Data result = await widget.api.call(route());
      if (!mounted) return;
      verify();
      report = result;
    } on SessionExpired {
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      error = 'Impossible de charger les justificatifs.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> download([String? number]) async {
    if (busy) return;
    final format = number == null ? 'csv' : 'pdf';
    final accept = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(
          number == null
              ? 'Exporter la sélection ?'
              : 'Enregistrer le justificatif ?',
        ),
        content: Text(
          '${number ?? "Toutes les pages du filtre de $month"}. Le fichier restera sur cet appareil après déconnexion. Conservez-le dans un espace privé.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Télécharger le ${format.toUpperCase()}'),
          ),
        ],
      ),
    );
    if (!mounted || accept != true) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      verify();
      final Data data = await widget.api.call(route(format, number));
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      verify();
      final Uint8List bytes;
      if (number != null) {
        if (!RegExp(r'^[RA]-[a-fA-F0-9]{24}$').hasMatch(number))
          throw const FormatException();
        bytes = base64Decode(data['data']);
        if (bytes.length < 5 || ascii.decode(bytes.take(5).toList()) != '%PDF-')
          throw const FormatException();
      } else {
        final String csv = data['csv'];
        if (csv.isEmpty) throw const FormatException();
        bytes = utf8.encode('\uFEFF$csv');
      }
      await widget.save('minprof-${number ?? "$month-$kind"}.$format', bytes);
    } on SessionExpired {
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Export indisponible. Actualisez la liste et réessayez.',
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void shift(int count) {
    period = DateTime.utc(period.year, period.month + count);
    load();
  }

  Future<void> openFne(Data row) async {
    if (busy) return;
    if (widget.api.sessionId != session) {
      Navigator.pop(context, true);
      return;
    }
    final expired = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => FneDesk(
          api: widget.api,
          admin: widget.admin,
          month: month,
          document: row,
          session: session,
        ),
      ),
    );
    if (mounted && (expired == true || widget.api.sessionId != session))
      Navigator.pop(context, true);
  }

  Widget piece(Data row) {
    final credit = row['kind'] == 'credit';
    final d = DateTime.parse(row['created']).toUtc();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 14,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                badge(credit ? 'Avoir' : 'Reçu', bg: credit ? warm : mint),
                bold('${money(row["amount"])} CFA', 19),
              ],
            ),
            gap,
            txt(
              row['source'] == 'subscription'
                  ? 'Abonnement'
                  : 'Cours à domicile',
            ),
            txt(
              '${two(d.day)}/${two(d.month)}/${d.year} · ${two(d.hour)} h ${two(d.minute)} GMT · ${row["method"].toString().toUpperCase()}',
              14,
              muted,
            ),
            gap,
            SelectableText(row['number']),
            if (credit) ...[
              gap,
              txt('Reçu d’origine', 13, muted),
              SelectableText(row['original']),
            ],
            TextButton.icon(
              onPressed: busy ? null : () => download(row['number']),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('Enregistrer en PDF'),
            ),
            OutlinedButton.icon(
              onPressed: busy ? null : () => openFne(row),
              icon: const Icon(Icons.verified_outlined),
              label: Text(credit ? 'Avoir normalisé' : 'Facture normalisée'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = report;
    final totals = data?['totals'];
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 970),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            bold(
              widget.admin ? 'Registre des justificatifs' : 'Mes justificatifs',
              22,
            ),
            gap,
            txt(
              'Encaissements vérifiés et remboursements confirmés. Ces documents ne remplacent pas une facture normalisée.',
              14,
              muted,
            ),
            space,
            Row(
              children: [
                IconButton(
                  tooltip: 'Mois précédent',
                  onPressed: busy || month == '2000-01'
                      ? null
                      : () => shift(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Center(
                    child: bold(
                      '${months[period.month - 1]} ${period.year}',
                      17,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Mois suivant',
                  onPressed:
                      busy ||
                          !DateTime.utc(
                            period.year,
                            period.month + 1,
                          ).isBefore(now)
                      ? null
                      : () => shift(1),
                  icon: const Icon(Icons.chevron_right),
                ),
                IconButton(
                  tooltip: 'Actualiser',
                  onPressed: busy ? null : () => load(target: page),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            Wrap(
              spacing: 6,
              children: [
                for (final entry in kinds.entries)
                  ChoiceChip(
                    label: Text(entry.value),
                    selected: kind == entry.key,
                    onSelected: busy
                        ? null
                        : (_) {
                            kind = entry.key;
                            load();
                          },
                  ),
              ],
            ),
            space,
            if (busy) const LinearProgressIndicator(),
            if (error != null) ...[
              txt(error!),
              OutlinedButton(
                onPressed: () => load(target: page),
                child: const Text('Réessayer'),
              ),
            ],
            if (data != null) ...[
              panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    txt(
                      'Solde de la sélection · ${totals["count"]} document(s)',
                      14,
                      green,
                    ),
                    bold('${money(totals["net"])} CFA', 24, green),
                    gap,
                    txt('Encaissé · ${money(totals["receipts"])} CFA'),
                    txt('Remboursé · ${money(totals["credits"])} CFA'),
                    if (totals['count'] > 5000)
                      txt(
                        'Au-delà de 5 000 documents, affinez le filtre pour exporter.',
                      ),
                    if (totals['count'] > 0 && totals['count'] <= 5000)
                      TextButton.icon(
                        onPressed: busy ? null : () => download(),
                        icon: const Icon(Icons.download_outlined),
                        label: const Text('Exporter en CSV'),
                      ),
                  ],
                ),
                color: mint,
              ),
              space,
              if (data['items'].isEmpty)
                txt('Aucun justificatif pour cette sélection.'),
              LayoutBuilder(
                builder: (_, box) {
                  final width = box.maxWidth > 700
                      ? (box.maxWidth - 12) / 2
                      : box.maxWidth;
                  return Wrap(
                    spacing: 12,
                    children: [
                      for (final row in data['items'])
                        SizedBox(width: width, child: piece(row)),
                    ],
                  );
                },
              ),
              if (page > 1 || data['more'] == true)
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (page > 1)
                      TextButton(
                        onPressed: busy ? null : () => load(target: page - 1),
                        child: const Text('Précédent'),
                      ),
                    txt('Page $page'),
                    if (data['more'] == true)
                      TextButton(
                        onPressed: busy ? null : () => load(target: page + 1),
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
}
