import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

class AllowanceDesk extends StatefulWidget {
  const AllowanceDesk({super.key, required this.api});
  final Api api;
  @override
  State<AllowanceDesk> createState() => _AllowanceState();
}

class _AllowanceState extends State<AllowanceDesk> {
  Data? data;
  bool busy = false;
  String? error;
  late final String session;
  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
    load();
  }

  String duration(int n) => n < 60
      ? '$n min'
      : n % 60 == 0
      ? '${n ~/ 60} h'
      : '${n ~/ 60} h ${two(n % 60)}';
  void guard() {
    if (widget.api.sessionId != session) throw SessionExpired();
  }

  Future<void> load([Data? body]) async {
    if (busy) return;
    setState(() {
      busy = true;
      data = null;
      error = null;
    });
    try {
      guard();
      if (body != null) {
        await widget.api.call('me/allowance', body);
        if (!mounted) return;
        guard();
      }
      final Data result = await widget.api.call('me/allowance');
      if (!mounted) return;
      guard();
      data = result;
    } on SessionExpired {
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      error = body == null
          ? 'Impossible de lire votre solde.'
          : 'Vérifiez votre solde avant de réessayer. Cette séance est peut-être déjà couverte ou indisponible.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> apply(Data row) async {
    final account = data!;
    final selected = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Utiliser vos heures ?'),
        content: Text(
          "${row['learner']} · ${row['subject']}\n${dateStr(row['start'])} GMT\n\n${duration(row['minutes'])} seront décomptées. Solde après validation · ${duration(account['remaining'] - row['minutes'])}.\n\nConfirmez que la séance a eu lieu et que vous ne l’avez pas déjà réglée. Ce choix est définitif. Aucun versement au répétiteur n’est effectué ici.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirmer le décompte'),
          ),
        ],
      ),
    );
    if (selected == true && mounted && identical(data, account)) {
      await load({
        'booking': row['booking'],
        'version': row['version'],
        'minutes': row['minutes'],
        'enrollment': account['enrollment'],
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    final rows = List<Data>.from(d?['items'] ?? []);
    final total = d?['total'] as int? ?? 0;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(child: bold('Heures incluses', 21)),
                IconButton(
                  onPressed: busy ? null : () => load(),
                  tooltip: 'Actualiser',
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            space,
            if (busy)
              const LinearProgressIndicator()
            else if (error != null) ...[
              txt(error!),
              gap,
              OutlinedButton(
                onPressed: () => load(),
                child: const Text('Actualiser le solde'),
              ),
            ] else if (d == null || !d['active'] || total == 0)
              txt(
                'Aucun crédit horaire disponible. Vérifiez votre abonnement et les éventuelles demandes de remboursement.',
              )
            else ...[
              panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    bold("${duration(d['remaining'])} disponibles", 22, green),
                    space,
                    LinearProgressIndicator(
                      value: d['used'] / total,
                      minHeight: 8,
                      color: green,
                      backgroundColor: Colors.white,
                    ),
                    gap,
                    txt(
                      "${duration(d['used'])} utilisées sur ${duration(total)}",
                    ),
                    gap,
                    txt("Échéance le ${dateStr(d['expires'])} GMT", 14, muted),
                  ],
                ),
                color: mint,
              ),
              space,
              txt(
                'La durée réservée est décomptée en entier. Seuls les cours terminés, sans règlement engagé et couverts par le solde de votre formule sont proposés.',
                14,
                muted,
              ),
              for (final used in [false, true]) ...[
                space,
                bold(used ? 'Heures utilisées' : 'Séances à couvrir', 17),
                if (!rows.any((row) => row['applied'] == used))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: txt(
                      used ? 'Aucun décompte.' : 'Aucune séance éligible.',
                      14,
                      muted,
                    ),
                  ),
                for (final row in rows.where(
                  (row) => row['applied'] == used,
                )) ...[
                  gap,
                  panel(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        bold("${row['learner']} · ${row['subject']}"),
                        gap,
                        txt(
                          "${dateStr(row['start'])} GMT · ${duration(row['minutes'])}",
                          14,
                          muted,
                        ),
                        if (!used) ...[
                          gap,
                          OutlinedButton(
                            onPressed: () => apply(row),
                            child: const Text('Utiliser mes heures'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ],
          ],
        ),
      ),
    );
  }
}
