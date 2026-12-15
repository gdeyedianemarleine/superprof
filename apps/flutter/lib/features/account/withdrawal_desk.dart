import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

/// Demandes par séance, séparées du virement et de sa preuve comptable.
class WithdrawalDesk extends StatefulWidget {
  const WithdrawalDesk({
    super.key,
    required this.api,
    this.admin = false,
    this.initialState,
  });
  final Api api;
  final bool admin;
  final String? initialState;

  @override
  State<WithdrawalDesk> createState() => _Withdrawals();
}

class _Withdrawals extends State<WithdrawalDesk> {
  static const labels = {
    'available': 'Séances',
    'pending': 'En attente',
    'approved': 'Approuvées',
    'confirmed': 'Versées',
    'declined': 'Refusées',
    'cancelled': 'Annulées',
  };
  String get path => widget.admin ? 'admin/withdrawals' : 'me/withdrawals';
  late final String session;
  late String state;
  int page = 1;
  bool busy = false;
  bool updated = false;
  String? error;
  Data? report;

  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
    state = widget.initialState ?? (widget.admin ? 'pending' : 'available');
    load(state);
  }

  void check() {
    if (widget.api.sessionId != session) throw SessionExpired();
  }

  Future<void> load(
    String target, {
    int index = 1,
    String? write,
    Data? body,
  }) async {
    if (busy) return;
    setState(() {
      busy = true;
      updated = false;
      error = null;
      report = null;
      page = index;
      state = target;
    });
    try {
      check();
      if (write != null) {
        await widget.api.call(write, body);
        if (!mounted) return;
        check();
        updated = true;
      }
      final Data data = await widget.api.call(
        '$path?state=$target&page=$index',
      );
      if (!mounted) return;
      check();
      page = data['page'];
      report = data;
    } on SessionExpired {
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      error = e is String
          ? e
          : 'Impossible de vérifier les demandes. Actualisez leur statut.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> decide(Data row, String next) async {
    if (busy) return;
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _Confirmation(next: next, amount: row['amount']),
    );
    if (!mounted || reason == null) return;
    final write = next == 'pending'
        ? path
        : "$path/${row['id']}/${widget.admin ? 'decision' : 'cancel'}";
    await load(
      next,
      write: write,
      body: {
        'version': row['version'],
        if (next == 'pending') ...{
          'booking': row['booking'],
          'amount': row['amount'],
        },
        if (widget.admin) ...{'approve': next == 'approved', 'reason': reason},
      },
    );
  }

  String stamp(String value) {
    final date = DateTime.parse(value).toUtc();
    return '${two(date.day)}/${two(date.month)}/${date.year} à ${two(date.hour)} h ${two(date.minute)}';
  }

  Widget entry(Data row) {
    final String block = row['block'];
    final String reason = row['reason'];
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          txt("Séance du ${stamp(row['at'])}", 14, muted),
          gap,
          bold(
            row['amount'] == null
                ? 'Net à vérifier'
                : "${money(row['amount'])} CFA net",
            21,
            green,
          ),
          txt("Brut · ${money(row['gross'])} CFA", 14),
          if (row['commission'] != null)
            txt("Commission · ${money(row['commission'])} CFA", 14),
          for (final field in const {
            'created': 'Demande',
            'decided': 'Décision',
            'confirmed': 'Confirmation',
          }.entries)
            if (row[field.key] != null)
              txt('${field.value} · ${stamp(row[field.key])}', 13, muted),
          if (widget.admin) ...[
            gap,
            txt('Référence de séance', 13, muted),
            SelectableText(row['booking']),
          ],
          if (reason.isNotEmpty) ...[gap, txt(reason)],
          if (block.isNotEmpty) ...[gap, bold(block, 14)],
          if (state == 'approved' && block.isEmpty) ...[
            gap,
            txt('En attente de la preuve du versement.', 14, muted),
          ],
          if (state == 'available' &&
              block.isEmpty &&
              row['amount'] != null) ...[
            space,
            button('Demander le retrait', () => decide(row, 'pending')),
          ],
          if (state == 'pending') ...[
            space,
            if (widget.admin) ...[
              if (block.isEmpty)
                button('Approuver', () => decide(row, 'approved')),
              gap,
              button('Refuser', () => decide(row, 'declined'), secondary: true),
            ] else
              button(
                'Annuler la demande',
                () => decide(row, 'cancelled'),
                secondary: true,
              ),
          ],
        ],
      ),
      padding: 16,
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = report;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 840),
        child: ListView(
          key: ValueKey('$state-$page'),
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(
                  child: bold(
                    widget.admin ? 'Demandes de retrait' : 'Mes retraits',
                    21,
                  ),
                ),
                IconButton(
                  tooltip: 'Actualiser',
                  onPressed: busy ? null : () => load(state, index: page),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            gap,
            txt(
              widget.admin
                  ? 'L’approbation autorise le traitement externe. Le versement reste à confirmer par attestation signée.'
                  : 'Une demande par séance réglée via Jèko. La commission porte uniquement sur le cours. Le déplacement vous revient en totalité.',
              14,
              muted,
            ),
            gap,
            txt('Heure d’Abidjan', 13, muted),
            gap,
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final option in labels.entries)
                  if (!widget.admin || option.key != 'available')
                    ChoiceChip(
                      label: Text(option.value),
                      selected: state == option.key,
                      onSelected: busy ? null : (_) => load(option.key),
                    ),
              ],
            ),
            space,
            if (busy) const LinearProgressIndicator(),
            if (updated) ...[
              Semantics(
                liveRegion: true,
                child: bold('Demande mise à jour.', 14, green),
              ),
              gap,
            ],
            if (error != null) ...[
              txt(error!),
              TextButton(
                onPressed: () => load(state, index: page),
                child: const Text('Réessayer'),
              ),
            ],
            if (d != null) ...[
              if (d['items'].isEmpty)
                txt(
                  state == 'available'
                      ? 'Aucune séance à retirer.'
                      : 'Aucune demande pour ce statut.',
                  15,
                  muted,
                )
              else
                bold(
                  "${labels[state]} · ${d['total']} · Page $page sur ${d['pages']}",
                  14,
                ),
              for (final Data row in d['items']) ...[space, entry(row)],
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  if (page > 1)
                    TextButton(
                      onPressed: () => load(state, index: page - 1),
                      child: const Text('Précédent'),
                    ),
                  if (page < d['pages'])
                    TextButton(
                      onPressed: () => load(state, index: page + 1),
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

class _Confirmation extends StatefulWidget {
  const _Confirmation({required this.next, required this.amount});
  final String next;
  final int amount;
  @override
  State<_Confirmation> createState() => _ConfirmationState();
}

class _ConfirmationState extends State<_Confirmation> {
  String reason = '';
  @override
  Widget build(BuildContext context) {
    final declined = widget.next == 'declined';
    return AlertDialog(
      scrollable: true,
      title: Text(switch (widget.next) {
        'pending' => 'Envoyer la demande ?',
        'approved' => 'Approuver la demande ?',
        'declined' => 'Refuser la demande ?',
        _ => 'Annuler la demande ?',
      }),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          bold('${money(widget.amount)} CFA net', 18, green),
          gap,
          txt('Cette action ne déclenche aucun virement.', 14, muted),
          if (declined) ...[
            space,
            TextField(
              maxLength: 300,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Motif du refus',
                helperText: '10 caractères minimum, sans coordonnées.',
                helperMaxLines: 3,
              ),
              onChanged: (s) => setState(() => reason = s.trim()),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Retour'),
        ),
        FilledButton(
          onPressed: declined && reason.length < 10
              ? null
              : () => Navigator.pop(context, reason),
          child: const Text('Confirmer'),
        ),
      ],
    );
  }
}
