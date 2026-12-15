import 'package:flutter/material.dart';
import '../../ui.dart';
import '../../network.dart';

/// Server groups only. Never infer tutor positions or local street geometry.
class ZoneSummary extends StatelessWidget {
  const ZoneSummary({
    super.key,
    required this.zones,
    required this.area,
    required this.selected,
    required this.onSelect,
  });

  final List<Data> zones;
  final String? selected;
  final String area;
  final ValueChanged<String?> onSelect;

  @override
  Widget build(BuildContext context) {
    final total = zones.fold<int>(0, (sum, z) => sum + (z['count'] as int));
    return DecoratedBox(
      decoration: BoxDecoration(
        color: paper,
        borderRadius: BorderRadius.circular(22),
      ),
      child: ListView(
        primary: false,
        padding: const EdgeInsets.all(18),
        children: [
          Row(
            children: [
              const Icon(Icons.layers_outlined, color: green),
              gap,
              Expanded(child: bold(area, 21, ink)),
            ],
          ),
          gap,
          txt('Répartition des offres affichées', 15, muted),
          space,
          if (total == 0)
            txt('Aucune zone à afficher pour cette recherche.', 15, muted)
          else ...[
            for (final z in zones) ...[_zoneButton(z, total), gap],
            txt(
              'Sélectionnez une zone pour repérer les offres correspondantes dans la liste.',
              14,
              muted,
            ),
          ],
          space,
          Row(
            children: [
              const Icon(Icons.shield_outlined, size: 18, color: green),
              gap,
              Expanded(
                child: txt(
                  'Les positions individuelles restent privées.',
                  14,
                  green,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _zoneButton(Data zone, int total) {
    final active = selected == zone['id'];
    final color = active ? Colors.white : ink;
    final count = zone['count'] as int;
    void choose() => onSelect(active ? null : zone['id']);
    return Semantics(
      button: true,
      selected: active,
      excludeSemantics: true,
      onTap: choose,
      label: "${zone['label']}, $count fiche${count == 1 ? '' : 's'}",
      hint: active ? 'Retirer la sélection' : 'Mettre les fiches en évidence',
      child: Material(
        color: active ? green : Colors.white,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: choose,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: bold(zone['label'], 15, color)),
                    gap,
                    bold('$count', 16, color),
                    gap,
                    Icon(
                      active
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                      size: 18,
                      color: active ? Colors.white : green,
                    ),
                  ],
                ),
                space,
                LinearProgressIndicator(
                  value: (count / total).clamp(0, 1),
                  minHeight: 7,
                  borderRadius: BorderRadius.circular(6),
                  backgroundColor: active ? Colors.white24 : mint,
                  color: active ? Colors.white : green,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
