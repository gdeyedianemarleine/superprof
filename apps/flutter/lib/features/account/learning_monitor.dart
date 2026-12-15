import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

/// Statistiques pédagogiques mensuelles sans consultation nominative.
class LearningMonitor extends StatefulWidget {
  const LearningMonitor({
    super.key,
    required this.api,
    this.section = 'records',
  });
  final Api api;
  final String section;

  @override
  State<LearningMonitor> createState() => _Monitor();
}

class _Monitor extends State<LearningMonitor> {
  static const labels = {
    'records': 'Dossiers',
    'diagnostics': 'Diagnostics',
    'progress': 'Progressions',
  };
  static const names = [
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
  late final String session;
  late String section;
  String? month, error;
  Data? result;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
    section = labels.containsKey(widget.section) ? widget.section : 'records';
    load();
  }

  String monthLabel(String code) {
    final date = DateTime.parse('$code-01');
    return '${names[date.month - 1]} ${date.year}';
  }

  Future<void> load([String? chosen]) async {
    if (busy) return;
    setState(() {
      month = chosen ?? month;
      busy = true;
      error = null;
      result = null;
    });
    try {
      if (session != widget.api.sessionId) throw SessionExpired();
      final query = month == null ? '' : '?month=$month';
      final Data data = await widget.api.call('admin/learning-monitor$query');
      if (!mounted) return;
      if (session != widget.api.sessionId) throw SessionExpired();
      result = data;
      month = data['month'];
    } catch (e) {
      if (!mounted) return;
      if (e is SessionExpired || session != widget.api.sessionId) {
        Navigator.of(context).pop(true);
        return;
      }
      error = e is String ? e : 'Bilan indisponible pour le moment.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget records(Data counts) => LayoutBuilder(
    builder: (_, constraints) {
      final width = constraints.maxWidth;
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final entry in const {
            'learners': 'Élèves suivis',
            'families': 'Familles',
            'reports': 'Bilans validés',
          }.entries)
            SizedBox(
              width: width >= 640 ? (width - 24) / 3 : width,
              child: panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    txt(entry.value, 15, muted),
                    gap,
                    bold('${counts[entry.key]}', 26, green),
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );

  Widget bars(Data counts, int total) {
    final categories = section == 'diagnostics'
        ? const {
            'independent': 'Réussite en autonomie',
            'guided': 'Réussite avec un indice',
            'retry': 'À reprendre',
            'unobserved': 'Autonomie non observée',
          }
        : const {
            'higher': 'Autonomie en hausse',
            'stable': 'Autonomie stable',
            'lower': 'Autonomie en baisse',
            'unpaired': 'Sans comparaison possible',
          };
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          bold('$total bilans validés', 18),
          for (final category in categories.entries) ...[
            space,
            txt(category.value),
            gap,
            LinearProgressIndicator(
              minHeight: 10,
              borderRadius: BorderRadius.circular(8),
              color: green,
              backgroundColor: paper,
              value: counts[category.key] / total,
              semanticsLabel: category.value,
            ),
            gap,
            txt(
              '${counts[category.key]} sur $total · ${(100 * counts[category.key] / total).round()} %',
              14,
              muted,
            ),
          ],
        ],
      ),
    );
  }

  Widget body(Data data) {
    final Data? counts = data[section];
    if (section == 'progress' && data['progressReady'] == false) {
      return panel(
        txt(
          'Le bilan des progressions sera disponible le 8 du mois suivant, après les sept jours de suivi.',
        ),
        color: mint,
      );
    }
    if (counts == null) {
      return panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.lock_outline, color: green),
            gap,
            bold('Résultats non publiés'),
            gap,
            txt(
              'Les données sont absentes ou concernent trop peu de familles. Il faut au moins ${data["minimum"]} familles par catégorie renseignée pour afficher une répartition.',
            ),
          ],
        ),
        color: mint,
      );
    }
    if (section == 'records') return records(counts);
    return bars(counts, data['records']['reports']);
  }

  @override
  Widget build(BuildContext context) {
    final data = session == widget.api.sessionId ? result : null;
    return RefreshIndicator(
      onRefresh: load,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 920),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: bold('Suivi pédagogique', 22)),
                    IconButton(
                      tooltip: 'Actualiser',
                      onPressed: busy ? null : load,
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
                txt(
                  'Séances terminées avec bilan validé · Heure d’Abidjan',
                  14,
                  muted,
                ),
                space,
                if (busy) const LinearProgressIndicator(),
                if (error != null) ...[
                  txt(error!),
                  space,
                  button('Réessayer', load),
                  if (month != null)
                    TextButton(
                      onPressed: () {
                        month = null;
                        load();
                      },
                      child: const Text('Dernier mois terminé'),
                    ),
                ],
                if (data != null) ...[
                  DropdownButtonFormField<String>(
                    key: ValueKey(month),
                    initialValue: month,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Mois du bilan',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final String code in data['months'])
                        DropdownMenuItem(
                          value: code,
                          child: Text(monthLabel(code)),
                        ),
                    ],
                    onChanged: (code) {
                      if (code != null && code != month) load(code);
                    },
                  ),
                  space,
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final entry in labels.entries)
                        ChoiceChip(
                          label: Text(entry.value),
                          selected: section == entry.key,
                          selectedColor: mint,
                          onSelected: (_) =>
                              setState(() => section = entry.key),
                        ),
                    ],
                  ),
                  space,
                  txt(switch (section) {
                    'diagnostics' =>
                      'Le répétiteur indique le degré d’autonomie observé pendant chaque séance.',
                    'progress' =>
                      'Le retour facultatif du parent, au moins sept jours après le bilan, est comparé à l’observation du répétiteur. Seuls les retours reçus avant le 8 du mois suivant sont retenus.',
                    _ =>
                      'Chaque élève et chaque famille sont comptés une seule fois dans le mois, quel que soit le nombre de cours.',
                  }),
                  space,
                  body(data),
                  if (section == 'progress' && data['progress'] != null) ...[
                    space,
                    txt(
                      'Une observation absente ou un exercice sans retour ne permet pas de conclure à une baisse. Ces résultats décrivent les exercices, sans prédire les notes scolaires.',
                      14,
                      muted,
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
