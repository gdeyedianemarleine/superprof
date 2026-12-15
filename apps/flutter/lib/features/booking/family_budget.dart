part of '../../main.dart';

extension FamilyBudgetView on AppState {
  Future<void> familyBudget() async {
    if (!parent) return;
    final session = generation;
    final expired = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => FamilyBudgetPage(api: api, receipt: paymentProof),
      ),
    );
    if (expired == true && generation == session) throw SessionExpired();
  }
}

class FamilyBudgetPage extends StatefulWidget {
  const FamilyBudgetPage({super.key, required this.api, required this.receipt});
  final Api api;
  final Future<void> Function(Data) receipt;
  @override
  State<FamilyBudgetPage> createState() => _FamilyBudgetState();
}

class _FamilyBudgetState extends State<FamilyBudgetPage> {
  final amount = TextEditingController();
  bool alert = false, busy = false;
  String? error;
  Data? value;
  DateTime month = DateTime.now().toUtc();
  String get keyMonth => '${month.year}-${two(month.month)}';
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    amount.dispose();
    super.dispose();
  }

  Future<void> load({
    int shift = 0,
    int page = 1,
    Data? update,
    Data? proof,
  }) async {
    if (busy) return;
    setState(() {
      month = DateTime.utc(month.year, month.month + shift);
      busy = true;
      error = null;
      if (shift != 0) value = null;
    });
    try {
      if (proof != null) {
        await widget.receipt(proof);
      } else {
        final Data row = await widget.api.call(
          'me/budget?month=$keyMonth&page=$page',
          update,
          update == null ? 'GET' : 'PUT',
        );
        if (!mounted) return;
        value = row;
        amount.text = row['amount'] == 0 ? '' : '${row['amount']}';
        alert = row['alert'] == true;
        if (update != null)
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('Budget enregistré')));
      }
    } on SessionExpired {
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted)
        error = e is String ? e : 'Connexion interrompue. Réessayez.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void save() {
    final text = amount.text.replaceAll(RegExp(r'\s'), '');
    final n = text.isEmpty ? 0 : int.tryParse(text, radix: 10);
    if (n == null || n < 0 || n > 1000000000 || (n == 0 && alert)) {
      setState(
        () => error =
            'Saisissez un montant entier positif pour activer une alerte. Le plafond est de 1 000 000 000 F.',
      );
      return;
    }
    load(update: {'amount': n, 'alert': alert, 'version': value!['version']});
  }

  Widget lineItem(String label, int n) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 10,
      children: [txt(label, 14), bold(money(n), 15, green)],
    ),
  );
  Widget block(String title, List<Widget> widgets) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [bold(title, 18), gap, ...widgets],
      ),
    ),
  );
  List<Widget> details(Data row) {
    final int spent = row['net'], limit = row['amount'], page = row['page'];
    return [
      block('Dépenses nettes', [
        bold(money(spent), 28, green),
        if (limit > 0) ...[
          space,
          LinearProgressIndicator(
            value: (spent / limit).clamp(0.0, 1.0),
            minHeight: 8,
          ),
          gap,
          txt(
            spent > limit
                ? 'Dépassement de ${money(spent - limit)}'
                : spent == limit
                ? 'Budget atteint'
                : 'Disponible · ${money(limit - spent)}',
            15,
            spent >= limit ? const Color(0xff903610) : green,
          ),
        ],
        lineItem('Paiements confirmés', row['gross']),
        lineItem('Remboursements confirmés', row['refunded']),
        txt(
          'Les remboursements sont déduits du mois du paiement initial.',
          13,
          muted,
        ),
        gap,
        txt('Actualisé le ${dateStr(row['updated'])}', 13, muted),
      ]),
      block('Mon budget du mois', [
        TextField(
          controller: amount,
          enabled: !busy,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Budget en F CFA',
            helperText: 'Videz pour retirer la limite.',
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Me prévenir dès le seuil atteint'),
          subtitle: const Text('Une notification dans l’application par mois.'),
          value: alert,
          onChanged: busy ? null : (v) => setState(() => alert = v),
        ),
        if (row['notified'] == true)
          txt('Alerte déjà envoyée ce mois-ci.', 13, muted),
        button('Enregistrer le budget', busy ? null : save),
      ]),
      for (final group in {
        'learners': 'Par enfant',
        'subjects': 'Par matière',
      }.entries)
        if (row[group.key].isNotEmpty)
          block(group.value, [
            for (final entry in row[group.key])
              lineItem(entry['name'], entry['amount']),
          ]),
      block('Paiements · ${row['count']}', [
        if (row['count'] == 0) txt('Aucun paiement confirmé ce mois-ci.'),
        for (final payment in row['items']) ...[
          const Divider(),
          lineItem(
            "${payment['name']} · ${payment['subject']}",
            payment['amount'],
          ),
          txt(
            "${dateStr(payment['confirmed'])} · ${paymentNames[payment['method']] ?? payment['method']}",
            14,
            muted,
          ),
          if (payment['refunded'] > 0)
            lineItem('Remboursé', payment['refunded']),
          if (payment['receipt'] == true)
            TextButton.icon(
              icon: const Icon(Icons.receipt_long_outlined),
              label: const Text('Voir le reçu'),
              onPressed: busy ? null : () => load(proof: payment),
            ),
        ],
        if (row['pages'] > 1)
          Wrap(
            children: [
              TextButton(
                onPressed: busy || page <= 1
                    ? null
                    : () => load(page: page - 1),
                child: const Text('Précédent'),
              ),
              TextButton(
                onPressed: busy || page >= row['pages']
                    ? null
                    : () => load(page: page + 1),
                child: const Text('Suivant'),
              ),
            ],
          ),
      ]),
      block('Séances engagées du mois', [
        lineItem('Total prévisionnel', row['planned']),
        txt(
          'Séances confirmées ou en cours de validation, hors dépenses nettes. Les cinq premières sont détaillées.',
          13,
          muted,
        ),
        for (final lesson in row['agenda'])
          lineItem(
            "${dateStr(lesson['start'])} · ${lesson['name']} · ${lesson['subject']}",
            lesson['amount'],
          ),
      ]),
    ];
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Budget et dépenses'),
      actions: [
        IconButton(
          onPressed: busy ? null : () => load(),
          tooltip: 'Actualiser',
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    tooltip: 'Mois précédent',
                    icon: const Icon(Icons.chevron_left),
                    onPressed: busy || keyMonth == '2000-01'
                        ? null
                        : () => load(shift: -1),
                  ),
                  Flexible(
                    child: bold('${two(month.month)} / ${month.year}', 20),
                  ),
                  IconButton(
                    tooltip: 'Mois suivant',
                    icon: const Icon(Icons.chevron_right),
                    onPressed: busy || keyMonth == '2099-12'
                        ? null
                        : () => load(shift: 1),
                  ),
                ],
              ),
              if (busy) const LinearProgressIndicator(),
              if (error != null) ...[
                Semantics(liveRegion: true, child: txt(error!)),
                button('Réessayer', busy ? null : () => load()),
              ],
              if (value != null) ...details(value!),
            ],
          ),
        ),
      ),
    ),
  );
}
