import 'package:flutter/material.dart';

import '../../ui.dart';

/// Simulateur local. Aucun appel au serveur et aucune mutation du devis.
class TravelEstimate extends StatelessWidget {
  const TravelEstimate({
    super.key,
    required this.course,
    required this.travel,
    required this.teacher,
    this.count = 1,
    this.rateBps,
  });

  final int course, travel, count;
  final bool teacher;
  final int? rateBps;

  @override
  Widget build(BuildContext context) {
    if (course <= 0 || travel < 0 || count < 1 || count > 999)
      return const SizedBox.shrink();
    return TextButton.icon(
      onPressed: () => showDialog<void>(
        context: context,
        builder: (_) => _EstimateForm(data: this),
      ),
      icon: const Icon(Icons.calculate_outlined),
      label: Text(
        teacher
            ? 'Estimer le net après trajet'
            : 'Simuler mon budget avec trajet',
      ),
    );
  }
}

class _EstimateForm extends StatefulWidget {
  const _EstimateForm({required this.data});
  final TravelEstimate data;
  @override
  State<_EstimateForm> createState() => _Form();
}

class _Form extends State<_EstimateForm> {
  String cost = '';
  String percentage = '';
  late String visits = widget.data.count.toString();

  int? parse(String input, int digits) =>
      RegExp('^[0-9]{1,$digits}\$').hasMatch(input)
      ? int.tryParse(input)
      : null;

  int? rate() {
    if (widget.data.rateBps != null) return widget.data.rateBps;
    if (!RegExp(r'^[0-9]{1,2}([.,][0-9]{1,2})?$').hasMatch(percentage))
      return null;
    final parts = percentage.replaceAll(',', '.').split('.');
    return int.parse(parts.first) * 100 +
        (parts.length == 2 ? int.parse(parts.last.padRight(2, '0')) : 0);
  }

  Widget row(String title, int value, {bool highlight = false}) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        txt(title, 14, muted),
        bold(
          '${money(value)} CFA',
          highlight ? 20 : 16,
          value < 0
              ? Colors.brown
              : highlight
              ? green
              : ink,
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final count = parse(visits, 3);
    final total = data.course + data.travel;
    final bps = rate();
    // Même arrondi que core.payouts.preview sur chaque cours hors trajet.
    final fee = bps == null || bps < 0 || bps >= 10000
        ? null
        : (data.course * bps + 5000) ~/ 10000;
    final roundTrip = parse(cost, 8);
    final valid = count != null && count > 0;
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      title: Text(data.teacher ? 'Trajet et revenu net' : 'Budget des séances'),
      content: SizedBox(
        width: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            txt(
              'Par séance, ${money(data.course)} CFA de cours et ${money(data.travel)} CFA de déplacement.',
              14,
            ),
            gap,
            if (data.teacher) ...[
              bold('Séances retenues · $count'),
              gap,
              if (data.rateBps == null) ...[
                txt(
                  'Le taux de cette offre est inconnu. Indiquez une hypothèse sur le prix du cours seul.',
                  13,
                  muted,
                ),
                gap,
                TextField(
                  key: const Key('rateEstimate'),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Commission estimée (%)',
                    errorText: percentage.isNotEmpty && fee == null
                        ? 'De 0 à 99,99 %.'
                        : null,
                  ),
                  onChanged: (v) => setState(() => percentage = v.trim()),
                ),
              ] else
                txt(
                  fee == null
                      ? 'Taux du devis invalide.'
                      : 'Taux du devis · ${(bps! / 100).toStringAsFixed(2).replaceAll(".", ",")} %',
                ),
              space,
              TextField(
                key: const Key('tripCost'),
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Aller-retour par séance (F CFA)',
                  errorText: cost.isNotEmpty && roundTrip == null
                      ? 'Entier de 0 à 99 999 999.'
                      : null,
                ),
                onChanged: (v) => setState(() => cost = v.trim()),
              ),
              gap,
              txt(
                'Indiquez votre coût réel ou prévu, y compris le retour. Il reste privé.',
                13,
                muted,
              ),
            ] else
              TextFormField(
                key: const Key('visitCount'),
                initialValue: visits,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Nombre de séances',
                  errorText: valid ? null : 'De 1 à 999 séances.',
                ),
                onChanged: (v) => setState(() => visits = v.trim()),
              ),
            space,
            if (valid)
              Semantics(
                liveRegion: true,
                child: panel(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      row('Cours', data.course * count),
                      row('Déplacements inclus', data.travel * count),
                      row(
                        data.teacher ? 'Brut estimé' : 'Total à prévoir',
                        total * count,
                        highlight: !data.teacher,
                      ),
                      if (data.teacher) ...[
                        if (fee != null) ...[
                          row('Commission sur les cours', fee * count),
                          row(
                            'Net avant frais personnels',
                            (total - fee) * count,
                            highlight: true,
                          ),
                        ],
                        if (roundTrip != null) ...[
                          const Divider(),
                          row('Coût des trajets', roundTrip * count),
                          row(
                            'Déplacement facturé moins coût réel',
                            (data.travel - roundTrip) * count,
                          ),
                          if (fee != null)
                            row(
                              'Reste après les trajets',
                              (total - fee - roundTrip) * count,
                              highlight: true,
                            ),
                        ],
                      ],
                    ],
                  ),
                  color: mint,
                  padding: 12,
                ),
              ),
            gap,
            txt(
              data.teacher
                  ? 'Simulation hors autres charges et impôts. Le taux saisi ne modifie ni le devis ni le versement.'
                  : 'Estimation à tarif constant. Un trajet par séance est inclus. Aucune réservation ni aucun prélèvement.',
              13,
              muted,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Fermer'),
        ),
      ],
    );
  }
}
