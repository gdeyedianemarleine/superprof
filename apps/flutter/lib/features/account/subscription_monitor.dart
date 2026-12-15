import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

class SubscriptionMonitor extends StatefulWidget {
  const SubscriptionMonitor({super.key, required this.api});
  final Api api;
  @override
  State<SubscriptionMonitor> createState() => _Monitor();
}

class _Monitor extends State<SubscriptionMonitor> {
  Data? data;
  int page = 1;
  bool busy = false;
  String? notice;
  late final String session;
  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
    load();
  }

  void check() {
    if (session != widget.api.sessionId) throw SessionExpired();
  }

  Future<void> load({int? target, Data? row, String? requestId}) async {
    if (busy) return;
    setState(() {
      busy = true;
      notice = null;
      page = target ?? page;
    });
    try {
      check();
      if (row != null) {
        final Data result = await widget.api.call(
          "admin/subscriptions/${row['id']}/verify",
          {if (requestId != null) 'requestId': requestId},
        );
        if (!mounted) return;
        check();
        notice = switch (result['status']) {
          'paid' => 'Paiement confirmé et abonnement activé.',
          'failed' => 'Échec confirmé par Jèko.',
          'pending' when result['verified'] == true =>
            'Paiement toujours en attente.',
          _ => 'Vérification non concluante. Consultez le dossier chez Jèko.',
        };
      }
      final Data response = await widget.api.call(
        'admin/subscriptions?page=$page',
      );
      if (!mounted) return;
      check();
      data = response;
    } on SessionExpired {
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      notice = e is String ? e : 'Actualisation impossible. Réessayez.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> verify(Data row) async {
    final missing = row['missing'] == true;
    final key = GlobalKey<FormState>();
    String? id;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Vérifier auprès de Jèko'),
        content: Form(
          key: key,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SelectableText(row['reference']),
              space,
              txt("Montant attendu · ${money(row['amount'])} CFA"),
              gap,
              txt(
                'Cette vérification peut activer la formule si Jèko confirme le paiement. Aucun nouveau débit ne sera demandé.',
                14,
                muted,
              ),
              if (missing) ...[
                space,
                TextFormField(
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                    labelText: 'ID de demande Jèko',
                    helperText:
                        'Utilisez la demande correspondant à cette référence.',
                    helperMaxLines: 3,
                  ),
                  onChanged: (v) => id = v.trim().toLowerCase(),
                  validator: (_) =>
                      RegExp(
                        r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
                      ).hasMatch(id ?? '')
                      ? null
                      : 'Identifiant UUID requis',
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () {
              if (key.currentState!.validate()) Navigator.pop(ctx, true);
            },
            child: const Text('Vérifier'),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true)
      await load(target: 1, row: row, requestId: id);
  }

  @override
  Widget build(BuildContext context) {
    final Data? stats = data?['stats'];
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(child: bold('Abonnements payants', 20)),
                IconButton(
                  tooltip: 'Actualiser',
                  onPressed: busy ? null : () => load(),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            if (busy) const LinearProgressIndicator(),
            if (notice != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Semantics(liveRegion: true, child: txt(notice!)),
              ),
            if (stats != null) ...[
              gap,
              panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    txt('Encaissements vérifiés sur 30 jours', 14, muted),
                    gap,
                    bold("${money(stats['revenue'])} CFA", 24, green),
                    space,
                    Wrap(
                      spacing: 18,
                      runSpacing: 10,
                      children: [
                        txt("Actifs · ${stats['active']}"),
                        txt("Échéance sous 7 jours · ${stats['expiring']}"),
                        txt("En attente · ${stats['pending']}"),
                        txt("À contrôler · ${stats['review']}"),
                      ],
                    ),
                  ],
                ),
                color: mint,
              ),
              space,
              bold('Paiements à suivre', 18),
              gap,
              txt(
                'Les renouvellements sont manuels. Attendez au moins une minute après la demande avant de la vérifier.',
                14,
                muted,
              ),
              if (data!['items'].isEmpty) ...[
                space,
                txt('Aucune demande sur cette page.'),
              ],
              for (final Data row in data!['items']) ...[
                space,
                panel(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      bold(
                        row['status'] == 'review'
                            ? 'À contrôler'
                            : 'En attente',
                      ),
                      gap,
                      txt("${money(row['amount'])} CFA · ${row['method']}"),
                      txt("${dateStr(row['created'])} GMT", 14, muted),
                      gap,
                      SelectableText(row['reference']),
                      OutlinedButton.icon(
                        onPressed: busy ? null : () => verify(row),
                        icon: const Icon(Icons.sync),
                        label: const Text('Vérifier chez Jèko'),
                      ),
                    ],
                  ),
                ),
              ],
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  if (data!['page'] > 1)
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => load(target: data!['page'] - 1),
                      child: const Text('Précédent'),
                    ),
                  if (data!['more'])
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => load(target: data!['page'] + 1),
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
