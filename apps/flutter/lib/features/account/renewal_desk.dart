import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

class RenewalDesk extends StatefulWidget {
  const RenewalDesk({super.key, required this.api});
  final Api api;
  @override
  State<RenewalDesk> createState() => _Renewal();
}

class _Renewal extends State<RenewalDesk> {
  Data? details;
  bool busy = false;
  String? error;
  late final String session;
  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
    refresh();
  }

  void checkSession() {
    if (session != widget.api.sessionId) throw SessionExpired();
  }

  Future<void> refresh([Data? body]) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      checkSession();
      final Data result = await widget.api.call('me/renewal', body);
      if (!mounted) return;
      checkSession();
      details = result;
    } on SessionExpired {
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      details = null;
      error = e is String ? e : 'Actualisez pour vérifier votre choix.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String conditions(Data d) => d['amount'] == 0
      ? "La formule gratuite sera renouvelée à l’échéance pour ${d['days']} jours."
      : "À l’échéance, un devis de ${money(d['amount'])} CFA pour ${d['days']} jours sera préparé sans coupon. Vous devrez le régler vous-même pour activer la nouvelle période.";
  Future<void> change(Data d) async {
    final enable = d['enabled'] == false;
    final answer = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          enable
              ? 'Activer le renouvellement ?'
              : 'Désactiver le renouvellement ?',
        ),
        scrollable: true,
        content: Text(
          enable
              ? '${d['name']}\n\n${conditions(d)}\n\nAucun débit automatique. Vous pouvez arrêter avant l’échéance.'
              : 'La période en cours et les devis déjà créés restent inchangés.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Retour'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(enable ? 'J’accepte' : 'Confirmer la désactivation'),
          ),
        ],
      ),
    );
    if (answer != true || !mounted) return;
    await refresh({
      'enabled': enable,
      'version': d['version'],
      if (enable) ...{
        'enrollment': d['enrollment'],
        'amount': d['amount'],
        'days': d['days'],
      },
    });
  }

  @override
  Widget build(BuildContext context) {
    final d = details;
    final enabled = d?['enabled'] == true;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(child: bold('Renouvellement automatique', 20)),
                IconButton(
                  onPressed: busy ? null : () => refresh(),
                  tooltip: 'Actualiser',
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            if (busy) const LinearProgressIndicator(),
            if (error != null) Text(error!),
            if (d != null) ...[
              space,
              panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Semantics(
                      liveRegion: true,
                      child: bold(
                        enabled ? 'Activé' : 'Désactivé',
                        18,
                        enabled ? green : muted,
                      ),
                    ),
                    gap,
                    if (enabled || d['eligible'] == true) ...[
                      bold(d['name']),
                      if (d['expires'] != null)
                        txt(
                          "Échéance le ${dateStr(d['expires'])} GMT",
                          14,
                          muted,
                        ),
                      space,
                      if (!enabled) txt(conditions(d)),
                    ],
                    if ((d['reason'] ?? '') != '') Text(d['reason']),
                    space,
                    const Text('Aucun débit automatique.'),
                    if (enabled || d['eligible'] == true) ...[
                      space,
                      FilledButton(
                        onPressed: busy ? null : () => change(d),
                        child: Text(enabled ? 'Désactiver' : 'Activer'),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
