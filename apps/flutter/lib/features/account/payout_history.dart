import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../network.dart';
import '../../ui.dart';

Future<void> _save(String name, Uint8List bytes) async {
  await FilePicker.platform.saveFile(fileName: name, bytes: bytes);
}

class PayoutHistory extends StatefulWidget {
  const PayoutHistory({
    super.key,
    required this.api,
    required this.admin,
    this.save = _save,
  });

  final Api api;
  final bool admin;
  final Future<void> Function(String name, Uint8List bytes) save;

  @override
  State<PayoutHistory> createState() => _PayoutHistoryState();
}

class _PayoutHistoryState extends State<PayoutHistory> {
  static const periods = {
    'day': 'Jour',
    'week': 'Semaine',
    'month': 'Mois',
    'year': 'Année',
  };
  late final String session = widget.api.sessionId;
  DateTime day = DateTime.now().toUtc();
  String period = 'month';
  bool busy = false;
  int page = 1;
  Data? report;
  String? error;

  String get iso => day.toIso8601String().substring(0, 10);
  String route({String? export, String? number}) => Uri(
    path: widget.admin ? 'admin/payout-history' : 'me/payout-history',
    queryParameters: {
      'date': iso,
      'period': period,
      if (export == null) 'page': '$page' else 'export': export,
      if (number != null) 'number': number,
    },
  ).toString();

  @override
  void initState() {
    super.initState();
    load();
  }

  void verify() {
    if (session != widget.api.sessionId) throw SessionExpired();
  }

