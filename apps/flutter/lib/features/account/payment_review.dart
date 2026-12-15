import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

class PaymentReview extends StatefulWidget {
  const PaymentReview({super.key, required this.api});
  final Api api;
  @override
  State<PaymentReview> createState() => _PaymentReviewState();
}

class _PaymentReviewState extends State<PaymentReview> {
  static const labels = {
    'all': 'Tout',
    'review': 'À contrôler',
    'pending': 'En attente',
    'failed': 'Échecs',
    'paid': 'Vérifiés',
    'cancelled': 'Annulés',
  };
  int days = 30, page = 1;
  String status = 'all';
  Data? report;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({int target = 1}) async {
    if (busy) return;
    setState(() {
      busy = true;
      report = null;
      page = target;
    });
    final session = widget.api.sessionId;
    try {
      final Data response = await widget.api.call(
        'admin/payment-review?days=$days&status=$status&page=$page',
      );
      if (!mounted) return;
      if (session != widget.api.sessionId) throw SessionExpired();
      report = response;
    } on SessionExpired {
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      report = null;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = report;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 920),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            txt('Demandes Jèko', 22, ink, FontWeight.bold),
            txt(
              'Demandes créées sur la période. Les montants cumulés incluent uniquement les encaissements vérifiés et leurs mouvements confirmés à ce jour.',
              14,
              muted,
            ),
            gap,
            Wrap(
              spacing: 8,
              children: [
                for (final span in [7, 30, 90])
                  ChoiceChip(
                    label: Text('$span jours'),
                    selected: days == span,
                    onSelected: busy
                        ? null
                        : (_) {
                            days = span;
                            load();
                          },
                  ),
                IconButton(
                  tooltip: 'Actualiser',
                  icon: const Icon(Icons.refresh),
                  onPressed: busy ? null : () => load(target: page),
                ),
              ],
            ),
            space,
            if (busy)
              const LinearProgressIndicator()
            else if (data == null) ...[
              txt('Registre indisponible. Vérifiez votre accès.'),
              OutlinedButton(
                onPressed: () => load(target: page),
                child: const Text('Réessayer'),
              ),
            ] else ...[
              panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    txt('Bilan au ${dateStr(data['updated'])} UTC', 14, muted),
                    for (final metric in const {
                      'gross': 'Encaissements',
                      'commission': 'Commissions',
                      'transferred': 'Net reversé',
                      'refunded': 'Remboursements',
                    }.entries)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          spacing: 14,
                          children: [
                            txt(metric.value),
                            txt(money(data['totals'][metric.key]), 17, green),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              space,
              txt('Filtrer les demandes', 17),
              Wrap(
                spacing: 6,
                children: [
                  for (final label in labels.entries)
                    ChoiceChip(
                      label: Text(
                        label.key == 'all'
                            ? label.value
                            : '${label.value} · ${data['totals'][label.key]}',
                      ),
                      selected: status == label.key,
                      onSelected: (_) {
                        status = label.key;
                        load();
                      },
                    ),
                ],
              ),
              gap,
              if (data['items'].isEmpty)
                txt('Aucune demande pour cette sélection.'),
              for (final item in data['items'])
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 12,
                          children: [
                            txt(money(item['amount']), 18, green),
                            txt(labels[item['status']]!),
                          ],
                        ),
                        txt(
                          '${item['method']} · ${dateStr(item['created'])} UTC',
                          14,
                          muted,
                        ),
                        SelectableText(item['reference']),
                        if (item['reason'] != '')
                          txt(item['reason'], 14, const Color(0xff884500)),
                      ],
                    ),
                  ),
                ),
              if (page > 1 || data['more'] == true)
                Wrap(
                  alignment: WrapAlignment.center,
                  children: [
                    if (page > 1)
                      TextButton(
                        onPressed: () => load(target: page - 1),
                        child: const Text('Précédent'),
                      ),
                    if (data['more'] == true)
                      TextButton(
                        onPressed: () => load(target: page + 1),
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
