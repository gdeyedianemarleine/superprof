import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../network.dart';
import '../../ui.dart';

/// National series only. Never merge these observations with household data.
class EducationView extends StatefulWidget {
  const EducationView({super.key, required this.snapshot});
  final Data snapshot;
  @override
  State<EducationView> createState() => _EducationViewState();
}

String _decimal(num n) => n.toStringAsFixed(1).replaceFirst('.', ',');
String _percent(num n) => '${_decimal(n)} %';

class _EducationViewState extends State<EducationView> {
  String? selection;

  Widget tile(Data metric, bool selected) {
    final value = metric['value'];
    final amount = value is num ? _percent(value) : 'Indisponible';
    return Semantics(
      selected: selected,
      button: true,
      hint: 'Afficher l’historique de cet indicateur',
      child: Material(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: selected ? green : line,
            width: selected ? 1.6 : 1,
          ),
        ),
        color: selected ? const Color(0xffe5f7f0) : Colors.white,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => setState(() => selection = metric['code']),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: bold(metric['label'], 15)),
                    gap,
                    Icon(
                      selected
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                      size: 20,
                      color: selected ? green : muted,
                    ),
                  ],
                ),
                gap,
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    bold(amount, 25, selected ? green : ink),
                    if (metric['year'] != null)
                      badge(
                        '${metric['year']}',
                        bg: selected ? Colors.white : paper,
                        fg: muted,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget sourceLink(String url) {
    return Row(
      children: [
        Expanded(
          child: SelectableText(
            url,
            style: const TextStyle(fontSize: 14, color: green),
          ),
        ),
        IconButton(
          tooltip: 'Copier le lien de la source',
          icon: const Icon(Icons.copy_outlined, color: green, size: 19),
          onPressed: () async {
            try {
              await Clipboard.setData(ClipboardData(text: url));
              if (mounted)
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(const SnackBar(content: Text('Lien copié.')));
            } catch (_) {
              if (mounted)
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Sélectionnez le lien pour le copier.'),
                  ),
                );
            }
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.snapshot;
    final metrics = (data['indicators'] as List).cast<Data>();
    final chosen =
        metrics.where((m) => m['code'] == selection).firstOrNull ??
        metrics.firstOrNull;
    final date = DateTime.tryParse(data['retrieved_at'] ?? '');
    final published = DateTime.tryParse(chosen?['updated_at'] ?? '');
    final compact = MediaQuery.textScalerOf(context).scale(16) > 20;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.school_outlined, color: mint),
                  gap,
                  Expanded(
                    child: txt('Côte d’Ivoire · Données nationales', 14, mint),
                  ),
                ],
              ),
              gap,
              bold('La scolarité en chiffres', 24, Colors.white),
              gap,
              txt(data['source'], 14, Colors.white),
              if (date != null)
                txt(
                  "Relevé du ${two(date.day)}/${two(date.month)}/${date.year}",
                  14,
                  mint,
                ),
            ],
          ),
          color: ink,
          edge: ink,
        ),
        space,
        if (chosen == null)
          panel(txt('Aucun indicateur disponible pour cette période.'))
        else ...[
          txt(
            'Choisissez un indicateur pour voir son évolution. Les dernières années disponibles peuvent différer.',
            14,
            muted,
          ),
          space,
          LayoutBuilder(
            builder: (context, c) {
              final cols = compact || c.maxWidth < 560 ? 1 : 2;
              final width = (c.maxWidth - 12 * (cols - 1)) / cols;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final metric in metrics)
                    SizedBox(
                      width: width,
                      child: tile(metric, metric == chosen),
                    ),
                ],
              );
            },
          ),
          space,
          _History(metric: chosen),
          space,
        ],
        panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              bold('Comment lire ces données ?', 17),
              gap,
              txt(
                chosen?['code'] == 'SE.SEC.ENRR'
                    ? 'Le taux brut compare les inscriptions au secondaire, tous âges confondus, à la population d’âge scolaire correspondant. Il peut dépasser 100 %.'
                    : 'Les taux bruts peuvent dépasser 100 %. L’achèvement d’un cycle ne mesure pas la réussite à un examen.',
                14,
              ),
              gap,
              txt(
                'Ces données ne décrivent ni un quartier ni les résultats des élèves de MINPROF. Les années sans observation sont omises.',
                14,
              ),
              const Divider(height: 28, color: line),
              bold(
                data['cached'] == true
                    ? 'Source · Copie actualisée'
                    : 'Source · Extrait local',
                15,
                green,
              ),
              gap,
              txt(data['source'], 14, muted),
              if (chosen != null) txt(chosen['code'], 14, muted),
              if (published != null)
                txt(
                  "Source mise à jour le ${two(published.day)}/${two(published.month)}/${published.year}",
                  14,
                  muted,
                ),
              if (data['license'] != null)
                txt(
                  "Licence ${data['license']} · valeurs arrondies",
                  14,
                  muted,
                ),
              sourceLink(chosen?['url'] ?? data['source_url']),
            ],
          ),
          padding: 16,
        ),
      ],
    );
  }
}

