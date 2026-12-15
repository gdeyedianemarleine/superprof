import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../network.dart';
import '../../ui.dart';

class PlanRefundDesk extends StatefulWidget {
  const PlanRefundDesk({
    super.key,
    required this.api,
    this.enrollment,
    this.history = false,
  });
  final bool history;
  final Api api;
  final String? enrollment;
  @override
  State<PlanRefundDesk> createState() => _Refunds();
}

class _Refunds extends State<PlanRefundDesk> {
  bool get admin => !widget.history && widget.enrollment == null;
  String get base => widget.history
      ? 'me/plan-payments'
      : admin
      ? 'admin/plan-refunds'
      : 'me/plans/${widget.enrollment}/refunds';
  late final String session;
  int page = 1;
  Data? data;
  String? error;
  bool busy = false;
  static const labels = {
    'pending': 'En attente',
    'approved': 'Accepté · versement à confirmer',
    'declined': 'Refusé',
    'confirmed': 'Remboursement confirmé',
  };
  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
    refresh();
  }

  void checkSession() {
    if (session != widget.api.sessionId) throw SessionExpired();
  }

  Future<void> refresh({int? target, String? write, Data? body}) async {
    if (busy) return;
    setState(() {
      busy = true;
      page = target ?? page;
      error = null;
    });
    try {
      checkSession();
      if (body != null) {
        await widget.api.call(write!, body);
        if (!mounted) return;
        checkSession();
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Demande mise à jour.')));
      }
      final Data result = await widget.api.call(
        admin || widget.history ? '$base?page=$page' : base,
      );
      if (!mounted) return;
      checkSession();
      data = result;
    } on SessionExpired {
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      error = e is String
          ? e
          : 'Actualisez pour vérifier le statut de la demande.';
      data = null;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> references(Data row) async {
    if (busy || !admin) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      checkSession();
      final Data proof = await widget.api.call("$base/${row['id']}/references");
      if (!mounted) return;
      checkSession();
      setState(() => busy = false);
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: const Text('Références de versement'),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              txt(
                'Réservé au service comptable. Vérifiez le paiement d’origine avant le versement externe.',
                14,
                muted,
              ),
              space,
              bold("${money(proof['amount'])} CFA"),
              for (final field in const {
                'refund_id': 'Dossier',
                'request_id': 'Demande Jèko',
                'beneficiary': 'Compte bénéficiaire',
              }.entries) ...[
                space,
                txt(field.value, 14, muted),
                SelectableText(proof[field.key]),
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
    } on SessionExpired {
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      error = 'Références indisponibles. Actualisez le dossier.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> openOrder(Data row) async {
    if (busy || session != widget.api.sessionId) return;
    final expired = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(row['name'])),
          body: SafeArea(
            child: PlanRefundDesk(
              api: widget.api,
              enrollment: row['enrollment'],
            ),
          ),
        ),
      ),
    );
    if (mounted && expired == true) Navigator.pop(context, true);
  }

  Future<void> edit(Data row, [String? action]) async {
    final key = GlobalKey<FormState>();
    final full = row['fullOnly'] == true;
    int amount = admin ? row['amount'] : row['available'];
    String reason = '';
    final approved = action == 'approve';
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(
          admin
              ? (approved ? 'Accepter la demande ?' : 'Refuser la demande ?')
              : 'Demander un remboursement',
        ),
        content: Form(
          key: key,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (admin || full) bold("${money(amount)} CFA"),
              if (!admin && !full)
                TextFormField(
                  initialValue: amount.toString(),
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: 'Montant en F CFA',
                    helperText: "Maximum · ${money(row['available'])} CFA",
                  ),
                  onChanged: (v) => amount = int.tryParse(v) ?? 0,
                  validator: (_) => amount < 1 || amount > row['available']
                      ? 'Vérifiez le montant'
                      : null,
                ),
              gap,
              if (full)
                const Text(
                  'Seul le remboursement intégral est possible pour cette formule.',
                ),
              if (approved)
                const Text(
                  'Cette décision ne déclenche aucun transfert. Le versement doit être confirmé séparément.',
                ),
              if (!admin)
                const Text(
                  'Un remboursement intégral confirmé met fin à la formule.',
                ),
              space,
              TextFormField(
                maxLength: 300,
                minLines: 2,
                maxLines: 5,
                onChanged: (v) => reason = v.trim(),
                validator: (_) =>
                    reason.length < 10 ? 'Au moins 10 caractères' : null,
                decoration: InputDecoration(
                  labelText: admin
                      ? 'Motif de la décision'
                      : 'Motif de la demande',
                  helperText: 'Sans coordonnées ni données personnelles.',
                  helperMaxLines: 3,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Retour'),
          ),
          FilledButton(
            onPressed: () {
              if (key.currentState!.validate()) Navigator.pop(ctx, true);
            },
            child: Text(admin ? 'Confirmer' : 'Envoyer la demande'),
          ),
        ],
      ),
    );
    if (result != true || !mounted) return;
    await refresh(
      write: admin ? "$base/${row['id']}/decision" : base,
      body: {
        'version': row['version'],
        if (admin) ...{
          'action': action,
          'decision': reason,
        } else ...{
          'amount': amount,
          'reason': reason,
        },
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 780),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(
                  child: bold(
                    widget.history
                        ? 'Mes abonnements réglés'
                        : admin
                        ? 'Remboursements des abonnements'
                        : 'Suivi du remboursement',
                    20,
                  ),
                ),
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
              if (!admin && !widget.history) ...[
                gap,
                panel(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      txt("Paiement initial · ${money(d['amount'])} CFA"),
                      gap,
                      bold(
                        "Disponible · ${money(d['available'])} CFA",
                        17,
                        green,
                      ),
                      if (d['available'] > 0) ...[
                        space,
                        FilledButton(
                          onPressed: busy ? null : () => edit(d),
                          child: const Text('Demander un remboursement'),
                        ),
                      ] else
                        const Text(
                          'Aucune nouvelle demande possible actuellement.',
                        ),
                    ],
                  ),
                  color: mint,
                ),
              ],
              space,
              if (d['items'].isEmpty)
                Text(
                  widget.history
                      ? 'Aucun paiement d’abonnement sur cette page.'
                      : 'Aucune demande sur cette page.',
                ),
              if (widget.history) ...[
                for (final Data row in d['items']) ...[
                  panel(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        bold(row['name']),
                        gap,
                        txt(
                          "${dateStr(row['paid'])} GMT · ${money(row['amount'])} CFA",
                          14,
                          muted,
                        ),
                        TextButton.icon(
                          onPressed: busy ? null : () => openOrder(row),
                          icon: const Icon(Icons.receipt_long_outlined),
                          label: const Text(
                            'Demander ou suivre un remboursement',
                          ),
                        ),
                      ],
                    ),
                  ),
                  gap,
                ],
              ] else
                for (final Data row in d['items']) ...[
                  panel(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        bold(row['name'], 17),
                        gap,
                        txt(
                          "${money(row['amount'])} CFA · ${dateStr(row['created'])} GMT",
                          14,
                          muted,
                        ),
                        gap,
                        bold(labels[row['state']] ?? row['state'], 16, green),
                        gap,
                        if (admin) SelectableText("Dossier · ${row['id']}"),
                        Text(row['reason']),
                        if ((row['decision'] ?? '') != '')
                          Text("Réponse · ${row['decision']}"),
                        if (admin && row['state'] == 'approved')
                          TextButton(
                            onPressed: busy ? null : () => references(row),
                            child: const Text('Références de versement'),
                          ),
                        if (admin && row['state'] == 'pending') ...[
                          space,
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              FilledButton(
                                onPressed: busy
                                    ? null
                                    : () => edit(row, 'approve'),
                                child: const Text('Accepter'),
                              ),
                              OutlinedButton(
                                onPressed: busy
                                    ? null
                                    : () => edit(row, 'decline'),
                                child: const Text('Refuser'),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  space,
                ],
              if (admin || widget.history)
                Wrap(
                  alignment: WrapAlignment.center,
                  children: [
                    if (page > 1)
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => refresh(target: page - 1),
                        child: const Text('Précédent'),
                      ),
                    if (d['more'] == true)
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => refresh(target: page + 1),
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