  Future<void> load({int target = 1}) async {
    if (busy) return;
    setState(() {
      report = null;
      error = null;
      page = target;
      busy = true;
    });
    try {
      verify();
      final Data result = await widget.api.call(route());
      if (!mounted) return;
      verify();
      if (result['currency'] != 'XOF') throw const FormatException();
      report = result;
    } on SessionExpired {
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      error = 'Impossible de charger les reversements.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  DateTime move(int step) => switch (period) {
    'day' => day.add(Duration(days: step)),
    'week' => day.add(Duration(days: 7 * step)),
    'month' => DateTime.utc(day.year, day.month + step),
    _ => DateTime.utc(day.year + step),
  };

  Future<void> selectDay() async {
    final result = await showDatePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2099, 12, 31),
      initialDate: DateTime(day.year, day.month, day.day),
      helpText: 'Choisir une date de la période',
      confirmText: 'Choisir',
      cancelText: 'Annuler',
    );
    if (!mounted || result == null) return;
    day = DateTime.utc(result.year, result.month, result.day);
    load();
  }

  Future<void> download([String? number]) async {
    if (busy) return;
    final format = number == null ? 'csv' : 'pdf';
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(
          number == null
              ? 'Exporter la période ?'
              : 'Enregistrer le justificatif ?',
        ),
        content: Text(
          '${number == null ? "Toutes les pages de la période seront exportées." : "Ce justificatif est non fiscal."} Le fichier restera sur cet appareil après déconnexion. Conservez-le dans un espace privé.',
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
    if (!mounted || accepted != true) return;
    setState(() => busy = true);
    try {
      verify();
      final Data data = await widget.api.call(
        route(export: format, number: number),
      );
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      verify();
      final Uint8List bytes;
      if (number == null) {
        final String csv = data['csv'];
        if (csv.isEmpty) throw const FormatException();
        bytes = utf8.encode('\uFEFF$csv');
      } else {
        if (!RegExp(r'^V-[A-F0-9]{32}$').hasMatch(number))
          throw const FormatException();
        bytes = base64Decode(data['data']);
        if (ascii.decode(bytes.take(5).toList()) != '%PDF-')
          throw const FormatException();
      }
      await widget.save(
        'minprof-${number ?? "reversements-$period-$iso"}.$format',
        bytes,
      );
    } on SessionExpired {
      if (mounted) {
        report = null;
        Navigator.pop(context, true);
      }
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Export indisponible. Actualisez ou réduisez la période.',
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String date(String iso) => iso.split('-').reversed.join('/');
  String moment(String iso) {
    final d = DateTime.parse(iso).toUtc();
    return '${two(d.day)}/${two(d.month)}/${d.year} à ${two(d.hour)} h ${two(d.minute)}';
  }

  Widget nav(int step) {
    final next = move(step);
    return IconButton(
      tooltip: step < 0 ? 'Période précédente' : 'Période suivante',
      icon: Icon(step < 0 ? Icons.chevron_left : Icons.chevron_right),
      onPressed: busy || next.year < 2000 || next.year > 2099
          ? null
          : () {
              day = next;
              load();
            },
    );
  }

  Widget metrics(Data totals) => panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        txt(
          widget.admin ? 'Net reversé aux répétiteurs' : 'Net reversé',
          14,
          green,
        ),
        bold('${money(totals["paid"])} CFA', 26, green),
        gap,
        Wrap(
          spacing: 24,
          runSpacing: 8,
          children: [
            for (final item in const {
              'gross': 'Brut réparti',
              'commission': 'Commissions',
            }.entries)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  txt(item.value, 13, muted),
                  bold('${money(totals[item.key])} CFA'),
                ],
              ),
          ],
        ),
        gap,
        txt('Reversements confirmés · ${totals["count"]}', 13, muted),
      ],
    ),
    color: mint,
    padding: 16,
  );

  Widget movement(Data item) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          bold('${money(item["paid"])} CFA nets', 19, green),
          txt('Enregistré le ${moment(item["created"])}', 14),
          txt('Séance du ${moment(item["lesson"])}', 14, muted),
          gap,
          txt('Brut réparti · ${money(item["gross"])} CFA', 14),
          txt('Commission · ${money(item["commission"])} CFA', 14),
          txt(
            item['travel'] == null
                ? 'Transport non ventilé'
                : 'Transport inclus dans le net · ${money(item["travel"])} CFA',
            14,
          ),
          gap,
          SelectableText(
            item['number'],
            style: const TextStyle(fontSize: 13, color: muted),
          ),
          TextButton.icon(
            onPressed: busy ? null : () => download(item['number']),
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: const Text('Justificatif PDF'),
          ),
        ],
      ),
      padding: 16,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final data = report;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 840),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(
                  child: bold(
                    widget.admin
                        ? 'Reversements confirmés'
                        : 'Mes reversements',
                    20,
                  ),
                ),
                IconButton(
                  tooltip: 'Actualiser',
                  icon: const Icon(Icons.refresh),
                  onPressed: busy ? null : () => load(),
                ),
              ],
            ),
            txt(
              'Par date d’enregistrement à Abidjan. Seuls les versements rapprochés de paiements Jèko sont comptabilisés.',
              14,
              muted,
            ),
            gap,
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final p in periods.entries)
                  ChoiceChip(
                    label: Text(p.value),
                    selected: period == p.key,
                    onSelected: busy
                        ? null
                        : (v) {
                            if (!v) return;
                            period = p.key;
                            load();
                          },
                  ),
              ],
            ),
            Row(
              children: [
                nav(-1),
                Expanded(
                  child: TextButton.icon(
                    icon: const Icon(Icons.calendar_month_outlined),
                    label: Text(date(iso)),
                    onPressed: busy ? null : selectDay,
                  ),
                ),
                nav(1),
              ],
            ),
            if (busy) const LinearProgressIndicator(),
            if (error != null) ...[
              txt(error!),
              TextButton(
                onPressed: () => load(),
                child: const Text('Réessayer'),
              ),
            ],
            if (data != null) ...[
              bold(
                data['start'] == data['end']
                    ? date(data['start'])
                    : 'Du ${date(data["start"])} au ${date(data["end"])}',
                15,
              ),
              gap,
              metrics(data['totals']),
              space,
              if (data['totals']['count'] == 0)
                txt(
                  'Aucun reversement enregistré sur cette période.',
                  14,
                  muted,
                )
              else ...[
                OutlinedButton.icon(
                  onPressed: busy ? null : () => download(),
                  icon: const Icon(Icons.download_outlined),
                  label: const Text('Exporter la période en CSV'),
                ),
                for (final item in data['items']) movement(item),
                if (page > 1 || data['more']) ...[
                  space,
                  Wrap(
                    spacing: 12,
                    children: [
                      if (page > 1)
                        TextButton(
                          onPressed: busy ? null : () => load(target: page - 1),
                          child: const Text('Précédent'),
                        ),
                      if (data['more'])
                        TextButton(
                          onPressed: busy ? null : () => load(target: page + 1),
                          child: const Text('Suivant'),
                        ),
                    ],
                  ),
                ],
              ],
            ],
          ],
        ),
      ),
    );
  }
}
