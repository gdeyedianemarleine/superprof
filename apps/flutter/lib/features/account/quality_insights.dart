import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

class QualityInsights extends StatefulWidget {
  const QualityInsights({
    super.key,
    required this.api,
    this.initialTab = 'reviews',
  });
  final Api api;
  final String initialTab;
  @override
  State<QualityInsights> createState() => _QualityInsightsState();
}

class _QualityInsightsState extends State<QualityInsights> {
  late final String session;
  late bool reviews;
  int months = 6;
  bool busy = false;
  String? error;
  Data? report;
  String get topic => reviews ? 'reviews' : 'reports';

  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
    reviews = widget.initialTab == 'reviews';
    load(months);
  }

  Future<void> load(int n) async {
    if (busy) return;
    setState(() {
      months = n;
      busy = true;
      error = null;
      report = null;
    });
    try {
      if (session != widget.api.sessionId) throw SessionExpired();
      final Data response = await widget.api.call(
        'admin/quality-insights?months=$n',
      );
      if (!mounted) return;
      if (session != widget.api.sessionId) throw SessionExpired();
      report = response;
    } on SessionExpired {
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      error = e is String ? e : 'Impossible de lire ces statistiques.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String month(Data row) {
    final parts = row['month'].toString().split('-');
    return '${parts.last}/${parts.first}';
  }

  int total(Data row) =>
      (row[topic] as Data).values.cast<int>().fold(0, (x, y) => x + y);
  int? rate(Data row) {
    final Data? series = row[topic];
    if (series == null || total(row) == 0) return null;
    return (100 * series[reviews ? 'high' : 'independent'] / total(row))
        .round();
  }

  Widget summary(List<Data> rows) {
    final first = rows.first;
    final current = rate(first);
    final prior = rate(rows[1]);
    final delta = current == null || prior == null ? null : current - prior;
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          bold('Dernier mois clos · ${month(first)}', 15, green),
          gap,
          if (current == null)
            txt('Effectif insuffisant ou données absentes.')
          else ...[
            bold('$current %', 29, green),
            txt(
              reviews
                  ? 'des avis attribuent 4 ou 5 étoiles.'
                  : 'des bilans indiquent une activité réalisée seul.',
            ),
            gap,
            txt(
              delta == null
                  ? 'Comparaison avec le mois précédent indisponible.'
                  : delta == 0
                  ? 'Part stable par rapport au mois précédent.'
                  : '${delta > 0 ? "Hausse" : "Baisse"} de ${delta.abs()} point${delta.abs() == 1 ? "" : "s"} par rapport au mois précédent.',
              14,
              muted,
            ),
          ],
        ],
      ),
      color: mint,
    );
  }

  Widget tile(Data row) {
    final score = rate(row);
    final Data? data = row[topic];
    final fields = reviews
        ? const {'high': '4 ou 5 étoiles', 'other': '1 à 3 étoiles'}
        : const {
            'independent': 'Seul',
            'guided': 'Avec un indice',
            'retry': 'À reprendre',
            'unknown': 'Non observé',
          };
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          bold(month(row), 16),
          gap,
          if (score == null || data == null)
            txt('Non publié', 14, muted)
          else ...[
            txt(
              '${total(row)} ${reviews ? "avis" : "bilans"} · $score % ${reviews ? "à 4 ou 5 étoiles" : "en autonomie"}',
            ),
            gap,
            LinearProgressIndicator(
              value: score / 100,
              minHeight: 7,
              borderRadius: BorderRadius.circular(8),
              color: green,
              backgroundColor: mint,
            ),
            gap,
            for (final entry in fields.entries)
              Row(
                children: [
                  Expanded(child: txt(entry.value, 14, muted)),
                  bold('${data[entry.key]}', 14),
                ],
              ),
          ],
        ],
      ),
      padding: 16,
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = List<Data>.from(report?['items'] ?? []);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(child: bold('Tendances pédagogiques', 21)),
                IconButton(
                  tooltip: 'Actualiser',
                  onPressed: busy ? null : () => load(months),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              children: [
                for (final view in [true, false])
                  ChoiceChip(
                    label: Text(view ? 'Avis vérifiés' : 'Bilans de cours'),
                    selected: view == reviews,
                    onSelected: (_) => setState(() => reviews = view),
                  ),
              ],
            ),
            gap,
            Wrap(
              spacing: 8,
              children: [
                for (final n in [3, 6, 12])
                  ChoiceChip(
                    label: Text('$n mois'),
                    selected: n == months,
                    onSelected: busy ? null : (_) => load(n),
                  ),
              ],
            ),
            space,
            if (busy)
              const LinearProgressIndicator()
            else if (error != null) ...[
              txt(error!),
              gap,
              button('Réessayer', () => load(months)),
            ] else if (rows.length >= 2) ...[
              summary(rows),
              space,
              txt(
                reviews
                    ? 'Les notes visibles sont regroupées par mois de clôture de la séance. Les avis masqués sont exclus. Les notes ne représentent que les familles ayant répondu.'
                    : 'La part d’autonomie inclut tous les bilans structurés, y compris ceux sans observation. Les activités diffèrent. Ces résultats ne mesurent pas la progression individuelle.',
                14,
                muted,
              ),
              gap,
              txt(
                "Une série est masquée si une catégorie non vide regroupe moins de ${report!['minimum']} familles ou répétiteurs. Aucun commentaire ni texte du bilan n’est analysé.",
                14,
                muted,
              ),
              space,
              LayoutBuilder(
                builder: (context, box) => Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final row in rows)
                      SizedBox(
                        width: box.maxWidth > 650
                            ? (box.maxWidth - 12) / 2
                            : box.maxWidth,
                        child: tile(row),
                      ),
                  ],
                ),
              ),
            ] else
              txt('Aucune période disponible.'),
          ],
        ),
      ),
    );
  }
}