class _History extends StatelessWidget {
  const _History({required this.metric});
  final Data metric;
  @override
  Widget build(BuildContext context) {
    final series = <int, num>{};
    for (final observation in (metric['history'] as List? ?? [])) {
      final year = observation['year'], value = observation['value'];
      if (year is int && value is num && value.isFinite && value >= 0)
        series[year] = value;
    }
    final years = series.keys.toList()..sort();
    // A zero baseline and an expanded maximum preserve gross rates above 100%.
    final max = series.values.fold<int>(
      100,
      (limit, v) => v > limit ? (v / 10).ceil() * 10 : limit,
    );
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            liveRegion: true,
            child: bold(metric['label'], 19),
          ),
          gap,
          if (years.isEmpty)
            txt('Historique indisponible.', 14, muted)
          else ...[
            txt('Pourcentage · échelle de 0 à $max %', 14, muted),
            if (years.length >= 2) ...[
              gap,
              _variation(
                series[years.last]! - series[years.first]!,
                years.first,
                years.last,
              ),
            ],
            space,
            for (final year in years) ...[
              _Observation(
                year: year,
                value: series[year]!,
                max: max,
                latest: year == years.last,
              ),
              if (year != years.last) space,
            ],
          ],
        ],
      ),
      padding: 16,
    );
  }

  Widget _variation(num difference, int first, int last) {
    final signed = difference.abs() < 0.05
        ? '0,0'
        : "${difference > 0 ? '+' : ''}${_decimal(difference)}";
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        badge(
          '$signed point${difference.abs() == 1 ? '' : 's'}',
          bg: paper,
          fg: ink,
        ),
        txt('de $first à $last', 14, muted),
      ],
    );
  }
}

class _Observation extends StatelessWidget {
  const _Observation({
    required this.year,
    required this.value,
    required this.max,
    required this.latest,
  });
  final int year, max;
  final num value;
  final bool latest;
  @override
  Widget build(BuildContext context) {
    final track = ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: Container(
        height: 12,
        color: paper,
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: value / max,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              color: latest ? green : const Color(0xff60a59b),
            ),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    final yearLabel = bold('$year', 14, latest ? green : muted);
    final amount = bold(_percent(value), 14, latest ? green : ink);
    return Semantics(
      container: true,
      label: '$year, ${_decimal(value)} pour cent',
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, c) {
          if (c.maxWidth < 300 ||
              MediaQuery.textScalerOf(context).scale(16) > 18) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  children: [yearLabel, amount],
                ),
                const SizedBox(height: 5),
                track,
              ],
            );
          }
          return Row(
            children: [
              SizedBox(width: 56, child: yearLabel),
              Expanded(child: track),
              SizedBox(
                width: 102,
                child: Align(alignment: Alignment.centerRight, child: amount),
              ),
            ],
          );
        },
      ),
    );
  }
}
