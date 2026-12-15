import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

/// Sans identifiant de séance, la vue d’administration demande sa propre file
/// au serveur. Le rôle et le droit d’accès restent contrôlés côté API.
Future<void> openRefunds(
  BuildContext context,
  Api api, {
  String? booking,
}) async {
  final expired = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 620),
    builder: (_) => RefundRequests(api: api, booking: booking),
  );
  if (expired == true) throw SessionExpired();
}

class RefundRequests extends StatefulWidget {
  const RefundRequests({super.key, required this.api, this.booking});
  final Api api;
  final String? booking;
  @override
  State<RefundRequests> createState() => _RefundRequestsState();
}

const _labels = {
  'pending': 'En attente de confirmation',
  'declined': 'Demande refusée',
  'confirmed': 'Remboursement confirmé',
};

class _RefundRequestsState extends State<RefundRequests> {
  final reason = TextEditingController(), amount = TextEditingController();
  final scroll = ScrollController();
  late final String session;
  bool get admin => widget.booking == null;
  String get route => 'payments/${widget.booking}/refunds';
  int page = 1;
  String state = 'pending';
  String get historyUrl => Uri(
    path: 'admin/refunds',
    queryParameters: {'page': '$page', if (state != 'pending') 'state': state},
  ).toString();
  Data? data, selected;
  String? error;
  bool working = false, review = false;
  bool get editing => selected != null;

  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
    load();
  }

  @override
  void dispose() {
    reason.dispose();
    amount.dispose();
    scroll.dispose();
    super.dispose();
  }

  void reset() {
    reason.clear();
    amount.clear();
    review = false;
    selected = null;
  }

  void top() {
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  void verify() {
    if (!mounted || widget.api.sessionId != session) throw SessionExpired();
  }

  Future<void> load({bool submit = false}) async {
    if (working) return;
    setState(() {
      working = true;
      error = null;
    });
    try {
      verify();
      if (submit) {
        final result = await widget.api.call(
          admin ? "admin/refunds/${selected!['id']}/decline" : route,
          {
            'version': selected!['version'],
            if (admin)
              'decision': reason.text.trim()
            else ...{
              'amount': int.parse(amount.text.trim()),
              'reason': reason.text.trim(),
            },
          },
        );
        verify();
        if (!admin) data = result as Data;
        reset();
        if (admin) page = 1;
      }
      if (admin || !submit) {
        final result = await widget.api.call(admin ? historyUrl : route);
        verify();
        data = result as Data;
        if (admin) {
          if ((data!['state'] ?? 'pending') != state) {
            throw const FormatException();
          }
          page = data!['page'];
        }
      }
    } on SessionExpired {
      if (mounted && ModalRoute.of(context)?.isCurrent == true)
        Navigator.pop(context, true);
    } catch (e) {
      // Une coupure peut suivre une écriture validée. Relire avant tout renvoi.
      if (!mounted) return;
      data = null;
      reset();
      error = e is String
          ? e
          : submit
          ? 'Vérifiez l’état de la demande avant toute nouvelle saisie.'
          : 'Chargement impossible. Vérifiez votre connexion.';
    } finally {
      if (mounted) {
        setState(() => working = false);
        top();
      }
    }
  }

  void validate() {
    final n = int.tryParse(amount.text.trim());
    String? issue;
    if (!admin &&
        (n == null ||
            n <= 0 ||
            n > data!['available'] ||
            !RegExp(r'^[0-9]{1,9}$').hasMatch(amount.text.trim()))) {
      issue =
          'Indiquez un montant entier entre 1 et ${money(data!['available'])}.';
    } else if (reason.text.trim().length < 10 ||
        reason.text.trim().length > 300) {
      issue = 'Précisez le motif en 10 à 300 caractères.';
    }
    FocusScope.of(context).unfocus();
    setState(() {
      error = issue;
      review = issue == null;
    });
    top();
  }

  List<Widget> editor() {
    final row = selected!;
    return [
      if (admin) ...[
        bold('Refuser la demande', 19),
        gap,
        SelectableText(row['reference']),
        gap,
        bold(money(row['amount']), 20, green),
        txt(row['reason']),
      ] else ...[
        bold('Demander un remboursement', 19),
        gap,
        txt("Montant disponible · ${money(data!['available'])}", 15, green),
      ],
      space,
      if (review) ...[
        if (!admin) bold(money(int.parse(amount.text.trim())), 22, green),
        gap,
        txt(reason.text.trim()),
        space,
        txt(
          admin
              ? 'Ce motif sera visible par le parent. Le refus clôt cette demande sans transfert d’argent.'
              : 'Cette demande restera en attente de confirmation externe. Aucun remboursement immédiat.',
          14,
          muted,
        ),
        space,
        button(
          admin ? 'Confirmer le refus' : 'Envoyer la demande',
          working ? null : () => load(submit: true),
        ),
        gap,
        button(
          'Modifier',
          working ? null : () => setState(() => review = false),
          secondary: true,
        ),
      ] else ...[
        if (!admin) ...[
          TextField(
            controller: amount,
            keyboardType: TextInputType.number,
            maxLength: 9,
            decoration: const InputDecoration(labelText: 'Montant en F CFA'),
          ),
          gap,
        ],
        TextField(
          controller: reason,
          minLines: 2,
          maxLines: 5,
          maxLength: 300,
          decoration: InputDecoration(
            labelText: admin ? 'Motif du refus' : 'Motif de la demande',
          ),
        ),
        txt('N’indiquez ni numéro, ni nom, ni code confidentiel.', 13, muted),
        space,
        button('Vérifier', validate),
      ],
      TextButton(
        onPressed: working
            ? null
            : () {
                setState(() {
                  reset();
                  error = null;
                });
                top();
              },
        child: const Text('Annuler'),
      ),
    ];
  }

  List<Widget> contents(Data result) {
    final rows = result['items'] as List;
    return [
      if (admin) ...[
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final entry in const {
              'pending': 'En attente',
              'confirmed': 'Confirmées',
              'declined': 'Refusées',
            }.entries)
              ChoiceChip(
                label: Text(entry.value),
                selected: state == entry.key,
                onSelected: working
                    ? null
                    : (select) {
                        if (!select || entry.key == state) return;
                        state = entry.key;
                        page = 1;
                        data = null;
                        load();
                      },
              ),
          ],
        ),
        gap,
        bold(
          "${switch (state) {
            'confirmed' => 'Demandes confirmées',
            'declined' => 'Demandes refusées',
            _ => 'Demandes en attente',
          }} · ${result['total']}",
          18,
        ),
        if (result['amount'] != null)
          bold("Montant cumulé · ${money(result['amount'])}", 16, green),
        gap,
        txt(
          state != 'pending'
              ? 'Toutes périodes. Les demandes les plus récentes apparaissent en premier.'
              : 'Toutes périodes. Seul le refus motivé est possible ici. Un remboursement exige une confirmation externe.',
          14,
          muted,
        ),
      ] else ...[
        txt("Paiement Jèko · ${money(result['amount'])}"),
        bold("Montant disponible · ${money(result['available'])}", 18, green),
        gap,
        txt(
          'Les demandes en attente, remboursements, commissions et reversements confirmés réduisent le montant disponible.',
          14,
          muted,
        ),
        if (result['available'] > 0) ...[
          space,
          button(
            'Demander un remboursement',
            working ? null : () => setState(() => selected = result),
          ),
        ],
      ],
      space,
      if (rows.isEmpty)
        txt(
          admin
              ? (state == 'pending'
                    ? 'Aucune demande à traiter.'
                    : 'Aucune demande pour cet état.')
              : 'Aucune demande pour ce paiement.',
        ),
      for (final row in rows) ...[
        panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              bold(money(row['amount']), 19, green),
              txt(
                "${dateStr(row['created'])} · ${DateTime.parse(row['created']).toUtc().year}",
                14,
                muted,
              ),
              if (admin) SelectableText(row['reference']),
              gap,
              badge(
                _labels[row['state']] ?? 'À vérifier',
                bg: row['state'] == 'confirmed' ? mint : warm,
                fg: ink,
              ),
              gap,
              txt(row['reason']),
              if ((row['decision'] ?? '') != '') ...[
                gap,
                bold('Réponse', 14),
                txt(row['decision']),
              ],
              if (admin && row['state'] == 'pending') ...[
                space,
                button(
                  'Refuser la demande',
                  working
                      ? null
                      : () {
                          setState(() => selected = row);
                          top();
                        },
                  secondary: true,
                ),
              ],
            ],
          ),
          color: paper,
          padding: 14,
        ),
        gap,
      ],
      if (admin && result['pages'] > 1) ...[
        txt("Page ${result['page']} sur ${result['pages']}"),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final step in [-1, 1])
              button(
                step < 0 ? 'Précédent' : 'Suivant',
                working || page + step < 1 || page + step > result['pages']
                    ? null
                    : () {
                        page += step;
                        load();
                      },
                secondary: true,
              ),
          ],
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: FractionallySizedBox(
        heightFactor: 0.93,
        child: ListView(
          controller: scroll,
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              children: [
                Expanded(child: bold('Remboursements', 21)),
                if (!editing)
                  IconButton(
                    tooltip: 'Actualiser',
                    onPressed: working ? null : () => load(),
                    icon: const Icon(Icons.refresh),
                  ),
                IconButton(
                  tooltip: 'Fermer',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            space,
            if (working) const LinearProgressIndicator(),
            if (error != null) ...[
              Semantics(
                liveRegion: true,
                child: txt(error!, 15, Theme.of(context).colorScheme.error),
              ),
              gap,
            ],
            if (editing)
              ...editor()
            else if (data != null)
              ...contents(data!)
            else if (!working)
              button('Actualiser', () => load()),
          ],
        ),
      ),
    ),
  );
}
