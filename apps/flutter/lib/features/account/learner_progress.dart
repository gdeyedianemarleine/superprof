import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

class LearnerProgress extends StatefulWidget {
  const LearnerProgress({super.key, required this.api, this.section = 'list'});
  final Api api;
  final String section;

  @override
  State<LearnerProgress> createState() => _Progress();
}

class _Progress extends State<LearnerProgress> with WidgetsBindingObserver {
  static const route = 'me/learner-progress';
  static const autonomy = {
    'seul': 'En autonomie',
    'avec_indice': 'Avec un indice',
    'a_reprendre': 'À reprendre',
    'non_observe': 'Non observée',
  };
  late final String session;
  late bool monthly;
  int page = 1, generation = 0;
  Data? data;
  String? error, lesson, month;
  bool busy = false, suspended = false;

  @override
  void initState() {
    super.initState();
    monthly = widget.section == 'monthly';
    session = widget.api.sessionId;
    WidgetsBinding.instance.addObserver(this);
    load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && suspended) {
      suspended = false;
      load();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      setState(() {
        generation++;
        data = null;
        error = null;
        suspended = true;
        busy = false;
      });
    }
  }

  Future<void> load() async {
    if (busy || suspended) return;
    final request = ++generation;
    setState(() {
      data = null;
      error = null;
      busy = true;
    });
    try {
      if (session != widget.api.sessionId) throw SessionExpired();
      final filter = month == null ? '' : '?month=$month';
      final Data result = await widget.api.call(
        lesson == null ? '$route?page=$page' : '$route/$lesson$filter',
      );
      if (!mounted || generation != request) return;
      if (session != widget.api.sessionId) throw SessionExpired();
      data = result;
      if (lesson == null) {
        page = result['page'];
      } else {
        month = result['month'];
      }
    } catch (e) {
      if (!mounted || generation != request) return;
      if (e is SessionExpired || session != widget.api.sessionId) {
        Navigator.pop(context, true);
        return;
      }
      error = e is String ? e : 'Suivi indisponible pour le moment.';
    } finally {
      if (mounted && generation == request) setState(() => busy = false);
    }
  }

  String title(Data item) {
    final String ref = item['learner_ref'];
    return '${item["nickname"]} · ${item["grade"]} · ${ref.substring(0, 6).toUpperCase()}';
  }

  void choose(String? id) {
    lesson = id;
    month = null;
    load();
  }

  List<Widget> pupils(Data listing) => [
    txt(
      switch (widget.section) {
        'monthly' => 'Choisissez un élève pour consulter son rapport mensuel.',
        'diagnostics' =>
          'Choisissez un élève pour revoir ses acquis et les points à travailler.',
        _ =>
          'Ces élèves ont une séance acceptée ou terminée avec vous. Les six caractères distinguent les homonymes.',
      },
      14,
      muted,
    ),
    space,
    if ((listing['items'] as List).isEmpty)
      panel(txt('Aucun élève attribué pour le moment.')),
    for (final Data item in listing['items']) ...[
      panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            bold(title(item), 17),
            gap,
            txt('${item["subject"]} · ${item["state"]}', 14, muted),
            txt('Séance du ${dateStr(item["start"])}', 14, muted),
            space,
            button(
              monthly ? 'Rapport mensuel' : 'Voir le suivi',
              () => choose(item['lesson']),
              secondary: true,
            ),
          ],
        ),
      ),
      gap,
    ],
    if (listing['pages'] > 1)
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left),
            tooltip: 'Page précédente',
            onPressed: page <= 1
                ? null
                : () {
                    page--;
                    load();
                  },
          ),
          Flexible(child: txt('$page / ${listing["pages"]}')),
          IconButton(
            icon: const Icon(Icons.chevron_right),
            tooltip: 'Page suivante',
            onPressed: page >= listing['pages']
                ? null
                : () {
                    page++;
                    load();
                  },
          ),
        ],
      ),
  ];

  String number(num value) => value.toStringAsFixed(2).replaceAll('.', ',');

  Widget summary(Data subject) {
    final num? delta = subject['change'];
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          bold(subject['title'], 18, green),
          gap,
          txt('Séances validées · ${subject["sessions"]}'),
          txt('Durée prévue cumulée · ${subject["minutes"]} min'),
          space,
          if (subject['average'] == null)
            txt('Aucune note enregistrée ce mois-ci.', 14, muted)
          else ...[
            bold('Moyenne · ${number(subject["average"])} / 20', 18),
            gap,
            txt('Évaluations du mois · ${subject["scores"]}', 14, muted),
            if (delta != null)
              txt(
                'Écart entre la première et la dernière note · ${delta > 0 ? "+" : ""}${number(delta)} sur 20',
                14,
                muted,
              ),
          ],
          space,
          bold('Suite proposée'),
          txt(
            (subject['observations'].first['nextStep'] as String).isEmpty
                ? 'Aucune suite renseignée.'
                : subject['observations'].first['nextStep'],
          ),
        ],
      ),
    );
  }

  Widget observation(Data row) => panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bold(dateStr(row['start']), 16, green),
        gap,
        txt('Autonomie · ${autonomy[row["autonomy"]]}'),
        if (row['followup'] != null)
          txt('Retour du parent · ${autonomy[row["followup"]]}', 14, muted),
        for (final key in const {
          'strengths': 'Acquis',
          'difficulties': 'Points à travailler',
          'nextStep': 'Suite proposée',
        }.entries)
          if (row[key.key] != '') ...[
            space,
            bold(key.value),
            txt(row[key.key], 15, muted),
          ],
      ],
    ),
  );

  List<Widget> detail(Data report) => [
    panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          bold(title(report['learner']), 18, green),
          if (report['objective'] != '') ...[
            gap,
            txt(
              'Objectif du devis du ${dateStr(report["learner"]["start"])}',
              14,
              muted,
            ),
            txt(report['objective']),
          ],
        ],
      ),
      color: mint,
    ),
    space,
    DropdownButtonFormField<String>(
      initialValue: month,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Mois des séances',
        border: OutlineInputBorder(),
      ),
      items: [
        for (final String value in report['months'])
          DropdownMenuItem(
            value: value,
            child: Text(value.split('-').reversed.join('/')),
          ),
      ],
      onChanged: (value) {
        if (value != null && value != month) {
          month = value;
          load();
        }
      },
    ),
    space,
    Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        for (final tab in const {
          false: 'Diagnostic',
          true: 'Rapport mensuel',
        }.entries)
          ChoiceChip(
            label: Text(tab.value),
            selected: monthly == tab.key,
            selectedColor: mint,
            onSelected: (_) {
              if (monthly != tab.key) {
                monthly = tab.key;
                load();
              }
            },
          ),
      ],
    ),
    space,
    if ((report['subjects'] as List).isEmpty)
      txt('Aucun bilan validé pour ce mois.'),
    if (monthly && (report['subjects'] as List).isNotEmpty) ...[
      txt(
        'Les moyennes par matière utilisent uniquement vos notes, ramenées sur 20 avec le même poids.',
        14,
        muted,
      ),
      gap,
    ],
    for (final Data subject in report['subjects']) ...[
      if (monthly)
        summary(subject)
      else ...[
        bold(subject['title'], 19),
        for (final Data row in subject['observations']) ...[
          gap,
          observation(row),
        ],
      ],
      space,
    ],
  ];

  @override
  Widget build(BuildContext context) {
    final report = session == widget.api.sessionId ? data : null;
    return RefreshIndicator(
      onRefresh: load,
      child: SingleChildScrollView(
        key: ValueKey('${lesson ?? "list"}-$page'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    if (lesson != null)
                      IconButton(
                        onPressed: busy ? null : () => choose(null),
                        tooltip: 'Retour aux élèves',
                        icon: const Icon(Icons.arrow_back),
                      ),
                    Expanded(
                      child: bold(
                        lesson == null ? 'Mes élèves' : 'Suivi individuel',
                        22,
                      ),
                    ),
                    IconButton(
                      onPressed: busy ? null : load,
                      tooltip: 'Actualiser',
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
                gap,
                if (busy) const LinearProgressIndicator(),
                if (error != null) ...[
                  txt(error!),
                  space,
                  button('Réessayer', load),
                ],
                if (report != null)
                  ...(lesson == null ? pupils(report) : detail(report)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
