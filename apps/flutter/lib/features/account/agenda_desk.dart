import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../network.dart';
import '../../ui.dart';

enum AgendaView {
  month('Mois'),
  upcoming('À venir'),
  history('Historique');

  const AgendaView(this.label);
  final String label;
}

const _months = [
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
String _clock(DateTime date) => '${two(date.hour)} h ${two(date.minute)}';
String _date(DateTime date) =>
    '${two(date.day)} ${_months[date.month - 1].toLowerCase()} ${date.year}';

class _Lesson {
  _Lesson(Data row, bool parent)
    : id = row['id'],
      start = DateTime.parse(row['start']).toUtc(),
      minutes = row['price']['duration'],
      subject = row['subject'],
      state = row['state'],
      learner = row[parent ? 'child' : 'learner_ref'],
      name = row['nickname'] ?? 'Élève';
  final String id, subject, state, name;
  final String? learner;
  final DateTime start;
  final int minutes;
  bool exportable(DateTime now) =>
      start.isAfter(now) &&
      ['Confirmée', 'En route', 'Sur place'].contains(state);
}

List<_Lesson> _parse(List rows, bool parent) => [
  for (final row in rows)
    if (row['blocked'] != true) _Lesson(row, parent),
]..sort((a, b) => a.start.compareTo(b.start));

/// One-time local export. Do not embed details, server IDs or free text.
Uint8List _calendar(Iterable<_Lesson> events, DateTime now, int reminder) {
  String stamp(DateTime t) =>
      "${t.toUtc().toIso8601String().split('.').first.replaceAll(RegExp('[-:]'), '')}Z";
  final lines = [
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//MINPROF//Agenda//FR',
    'CALSCALE:GREGORIAN',
    for (final event in events) ...[
      'BEGIN:VEVENT',
      'UID:${key()}@minprof.invalid',
      'CLASS:PRIVATE',
      'DTSTAMP:${stamp(now)}',
      'DTSTART:${stamp(event.start)}',
      'DTEND:${stamp(event.start.add(Duration(minutes: event.minutes)))}',
      'SUMMARY:Cours',
      if (reminder > 0) ...[
        'BEGIN:VALARM',
        'ACTION:DISPLAY',
        'DESCRIPTION:Cours',
        'TRIGGER:-PT${reminder}M',
        'END:VALARM',
      ],
      'END:VEVENT',
    ],
    'END:VCALENDAR',
    '',
  ];
  return utf8.encode(lines.join('\r\n'));
}

class AgendaDesk extends StatefulWidget {
  const AgendaDesk({
    super.key,
    required this.api,
    required this.parent,
    this.view = AgendaView.month,
    this.save,
  });
  final Api api;
  final bool parent;
  final AgendaView view;
  final Future<void> Function(Uint8List bytes)? save;
  @override
  State<AgendaDesk> createState() => _AgendaState();
}

class _AgendaState extends State<AgendaDesk> with WidgetsBindingObserver {
  DateTime now = DateTime.now().toUtc();
  late DateTime month = DateTime.utc(now.year, now.month);
  late AgendaView view = widget.view;
  List<_Lesson> lessons = [];
  int? day;
  String? learner, subject, status, error;
  DateTime? updated;
  bool busy = false;
  Timer? timer;
  final scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    load();
    timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (ModalRoute.of(context)?.isCurrent == true &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed)
        load();
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        ModalRoute.of(context)?.isCurrent == true)
      load();
  }

  Future<bool> load() async {
    if (busy) return false;
    final session = widget.api.sessionId;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final rows = await widget.api.call('bookings');
      if (!mounted || widget.api.sessionId != session) return false;
      lessons = _parse(rows, widget.parent);
      now = DateTime.now().toUtc();
      updated = now;
      return true;
    } on SessionExpired {
      if (mounted && ModalRoute.of(context)?.isCurrent == true)
        Navigator.pop(context, true);
      return false;
    } catch (_) {
      lessons = [];
      updated = null;
      error = 'Agenda indisponible. Actualisez pour réessayer.';
      return false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> export(List<_Lesson> rows) async {
    final selected = rows.where((e) => e.exportable(now)).toList();
    final session = widget.api.sessionId;
    final minutes = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Exporter le calendrier privé'),
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: txt(
              '${selected.length} cours confirmés à venir. Le fichier ICS contient uniquement les horaires et le libellé « Cours ». Importez-le dans un agenda privé. Après un report, remplacez les anciens événements. Les rappels dépendent de votre application de calendrier.',
            ),
          ),
          for (final m in [0, 15, 30, 60])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, m),
              child: bold(
                m == 0 ? 'Sans rappel' : 'Rappel $m min avant',
                15,
                green,
              ),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler'),
          ),
        ],
      ),
    );
    if (!mounted || minutes == null || session != widget.api.sessionId) return;
    if (!await load() ||
        !mounted ||
        session != widget.api.sessionId ||
        ModalRoute.of(context)?.isCurrent != true)
      return;
    final fresh = {for (final e in lessons) e.id: e};
    if (selected.any((e) {
      final current = fresh[e.id];
      return current == null ||
          !current.exportable(now) ||
          current.start != e.start ||
          current.minutes != e.minutes;
    })) {
      setState(
        () => error =
            'Les horaires ont changé. Vérifiez les séances avant un nouvel export.',
      );
      return;
    }
    setState(() => busy = true);
    try {
      final bytes = _calendar(selected, now, minutes);
      if (widget.save != null) {
        await widget.save!(bytes);
      } else {
        await FilePicker.platform.saveFile(
          fileName: 'minprof-agenda.ics',
          bytes: bytes,
        );
      }
    } catch (_) {
      error = 'Impossible d’enregistrer le calendrier.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget filter(
    String title,
    String? value,
    Map<String, String> choices,
    ValueChanged<String?> change,
  ) {
    return PopupMenuButton<String>(
      tooltip: title,
      onSelected: (v) => setState(() {
        change(v.isEmpty ? null : v);
        day = null;
      }),
      itemBuilder: (_) => [
        PopupMenuItem(value: '', child: Text(title)),
        for (final e in choices.entries)
          CheckedPopupMenuItem(
            value: e.key,
            checked: value == e.key,
            child: Text(e.value),
          ),
      ],
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Center(
          widthFactor: 1,
          child: badge(
            value == null ? title : choices[value] ?? 'Réinitialiser',
            icon: Icons.expand_more,
            bg: value == null ? Colors.white : mint,
          ),
        ),
      ),
    );
  }

  Widget calendar(List<_Lesson> entries) {
    final offset = month.weekday - 1;
    final counts = <int, int>{};
    for (final row in entries)
      counts.update(row.start.day, (n) => n + 1, ifAbsent: () => 1);
    final last = DateTime.utc(month.year, month.month + 1, 0).day;
    void shift(int delta) => setState(() {
      month = DateTime.utc(month.year, month.month + delta);
      day = null;
    });
    final large = MediaQuery.textScalerOf(context).scale(16) > 21;
    final title = '${_months[month.month - 1]} ${month.year}';
    return panel(
      Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Mois précédent',
                onPressed: () => shift(-1),
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(child: Center(child: bold(title, 17))),
              IconButton(
                tooltip: 'Mois suivant',
                onPressed: () => shift(1),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          if (!large) ...[
            Row(
              children: [
                for (final letter in ['L', 'M', 'M', 'J', 'V', 'S', 'D'])
                  Expanded(child: Center(child: txt(letter, 13, muted))),
              ],
            ),
            for (int start = 1 - offset; start <= last; start += 7)
              Row(
                children: [
                  for (int d = start; d < start + 7; d++)
                    Expanded(
                      child: d < 1 || d > last
                          ? const SizedBox.shrink()
                          : Semantics(
                              button: true,
                              selected: day == d,
                              label: '$d $title, ${counts[d] ?? 0} séances',
                              excludeSemantics: true,
                              child: Material(
                                color: day == d
                                    ? green
                                    : DateUtils.isSameDay(
                                        now,
                                        DateTime.utc(
                                          month.year,
                                          month.month,
                                          d,
                                        ),
                                      )
                                    ? mint
                                    : Colors.white,
                                borderRadius: BorderRadius.circular(12),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: () =>
                                      setState(() => day = day == d ? null : d),
                                  child: SizedBox(
                                    height: 48,
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        FittedBox(
                                          child: bold(
                                            '$d',
                                            14,
                                            day == d ? Colors.white : ink,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Container(
                                          height: 5,
                                          width: 5,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: counts.containsKey(d)
                                                ? (day == d ? warm : green)
                                                : Colors.transparent,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                    ),
                ],
              ),
          ] else
            Wrap(
              children: [
                for (final d in counts.keys)
                  ChoiceChip(
                    label: Text('$d · ${counts[d]} cours'),
                    selected: day == d,
                    onSelected: (v) => setState(() => day = v ? d : null),
                  ),
              ],
            ),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              TextButton(
                onPressed: () => setState(() {
                  month = DateTime.utc(now.year, now.month);
                  day = now.day;
                }),
                child: const Text('Aujourd’hui'),
              ),
              if (day != null)
                TextButton(
                  onPressed: () => setState(() => day = null),
                  child: const Text('Tout le mois'),
                ),
            ],
          ),
        ],
      ),
      padding: 10,
    );
  }

  @override
  Widget build(BuildContext context) {
    final filtered = lessons.where(
      (e) =>
          (learner == null || e.learner == learner) &&
          (subject == null || e.subject == subject) &&
          (status == null || status == e.state),
    );
    final entries = filtered
        .where(
          (e) => switch (view) {
            AgendaView.month => DateUtils.isSameMonth(e.start, month),
            AgendaView.upcoming => e.exportable(now),
            AgendaView.history => !e.start.isAfter(now),
          },
        )
        .toList();
    final rows = view == AgendaView.history
        ? entries.reversed.toList()
        : entries
              .where(
                (e) =>
                    view != AgendaView.month ||
                    day == null ||
                    e.start.day == day,
              )
              .toList();
    final minutes = rows
        .where((e) => e.state == 'Terminée')
        .fold(0, (time, e) => time + e.minutes);
    final tools = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          children: [
            for (final option in AgendaView.values)
              ChoiceChip(
                label: Text(option.label),
                selected: view == option,
                onSelected: (_) => setState(() {
                  view = option;
                  day = null;
                  status = null;
                }),
              ),
          ],
        ),
        Wrap(
          spacing: 6,
          children: [
            filter('Tous les élèves', learner, {
              for (final e in lessons)
                if (e.learner != null) e.learner!: e.name,
            }, (v) => learner = v),
            filter('Matières', subject, {
              for (final e in lessons) e.subject: e.subject,
            }, (v) => subject = v),
            if (view != AgendaView.upcoming)
              filter('Statuts', status, {
                for (final e in lessons) e.state: e.state,
              }, (v) => status = v),
          ],
        ),
        if (view == AgendaView.month) calendar(entries),
      ],
    );
    final heading = panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          bold(
            '${rows.length} séance${rows.length == 1 ? "" : "s"}',
            22,
            Colors.white,
          ),
          if (minutes > 0)
            txt(
              '${minutes ~/ 60} h ${two(minutes % 60)} · durée réservée des séances terminées',
              14,
              mint,
            ),
          if (rows.any((e) => e.exportable(now))) ...[
            gap,
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: mint,
                foregroundColor: green,
              ),
              onPressed: busy ? null : () => export(rows),
              icon: const Icon(Icons.event_available),
              label: const Text('Exporter en ICS'),
            ),
          ],
        ],
      ),
      color: green,
      edge: green,
      padding: 16,
    );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1120),
        child: LayoutBuilder(
          builder: (ctx, c) {
            final wide =
                c.maxWidth >= 900 &&
                MediaQuery.textScalerOf(context).scale(16) <= 20;
            return CustomScrollView(
              controller: scroll,
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.all(16),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: txt(
                                'Heure d’Abidjan${updated == null ? "" : " · Actualisé à ${_clock(updated!)}"}',
                                14,
                                muted,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Actualiser',
                              onPressed: busy ? null : load,
                              icon: const Icon(Icons.refresh),
                            ),
                          ],
                        ),
                        if (busy) const LinearProgressIndicator(),
                        if (error != null)
                          Semantics(liveRegion: true, child: txt(error!)),
                        if (updated != null && !wide) ...[tools, space],
                      ],
                    ),
                  ),
                ),
                if (updated != null)
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    sliver: SliverCrossAxisGroup(
                      slivers: [
                        if (wide)
                          SliverCrossAxisExpanded(
                            flex: 4,
                            sliver: SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.only(right: 20),
                                child: tools,
                              ),
                            ),
                          ),
                        SliverCrossAxisExpanded(
                          flex: 6,
                          sliver: SliverList.builder(
                            itemCount: rows.length + 1,
                            itemBuilder: (_, i) {
                              if (i == 0)
                                return Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    heading,
                                    space,
                                    if (rows.isEmpty)
                                      txt(
                                        lessons.isEmpty
                                            ? 'Votre agenda apparaîtra après la première réservation.'
                                            : 'Aucune séance pour cette sélection.',
                                        15,
                                        muted,
                                      ),
                                  ],
                                );
                              final row = rows[i - 1];
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: panel(
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 6,
                                        children: [
                                          badge(row.state),
                                          txt(_date(row.start), 14, muted),
                                        ],
                                      ),
                                      gap,
                                      bold(row.subject, 18),
                                      txt(
                                        '${_clock(row.start)} · ${row.minutes} min',
                                        15,
                                        green,
                                      ),
                                      txt(row.name, 14, muted),
                                    ],
                                  ),
                                  padding: 16,
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
