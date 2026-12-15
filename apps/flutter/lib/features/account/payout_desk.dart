import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

class PayoutDesk extends StatefulWidget {
  const PayoutDesk({super.key, required this.api});
  final Api api;
  @override
  State<PayoutDesk> createState() => _PayoutDeskState();
}

class _PayoutDeskState extends State<PayoutDesk> {
  late final String session;
  int page = 1;
  Data? report;
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
    load(1);
  }

  Future<Data> read(String route) async {
    if (session != widget.api.sessionId) throw SessionExpired();
    final Data result = await widget.api.call(route);
    if (session != widget.api.sessionId) throw SessionExpired();
    return result;
  }

  Future<void> load(int target) async {
    if (busy) return;
    setState(() {
      page = target;
      report = null;
      error = null;
      busy = true;
    });
    try {
      report = await read('admin/payouts?page=$page');
      page = report!['page'];
    } on SessionExpired {
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      error = e is String ? e : 'Impossible de charger les reversements.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> references(Data row) async {
    if (busy) return;
    await load(page);
    if (!mounted || report == null) return;
    final unchanged = (report!['items'] as List).any(
      (fresh) => const [
        'booking',
        'beneficiary',
        'request',
        'status',
        'commission',
        'net',
        'rateBps',
      ].every((key) => fresh[key] == row[key]),
    );
    if (!unchanged) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Le dossier a changé. Vérifiez le registre actualisé.'),
        ),
      );
      return;
    }
    if (session != widget.api.sessionId) {
      Navigator.of(context).pop(true);
      return;
    }
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Références de reversement'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            bold('Net · ${money(row['net'])} CFA', 18, green),
            gap,
            const Text(
              'Vérifiez le bénéficiaire et le solde avant toute opération externe. Utilisez la référence du paiement pour éviter un double versement. Gardez ces références confidentielles.',
            ),
            for (final item in const {
              'booking': 'Séance',
              'request': 'Paiement',
              'beneficiary': 'Bénéficiaire',
            }.entries) ...[
              space,
              bold(item.value),
              SelectableText(row[item.key]),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Fermer'),
          ),
        ],
      ),
    );
  }

  Widget amount(String label, dynamic value, {bool highlight = false}) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          txt(label, 13, muted),
          bold(
            value == null ? 'Non calculé' : '${money(value)} CFA',
            highlight ? 19 : 16,
            highlight ? green : ink,
          ),
        ],
      );

  Widget entry(Data row) {
    final ready = row['status'] == 'À verser' && row['net'] != null;
    final int? rate = row['rateBps'];
    final percent = rate == null
        ? ''
        : ' · ${(rate / 100).toStringAsFixed(2).replaceAll('.', ',')} %';
    final date = DateTime.parse(row['at']).toUtc();
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              bold(
                '${two(date.day)}/${two(date.month)}/${date.year} · ${two(date.hour)} h ${two(date.minute)} GMT',
              ),
              badge(
                row['status'],
                bg: ready ? mint : paper,
                fg: ready ? green : muted,
              ),
            ],
          ),
          space,
          LayoutBuilder(
            builder: (context, c) {
              final width = c.maxWidth;
              final columns = width >= 570
                  ? 3
                  : width >= 360
                  ? 2
                  : 1;
              return Wrap(
                spacing: 10,
                runSpacing: 12,
                children: [
                  for (final field in [
                    amount('Encaissé', row['gross']),
                    amount('Remboursé', row['refunded']),
                    amount('Déjà versé', row['paid']),
                    amount('Commission prélevée', row['commissionPaid']),
                    if (row['pending'] > 0)
                      amount('Remboursement en attente', row['pending']),
                    amount('Solde brut', row['remaining']),
                    amount('Commission$percent', row['commission']),
                    amount('Net à verser', row['net'], highlight: ready),
                  ])
                    SizedBox(
                      width: (width - 10 * (columns - 1)) / columns,
                      child: field,
                    ),
                ],
              );
            },
          ),
          if (ready) ...[
            space,
            button(
              'Voir les références',
              () => references(row),
              secondary: true,
              icon: Icons.lock_outline,
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = report;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 850),
        child: ListView(
          key: ValueKey(page),
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(child: bold('Reversements aux répétiteurs', 20)),
                IconButton(
                  tooltip: 'Actualiser',
                  onPressed: busy ? null : () => load(page),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            gap,
            txt(
              'La commission porte sur le cours, hors déplacement. Le versement se fait hors de cet écran et doit être confirmé par une attestation signée.',
              14,
              muted,
            ),
            space,
            if (busy) const LinearProgressIndicator(),
            if (error != null) ...[
              Text(error!),
              TextButton(
                onPressed: () => load(page),
                child: const Text('Réessayer'),
              ),
            ],
            if (d != null) ...[
              if (d['items'].isEmpty)
                const Text('Aucune séance sur cette page.')
              else
                bold(
                  "${d['total']} séance${d['total'] == 1 ? '' : 's'} · Page $page sur ${d['pages']}",
                  15,
                  green,
                ),
              for (final Data row in d['items']) ...[space, entry(row)],
            ],
            space,
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                if (page > 1)
                  TextButton(
                    onPressed: busy ? null : () => load(page - 1),
                    child: const Text('Précédent'),
                  ),
                if (d != null && page < d['pages'])
                  TextButton(
                    onPressed: () => load(page + 1),
                    child: const Text('Suivant'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
