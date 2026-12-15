import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';
import '../booking/checkout_choice.dart';

/// L'état local de la configuration ne prouve pas un encaissement.
class PaymentOptions extends StatefulWidget {
  const PaymentOptions({
    super.key,
    required this.api,
    required this.admin,
    this.onLessons,
  });
  final Api api;
  final bool admin;
  final VoidCallback? onLessons;
  @override
  State<PaymentOptions> createState() => _PaymentOptionsState();
}

class _PaymentOptionsState extends State<PaymentOptions> {
  late final session = widget.api.sessionId;
  bool busy = false, failed = false;
  List<String> methods = [];

  @override
  void initState() {
    super.initState();
    read();
  }

  Future<void> read() async {
    if (busy) return;
    setState(() {
      failed = false;
      methods = [];
      busy = true;
    });
    try {
      if (session != widget.api.sessionId) throw SessionExpired();
      final Data state = await widget.api.call(
        widget.admin ? 'admin/platform-status' : 'me',
      );
      if (!mounted) return;
      if (session != widget.api.sessionId) throw SessionExpired();
      if (widget.admin) {
        if (state['configured']['jeko'] is! bool) throw const FormatException();
        if (state['configured']['jeko']) methods = paymentNames.keys.toList();
      } else {
        if (state['role'] != 'parent') throw SessionExpired();
        methods = (state['jeko_methods'] as List)
            .whereType<String>()
            .where(paymentNames.containsKey)
            .toSet()
            .toList();
      }
    } on SessionExpired {
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 720),
      child: RefreshIndicator(
        onRefresh: read,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(18),
          children: [
            panel(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.credit_card_off_outlined, color: ink),
                  gap,
                  bold('Carte bancaire indisponible', 19),
                  gap,
                  txt(
                    widget.admin
                        ? 'La configuration Jèko actuelle ne prend pas en charge la carte bancaire. Une activation nécessite une méthode documentée et validée par le prestataire.'
                        : 'Ne transmettez jamais votre numéro de carte ou un code de sécurité par message.',
                  ),
                ],
              ),
            ),
            space,
            bold(
              widget.admin
                  ? 'Méthodes prises en charge'
                  : 'Autres moyens de paiement',
              19,
            ),
            gap,
            if (busy)
              const LinearProgressIndicator()
            else if (failed)
              txt('Vérification indisponible. Réessayez plus tard.')
            else if (methods.isEmpty)
              txt(
                widget.admin
                    ? 'Jèko n’est pas configuré sur ce serveur.'
                    : 'Aucun paiement en ligne disponible actuellement pour ce compte.',
              )
            else ...[
              txt(
                widget.admin
                    ? 'Configuration locale détectée. Vérifiez les opérateurs autorisés dans le contrat marchand.'
                    : 'Le choix du moyen de paiement se fait sur une séance terminée éligible ou un devis d’abonnement.',
              ),
              for (final id in methods)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(
                    Icons.account_balance_wallet_outlined,
                    color: green,
                  ),
                  title: Text(paymentNames[id]!),
                ),
              if (!widget.admin)
                button('Voir mes séances', () {
                  Navigator.pop(context);
                  widget.onLessons?.call();
                }),
            ],
            gap,
            TextButton.icon(
              onPressed: busy ? null : read,
              icon: const Icon(Icons.refresh),
              label: const Text('Actualiser'),
            ),
          ],
        ),
      ),
    ),
  );
}
