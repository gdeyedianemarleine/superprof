import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../network.dart';
import '../../ui.dart';

Future<void> _save(String name, Uint8List data) async {
  await FilePicker.platform.saveFile(fileName: name, bytes: data);
}

const _kinds = {
  'expense': 'Dépense ponctuelle',
  'charge': 'Charge',
  'tax': 'Taxe versée',
};
const _reasons = {
  'mistake': 'Erreur de saisie',
  'duplicate': 'Doublon',
  'corrected': 'Correction',
};

class CostLedger extends StatefulWidget {
  const CostLedger({super.key, required this.api, this.save = _save});
  final Api api;
  final Future<void> Function(String name, Uint8List data) save;

  @override
  State<CostLedger> createState() => _LedgerState();
}

class _LedgerState extends State<CostLedger> {
  static const path = 'admin/cost-ledger';
  late final String session = widget.api.sessionId;
  DateTime period = DateTime.now().toUtc();
  Data? report;
  bool busy = false;
  String? error;
  String get month => '${period.year}-${two(period.month)}';

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({int page = 1, Data? change, bool export = false}) async {
    if (busy) return;
    setState(() {
      error = null;
      busy = true;
      report = null;
    });
    try {
      if (session != widget.api.sessionId) throw SessionExpired();
      final route = change != null
          ? path
          : '$path?month=$month&${export ? "export=csv" : "page=$page"}';
      final Data response = await widget.api.call(route, change);
      if (!mounted) return;
      if (session != widget.api.sessionId) throw SessionExpired();
      if (export) {
        if (ModalRoute.of(context)?.isCurrent == true) {
          await widget.save(
            'minprof-journal-$month.csv',
            utf8.encode('\uFEFF${response["csv"]}'),
          );
        }
      } else {
        if (response['currency'] != 'XOF' || response['month'] != month)
          throw const FormatException();
        report = response;
      }
    } catch (e) {
      if (!mounted) return;
      if (e is SessionExpired || session != widget.api.sessionId) {
        Navigator.pop(context, true);
        return;
      }
      error = e is String
          ? e
          : 'Journal indisponible. Vérifiez les écritures avant de réessayer.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
    if (mounted && export && error == null && session == widget.api.sessionId)
      await load(page: page);
  }

  void shift(int n) {
    period = DateTime.utc(period.year, period.month + n);
    load();
  }

  Future<void> edit(Data data, {required bool forecast}) async {
    final payload = await showDialog<Data>(
      context: context,
      builder: (_) => _CostForm(month: month, forecast: forecast, data: data),
    );
    if (!mounted || payload == null) return;
    await load(change: payload);
  }

  Future<void> cancel(Data row) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Annuler cette écriture ?'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            bold('${row["reference"]} · ${money(row["amount"])} CFA'),
            gap,
            const Text(
              'La ligne reste au journal et sa référence reste réservée. Sélectionnez le motif pour confirmer.',
            ),
            space,
            for (final reason in _reasons.entries)
              OutlinedButton(
                onPressed: () => Navigator.pop(ctx, reason.key),
                child: Text(reason.value),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Retour'),
          ),
        ],
      ),
    );
    if (!mounted || reason == null) return;
    await load(
      change: {
        'action': 'void',
        'month': month,
        'id': row['id'],
        'version': row['version'],
        'reason': reason,
      },
    );
  }

  Future<void> download(int page) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Exporter le journal ?'),
        content: Text(
          'Toutes les pages de $month, y compris les annulations, seront exportées. Ce fichier privé restera sur votre appareil.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Télécharger le CSV'),
          ),
        ],
      ),
    );
    if (mounted && yes == true) await load(export: true, page: page);
  }

  String amount(dynamic n) => n == null ? 'Non renseigné' : '${money(n)} CFA';

  Widget metric(String title, dynamic value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [txt(title, 13, muted), bold(amount(value))],
  );

  Widget summary(Data d) {
    final int? net = d['net'];
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          bold('Résultat de gestion', 18, green),
          bold(
            net == null ? 'Période à venir' : amount(net),
            25,
            net != null && net < 0 ? Colors.brown : ink,
          ),
          gap,
          Wrap(
            spacing: 20,
            runSpacing: 10,
            children: [
              metric('Commissions confirmées', d['earned']),
              metric('Dépenses retenues', d['spent']),
            ],
          ),
          const Divider(height: 22),
          for (final category in _kinds.entries)
            txt('${category.value} · ${amount(d["totals"][category.key])}', 14),
          gap,
          txt(
            'Commissions de séances moins dépenses inscrites. Hors abonnements et fonds des tiers. Indicateur interne, sans valeur de déclaration fiscale.',
            13,
            muted,
          ),
        ],
      ),
      color: mint,
      padding: 16,
    );
  }

  Widget projection(Data d, bool editable) => panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        bold('Prévision mensuelle', 18),
        gap,
        Wrap(
          spacing: 20,
          runSpacing: 10,
          children: [
            metric('Objectif de commissions', d['target']),
            metric('Dépenses prévues', d['planned']),
          ],
        ),
        space,
        if (d['projected'] != null)
          bold('Résultat prévu · ${amount(d["projected"])}', 17, green)
        else
          txt(
            'Renseignez l’objectif dans Budgets et le total des dépenses prévues pour calculer le résultat.',
            14,
            muted,
          ),
        if (editable) ...[
          gap,
          button(
            'Prévoir les dépenses',
            () => edit(d, forecast: true),
            secondary: true,
            icon: Icons.edit_calendar_outlined,
          ),
        ],
      ],
    ),
    padding: 16,
  );

  Widget entry(Data row) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          badge(_kinds[row['kind']]!),
          gap,
          bold(amount(row['amount']), 18),
          txt(
            '${row["day"].split("-").reversed.join("/")} · ${row["reference"]}',
            14,
            muted,
          ),
          if (row['voided'] == null)
            TextButton(
              onPressed: () => cancel(row),
              child: const Text('Annuler l’écriture'),
            )
          else ...[
            gap,
            bold('Annulée · ${_reasons[row["reason"]]}', 14, Colors.brown),
            txt('${dateStr(row["voided"])} GMT', 13, muted),
          ],
        ],
      ),
      padding: 16,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final d = report;
    final compare = d == null ? 0 : month.compareTo(d['today'].substring(0, 7));
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 960),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(child: bold('Journal de gestion', 20)),
                IconButton(
                  tooltip: 'Actualiser',
                  icon: const Icon(Icons.refresh),
                  onPressed: busy ? null : () => load(),
                ),
              ],
            ),
            Row(
              children: [
                IconButton(
                  tooltip: 'Mois précédent',
                  icon: const Icon(Icons.chevron_left),
                  onPressed: busy || month == '2000-01'
                      ? null
                      : () => shift(-1),
                ),
                Expanded(
                  child: Center(
                    child: bold('${two(period.month)}/${period.year}'),
                  ),
                ),
                IconButton(
                  tooltip: 'Mois suivant',
                  icon: const Icon(Icons.chevron_right),
                  onPressed: busy || month == '2099-12' ? null : () => shift(1),
                ),
              ],
            ),
            gap,
            if (busy) const LinearProgressIndicator(),
            if (error != null) ...[
              txt(error!),
              TextButton(
                onPressed: () => load(),
                child: const Text('Recharger le registre'),
              ),
            ],
            if (d != null) ...[
              summary(d),
              space,
              projection(d, compare >= 0),
              space,
              bold('Écritures · ${d["totals"]["count"]}', 18),
              gap,
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  if (compare <= 0)
                    button(
                      'Ajouter une dépense',
                      () => edit(d, forecast: false),
                      icon: Icons.add,
                    ),
                  if (d['totals']['count'] > 0)
                    button(
                      'Exporter le CSV',
                      () => download(d['page']),
                      secondary: true,
                    ),
                ],
              ),
              space,
              if (d['items'].isEmpty)
                txt('Aucune écriture pour ce mois.', 14, muted),
              for (final row in d['items']) entry(row),
              Wrap(
                spacing: 10,
                children: [
                  if (d['page'] > 1)
                    TextButton(
                      onPressed: () => load(page: d['page'] - 1),
                      child: const Text('Précédent'),
                    ),
                  if (d['more'])
                    TextButton(
                      onPressed: () => load(page: d['page'] + 1),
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

class _CostForm extends StatefulWidget {
  const _CostForm({
    required this.month,
    required this.forecast,
    required this.data,
  });
  final String month;
  final bool forecast;
  final Data data;
  @override
  State<_CostForm> createState() => _Form();
}

class _Form extends State<_CostForm> {
  final ref = TextEditingController();
  late final amount = TextEditingController(
    text: widget.forecast && widget.data['planned'] != null
        ? widget.data['planned'].toString()
        : '',
  );
  late final first = DateTime.parse('${widget.month}-01');
  late final end = DateTime(first.year, first.month + 1, 0);
  late final today = DateTime.parse(widget.data['today']);
  late final last = today.isBefore(end) ? today : end;
  late DateTime selected = last;
  String kind = 'expense';
  String? error;

  @override
  void dispose() {
    ref.dispose();
    amount.dispose();
    super.dispose();
  }

  void submit() {
    final value = int.tryParse(amount.text);
    final code = ref.text.trim().toUpperCase();
    if (value == null ||
        value < (widget.forecast ? 0 : 1) ||
        value > 999999999999) {
      setState(() => error = 'Vérifiez le montant en francs CFA.');
      return;
    }
    if (!widget.forecast &&
        !RegExp(r'^[A-Z][A-Z0-9./_-]{2,39}$').hasMatch(code)) {
      setState(
        () => error =
            'Utilisez un code de 3 à 40 caractères commençant par une lettre.',
      );
      return;
    }
    Navigator.pop(context, <String, dynamic>{
      'month': widget.month,
      'amount': value,
      if (widget.forecast) ...{
        'action': 'project',
        'version': widget.data['version'],
      } else ...{
        'action': 'add',
        'reference': code,
        'day': selected.toIso8601String().substring(0, 10),
        'kind': kind,
      },
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.forecast ? 'Dépenses prévues' : 'Nouvelle dépense'),
    content: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.forecast)
          txt(
            'Total du mois ${widget.month}, charges et taxes incluses.',
            14,
            muted,
          )
        else ...[
          Wrap(
            spacing: 4,
            children: [
              for (final opt in _kinds.entries)
                ChoiceChip(
                  label: Text(opt.value),
                  selected: kind == opt.key,
                  onSelected: (_) => setState(() => kind = opt.key),
                ),
            ],
          ),
          TextButton.icon(
            onPressed: () async {
              final date = await showDatePicker(
                context: context,
                firstDate: first,
                lastDate: last,
                initialDate: selected,
              );
              if (mounted && date != null) setState(() => selected = date);
            },
            icon: const Icon(Icons.calendar_today_outlined),
            label: Text(
              '${two(selected.day)}/${two(selected.month)}/${selected.year}',
            ),
          ),
          TextField(
            controller: ref,
            maxLength: 40,
            decoration: const InputDecoration(
              labelText: 'Référence interne unique',
            ),
          ),
          txt(
            'Code de pièce uniquement. Aucune donnée personnelle.',
            13,
            muted,
          ),
        ],
        gap,
        TextField(
          controller: amount,
          maxLength: 12,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(labelText: 'Montant en F CFA'),
        ),
        if (error != null) txt(error!, 13, Colors.brown),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Fermer'),
      ),
      FilledButton(onPressed: submit, child: const Text('Enregistrer')),
    ],
  );
}
