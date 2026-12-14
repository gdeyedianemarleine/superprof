part of '../../main.dart';

const paymentNames = {
  'wave': 'Wave',
  'orange': 'Orange Money',
  'mtn': 'MTN MoMo',
  'moov': 'Moov Money',
  'djamo': 'Djamo',
  'jeko': 'Jèko',
};

Uri? checkoutLink(String value) {
  if (!RegExp(
    r'^https://pay\.jeko\.africa/pay_request/pr/[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
  ).hasMatch(value))
    return null;
  return Uri.tryParse(value);
}

class CheckoutChoice extends StatelessWidget {
  const CheckoutChoice({
    super.key,
    required this.methods,
    required this.amount,
  });
  final List methods;
  final int amount;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      bold('Total à régler · ${money(amount)}', 19),
      gap,
      txt(
        'Choisissez votre moyen de paiement. La demande sera créée après votre confirmation.',
      ),
      space,
      for (final id in methods)
        if (paymentNames.containsKey(id))
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: bold(paymentNames[id]!),
            leading: const Icon(
              Icons.account_balance_wallet_outlined,
              color: green,
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  scrollable: true,
                  title: Text(
                    'Régler ${money(amount)} avec ${paymentNames[id]} ?',
                  ),
                  content: const Text(
                    'Vous devrez ensuite autoriser le paiement sur la page sécurisée de Jèko. Ne communiquez jamais votre code secret.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Annuler'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Créer la demande'),
                    ),
                  ],
                ),
              );
              if (confirmed == true && context.mounted)
                Navigator.pop(context, id);
            },
          ),
    ],
  );
}

extension OnlineCheckout on AppState {
  Widget checkoutPanel(Data b) {
    final state = b['checkout'] ?? '';
    final methods = me?['jeko_methods'] as List? ?? [];
    final available = methods.isNotEmpty && b['online_eligible'] == true;
    if (!parent ||
        b['blocked'] == true ||
        state == 'success' ||
        (state == '' && !available))
      return const SizedBox.shrink();
    final path = "payments/${b['id']}/jeko";
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (state == '')
            button(
              'Payer avec Jèko',
              () => run(() async {
                final method = await sheet<String>(
                  'Paiement avec Jèko',
                  (_) => CheckoutChoice(
                    methods: methods,
                    amount: b['price']['total'],
                  ),
                );
                if (method == null) return;
                await api.call(path, {
                  'method': method,
                  'confirm': true,
                  'version': b['version'],
                });
                final list = await api.call('bookings');
                change(() => bookings = list);
              }),
            )
          else ...[
            bold('Paiement Jèko', 16),
            gap,
            txt(switch (state) {
              'pending' =>
                available
                    ? 'Finalisez le paiement sur Jèko. Le statut sera vérifié automatiquement.'
                    : 'Règlement en attente de vérification.',
              'queued' || 'creating' => 'Préparation de votre lien sécurisé…',
              'cancelled' => 'Demande annulée avant transmission.',
              'error' => 'Paiement refusé par Jèko.',
              _ =>
                'Vérification nécessaire. Contactez l’assistance avant tout nouveau règlement.',
            }),
            if (state == 'pending' && available) ...[
              gap,
              button(
                'Ouvrir Jèko',
                () => run(() async {
                  final result = await api.call(path);
                  final target = checkoutLink(result['redirect'] ?? '');
                  if (target == null || result['state'] != 'pending')
                    throw 'Lien indisponible. Vérifiez le statut de la séance.';
                  if (!await launchUrl(
                    target,
                    mode: LaunchMode.externalApplication,
                    webOnlyWindowName: '_self',
                  ))
                    throw 'Impossible d’ouvrir le paiement.';
                }),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

String paymentProofText(Data data) {
  final ref = data['reference'];
  if (ref is! String ||
      !RegExp(r'^MP-[A-F0-9]{32}$').hasMatch(ref) ||
      data['currency'] != 'XOF' ||
      data['amount'] is! int ||
      data['amount'] <= 0 ||
      !paymentNames.containsKey(data['method'])) {
    throw 'Justificatif invalide.';
  }
  String stamp(String value) => DateTime.parse(
    value,
  ).toUtc().toIso8601String().replaceFirst('T', ' ').split('.').first;
  return [
    'MINPROF · Justificatif de paiement',
    ref,
    '',
    'Cours à domicile du ${stamp(data['lesson_at'])} UTC',
    'Montant confirmé · ${data['amount']} XOF',
    'Paiement via Jèko · ${paymentNames[data['method']]}',
    'Confirmation serveur du ${stamp(data['confirmed_at'])} UTC',
    '',
    'Ce justificatif ne vaut ni facture fiscale ni preuve de reversement au répétiteur.',
  ].join('\n');
}

extension PaymentProof on AppState {
  Future<void> paymentProof(Data booking) async {
    final data = await api.call("payments/${booking['id']}/receipt") as Data;
    final text = paymentProofText(data);
    if (!mounted) return;
    await sheet<void>(
      'Justificatif de paiement',
      (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SelectableText(text),
          space,
          button('Télécharger le justificatif', () async {
            try {
              await FilePicker.platform.saveFile(
                fileName: "${data['reference']}.txt",
                bytes: utf8.encode(text),
              );
            } catch (_) {
              if (ctx.mounted) {
                await showDialog<void>(
                  context: ctx,
                  builder: (dialog) => AlertDialog(
                    content: const Text(
                      'Enregistrement impossible. Vous pouvez sélectionner et copier le justificatif.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialog),
                        child: const Text('Fermer'),
                      ),
                    ],
                  ),
                );
              }
            }
          }, icon: Icons.download_outlined),
        ],
      ),
    );
  }
}
