part of '../../main.dart';

extension RefundControls on AppState {
  List<Widget> refundControls(Data b) {
    if (!parent ||
        me?['fixture'] == true ||
        b['state'] != 'Terminée' ||
        b['blocked'] == true ||
        b['checkout'] != 'success' ||
        b['payment'] != 'Confirmé par Jèko')
      return [];
    return [
      gap,
      button(
        'Remboursements',
        () => run(() async {
          final current = generation;
          await openRefunds(context, api, booking: b['id']);
          if (!mounted || current != generation) return;
          final fresh = await api.call('bookings');
          if (mounted && current == generation) change(() => bookings = fresh);
        }),
        secondary: true,
        icon: Icons.assignment_return_outlined,
      ),
    ];
  }

  Future<void> showRevenue() async {
    if (!teacher) return;
    final current = generation;
    final data = await api.call('me/earnings') as Data;
    if (!mounted || current != generation) return;
    if (data['currency'] != 'XOF') throw 'Devise de règlement inattendue.';
    await sheet<void>(
      'Reversements Jèko',
      (_) => RevenueView(data: data, fixture: me?['fixture'] == true),
    );
  }
}

class RevenueView extends StatelessWidget {
  const RevenueView({super.key, required this.data, required this.fixture});
  final Data data;
  final bool fixture;

  @override
  Widget build(BuildContext context) => fixture
      ? txt('Relevé non disponible pour ce compte.', 14, muted)
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            txt(
              'Toutes périodes et matières · Paiements Jèko vérifiés uniquement. Les filtres du bilan ne s’appliquent pas.',
              14,
              muted,
            ),
            space,
            panel(
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  bold('Net effectivement reversé', 16, green),
                  bold(money(data['paid']), 25, green),
                  gap,
                  txt("Paiements confirmés · ${data['confirmed']}", 14),
                ],
              ),
              color: mint,
              padding: 14,
            ),
            space,
            for (final item in const {
              'gross': 'Montant brut',
              'disputed': 'Montants contestés',
              'pending': 'Remboursements en attente',
              'refunded': 'Remboursements confirmés',
              'commission': 'Commissions confirmées',
              'remaining': 'Solde non affecté',
            }.entries) ...[
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 10,
                children: [
                  txt(item.value, 14),
                  bold(money(data[item.key]), 16, green),
                ],
              ),
              const Divider(height: 22),
            ],
            txt(
              'Seuls les reversements confirmés sont comptés dans le net. Le solde non affecté ne garantit aucun versement.',
              14,
              muted,
            ),
          ],
        );
}
