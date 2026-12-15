import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

class DuplicateMonitor extends StatefulWidget {
  const DuplicateMonitor({super.key, required this.api});
  final Api api;
  @override
  State<DuplicateMonitor> createState() => _DuplicateMonitorState();
}

class _DuplicateMonitorState extends State<DuplicateMonitor> {
  static const labels = {
    'all': 'Tous',
    'open': 'À examiner',
    'escalated': 'À vérifier avec le prestataire',
    'distinct': 'Opérations distinctes',
  };
  static const decisions = {
    'open': 'Rouvrir',
    'escalated': 'Signaler pour contrôle',
    'distinct': 'Classer comme distinctes',
  };
  late final String session = widget.api.sessionId;
  int days = 30;
  String status = 'all';
  int page = 1;
  bool busy = false;
  Data? report;
  String? error;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  void verify() {
    if (widget.api.sessionId != session) throw SessionExpired();
  }

  Future<void> refresh({int target = 1, Data? item, String? decision}) async {
    if (busy) return;
    setState(() {
      page = target;
      busy = true;
      report = null;
      error = null;
    });
    try {
      verify();
      if (item != null) {
        await widget.api.call('admin/duplicate-monitor/${item["id"]}', {
          'days': days,
          'version': item['version'],
          'decision': decision,
        });
        if (!mounted) return;
        verify();
      }
      final Data data = await widget.api.call(
        'admin/duplicate-monitor?days=$days&status=$status&page=$page',
      );
      if (!mounted) return;
      verify();
      report = data;
      page = data['page'];
      if (item != null)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Décision inscrite au journal.')),
        );
    } on SessionExpired {
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (widget.api.sessionId != session) {
        if (mounted) Navigator.pop(context, true);
        return;
      }
      error = e is String
          ? e
          : 'Contrôle indisponible. Actualisez le registre.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> review(Data item, String decision) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text('${decisions[decision]} ?'),
        content: const Text(
          'Votre décision sera journalisée. Aucun remboursement, message au prestataire ou changement de paiement ne sera effectué.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirmer'),
          ),
        ],
      ),
    );
    if (mounted && accepted == true)
      await refresh(target: page, item: item, decision: decision);
  }

  Widget payment(Data item) {
    final d = DateTime.parse(item['issued']).toUtc();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        bold(
          '${item["kind"] == "lesson" ? "Séance" : "Abonnement"} · ${money(item["amount"])} CFA',
        ),
        txt(
          '${two(d.day)}/${two(d.month)}/${d.year} à ${two(d.hour)} h ${two(d.minute)} GMT',
          13,
          muted,
        ),
        SelectableText(
          item['number'],
          style: const TextStyle(fontSize: 13, color: muted),
        ),
      ],
    );
  }

  Widget card(Data item) {
    final payments = item['payments'] as List;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            badge(
              labels[item['status']]!,
              bg: item['status'] == 'distinct' ? mint : warm,
              fg: ink,
            ),
            gap,
            bold(
              item['reason'] == 'reference'
                  ? 'Référence Jèko commune aux deux registres'
                  : 'Montants identiques à dix minutes ou moins d’intervalle',
              17,
            ),
            gap,
            LayoutBuilder(
              builder: (context, box) => Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final entry in payments)
                    SizedBox(
                      width: box.maxWidth >= 680
                          ? (box.maxWidth - 12) / 2
                          : box.maxWidth,
                      child: payment(entry),
                    ),
                ],
              ),
            ),
            const Divider(height: 24),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final action in decisions.entries)
                  if (action.key != item['status'])
                    OutlinedButton(
                      onPressed: busy ? null : () => review(item, action.key),
                      child: Text(action.value),
                    ),
              ],
            ),
          ],
        ),
        padding: 16,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = report;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(child: bold('Doubles paiements potentiels', 20)),
                IconButton(
                  tooltip: 'Actualiser',
                  icon: const Icon(Icons.refresh),
                  onPressed: busy ? null : () => refresh(),
                ),
              ],
            ),
            txt(
              'Vérifiez les deux reçus et le relevé du prestataire. Deux cours distincts peuvent avoir le même prix.',
              14,
              muted,
            ),
            gap,
            Wrap(
              spacing: 6,
              children: [
                for (final n in const [7, 30, 90])
                  ChoiceChip(
                    selected: days == n,
                    label: Text('$n jours'),
                    onSelected: busy
                        ? null
                        : (v) {
                            if (v) {
                              days = n;
                              refresh();
                            }
                          },
                  ),
              ],
            ),
            gap,
            txt(
              'Les deux confirmations doivent être dans la période. Le contrôle compare les références Jèko des deux registres et les paiements proches d’une famille pour une même formule ou un même élève et répétiteur.',
              13,
              muted,
            ),
            gap,
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final item in labels.entries)
                  ChoiceChip(
                    selected: status == item.key,
                    label: Text(
                      data == null || item.key == 'all'
                          ? item.value
                          : '${item.value} · ${data["totals"][item.key]}',
                      softWrap: true,
                    ),
                    onSelected: busy
                        ? null
                        : (v) {
                            if (v) {
                              status = item.key;
                              refresh();
                            }
                          },
                  ),
              ],
            ),
            gap,
            if (busy) const LinearProgressIndicator(),
            if (error != null) ...[
              txt(error!),
              TextButton(
                onPressed: () => refresh(),
                child: const Text('Actualiser la liste'),
              ),
            ],
            if (data != null) ...[
              if ((data['items'] as List).isEmpty)
                panel(txt('Aucun signalement pour cette sélection.'))
              else
                for (final item in data['items']) card(item),
              space,
              Wrap(
                spacing: 8,
                children: [
                  if (page > 1)
                    TextButton(
                      onPressed: () => refresh(target: page - 1),
                      child: const Text('Précédent'),
                    ),
                  if (data['more'])
                    TextButton(
                      onPressed: () => refresh(target: page + 1),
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
