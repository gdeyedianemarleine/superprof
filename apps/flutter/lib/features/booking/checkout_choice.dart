import 'package:flutter/material.dart';
import '../../ui.dart';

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
