import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

const _sections = {
  'activity': 'Activité',
  'requests': 'Demandes',
  'forecast': 'Prévision',
};
const _counters = {
  'pending': 'En attente',
  'confirmed': 'Confirmées ou en cours',
  'finished': 'Terminées',
  'cancelled': 'Annulées',
  'declined': 'Refusées ou expirées',
  'review': 'En revue',
  'other': 'Autres',
};

String _week(String day) => day.split('-').reversed.join('/');

class DemandReport extends StatefulWidget {
  const DemandReport({super.key, required this.api, this.section = 'activity'});
  final Api api;
  final String section;
  @override
  State<DemandReport> createState() => _DemandReportState();
}

class _DemandReportState extends State<DemandReport> {
  late final String session;
  late String section;
  int weeks = 4;
  String subject = '';
  bool busy = false;
  String? problem;
  Data? report;
  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
    section = widget.section;
    load();
  }

  Future<void> load({bool export = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      problem = null;
      if (!export) report = null;
    });
    try {
      if (session != widget.api.sessionId) throw SessionExpired();
      final route = Uri(
        path: 'admin/demand-report',
        queryParameters: {
          'weeks': '$weeks',
          if (subject.isNotEmpty) 'subject': subject,
          if (export) 'export': 'csv',
        },
      );
      final Data data = await widget.api.call(route.toString());
      if (!mounted) return;
      if (session != widget.api.sessionId) throw SessionExpired();
      report = data;
      if (export && ModalRoute.of(context)?.isCurrent == true) {
        await FilePicker.platform.saveFile(
          fileName: 'minprof-demandes-${data["items"].last["week"]}.csv',
          bytes: utf8.encode('\uFEFF${data["csv"]}'),
        );
      }
    } catch (e) {
      report = null;
      if (!mounted) return;
      if (e is SessionExpired || session != widget.api.sessionId) {
        Navigator.of(context).pop(true);
        return;
      }
      problem = e is String ? e : 'Rapport indisponible. Réessayez.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget counters(Data d) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final entry in _counters.entries)
        if (d[entry.key] > 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: [
                Expanded(child: txt(entry.value, 14)),
                gap,
                bold('${d[entry.key]}'),
              ],
            ),
          ),
    ],
  );

  Widget projection(Data data) {
    final prediction = data['prediction'];
    final week = _week(data['items'].last['week']);
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          bold('Semaine du $week'),
          gap,
          if (prediction == null)
            txt('Historique insuffisant pour une estimation.')
          else ...[
            bold('${prediction["estimate"]} demandes estimées', 20, green),
            txt(
              'Volumes hebdomadaires observés de ${prediction["low"]} à ${prediction["high"]}.',
            ),
          ],
          space,
          txt(
            'Moyenne arrondie des $weeks semaines complètes, hors semaine en cours. Il faut au moins 20 demandes, 5 familles et une demande chaque semaine.',
            14,
            muted,
          ),
          gap,
          txt(
            'Cette projection ne corrige ni les vacances scolaires ni les changements de tendance. Les extrêmes historiques ne garantissent aucune fourchette future.',
            14,
            muted,
          ),
        ],
      ),
      color: prediction == null ? warm : mint,
    );
  }

  List<Widget> content(Data data) {
    final rows = data['items'] as List;
    final current = rows.last;
    return [
      DropdownButtonFormField<String>(
        initialValue: subject,
        isExpanded: true,
        decoration: const InputDecoration(
          labelText: 'Matière',
          border: OutlineInputBorder(),
        ),
        items: [
          const DropdownMenuItem(value: '', child: Text('Toutes les matières')),
          for (final value in data['subjects'])
            DropdownMenuItem(
              value: value as String,
              child: Text(value, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: busy
            ? null
            : (x) {
                subject = x ?? '';
                load();
              },
      ),
      space,
      Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          for (final entry in _sections.entries)
            ChoiceChip(
              label: Text(entry.value),
              selected: section == entry.key,
              onSelected: (_) => setState(() => section = entry.key),
            ),
        ],
      ),
      space,
      txt(
        'Demandes datées à leur création, états au ${dateStr(data["asOf"])} GMT. Semaines du lundi au dimanche, heure d’Abidjan.',
        14,
        muted,
      ),
      space,
      if (section == 'forecast')
        projection(data)
      else ...[
        panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              bold('Semaine en cours · ${current["total"]}', 18, green),
              counters(current),
            ],
          ),
          color: mint,
        ),
        space,
        if (section == 'activity')
          panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                bold(
                  '${data["totals"]["total"]} demandes sur $weeks semaines complètes',
                  18,
                ),
                counters(data['totals']),
              ],
            ),
          )
        else ...[
          bold('Semaines complètes'),
          for (final item in rows.reversed.skip(1)) ...[
            gap,
            panel(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  bold('Du ${_week(item["week"])} · ${item["total"]}'),
                  counters(item),
                ],
              ),
              padding: 14,
            ),
          ],
        ],
      ],
      space,
      button(
        'Exporter les semaines en CSV',
        busy ? null : () => load(export: true),
        secondary: true,
        icon: Icons.download_outlined,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.api.sessionId == session ? report : null;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 840),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(child: bold('Demandes de réservation', 22)),
                IconButton(
                  tooltip: 'Actualiser',
                  onPressed: busy ? null : load,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            Wrap(
              spacing: 6,
              children: [
                for (final n in const [4, 8, 12])
                  ChoiceChip(
                    label: Text('$n semaines'),
                    selected: n == weeks,
                    onSelected: busy
                        ? null
                        : (_) {
                            weeks = n;
                            load();
                          },
                  ),
              ],
            ),
            space,
            if (busy) const LinearProgressIndicator(),
            if (problem != null) ...[
              txt(problem!),
              button('Réessayer', () {
                subject = '';
                load();
              }),
            ],
            if (data != null) ...content(data),
          ],
        ),
      ),
    );
  }
}
