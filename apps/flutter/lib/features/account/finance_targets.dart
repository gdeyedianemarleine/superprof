import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../network.dart';
import '../../ui.dart';

class FinanceTargets extends StatefulWidget {
  const FinanceTargets({super.key, required this.api});
  final Api api;
  @override
  State<FinanceTargets> createState() => _Targets();
}

class _Targets extends State<FinanceTargets> {
  static const _path = 'admin/finance-targets';
  static const months = [
    'Janvier',
    'Février',
    'Mars',
    'Avril',
    'Mai',
    'Juin',
    'Juillet',
    'Août',
    'Septembre',
    'Octobre',
    'Novembre',
    'Décembre',
  ];
  late final String session;
  int? year;
  int chosen = 0;
  bool busy = false;
  String? error;
  Data? report;

  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
    load();
  }

  Future<void> load({int? target, Data? change}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
      report = null;
    });
    final selected = target ?? year;
    try {
      if (session != widget.api.sessionId) throw SessionExpired();
      final Data response = await widget.api.call(
        change == null && selected != null ? '$_path?year=$selected' : _path,
        change,
      );
      if (!mounted) return;
      if (session != widget.api.sessionId) throw SessionExpired();
      if (year == null)
        chosen = DateTime.parse(response['asOf']).toUtc().month - 1;
      year = response['year'];
      report = response;
    } catch (e) {
      if (!mounted) return;
      if (e is SessionExpired || session != widget.api.sessionId) {
        Navigator.pop(context, true);
        return;
      }
      error = e is String
          ? e
          : 'Budget indisponible. Vérifiez l’état du registre avant toute nouvelle modification.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit(Data row) async {
    final amount = await showDialog<int>(
      context: context,
      builder: (_) =>
          _EditTarget(label: '${months[chosen]} $year', amount: row['amount']),
    );
    if (!mounted || amount == null) return;
    await load(
      change: {
        'month': row['month'],
        'version': row['version'],
        'amount': amount,
      },
    );
  }

  Widget detail(Data row) {
    final int amount = row['amount'];
    final int earned = row['earned'];
    final int? delta = row['delta'];
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          bold('${months[chosen]} $year', 19),
          gap,
          bold('${money(earned)} CFA', 24, green),
          txt("Commissions sur ${row['count']} versement(s)", 14, muted),
          space,
          if (delta == null)
            txt('Aucun objectif défini.')
          else ...[
            txt('Objectif · ${money(amount)} CFA'),
            gap,
            LinearProgressIndicator(
              value: (earned / amount).clamp(0.0, 1.0),
              minHeight: 8,
              semanticsLabel: 'Progression vers l’objectif',
              backgroundColor: line,
              color: green,
            ),
            gap,
            bold(
              delta == 0
                  ? 'Objectif atteint'
                  : delta < 0
                  ? '${money(-delta)} CFA sous l’objectif'
                  : '${money(delta)} CFA au-dessus de l’objectif',
              15,
              delta < 0 ? ink : green,
            ),
          ],
          if (row['updated'] != null) ...[
            gap,
            txt(
              "Révision ${row['version']} · ${dateStr(row['updated'])} GMT",
              13,
              muted,
            ),
          ],
          space,
          if (row['editable'])
            button(
              amount == 0 ? 'Fixer un objectif' : 'Modifier l’objectif',
              () => edit(row),
              icon: Icons.edit_outlined,
            )
          else
            badge(
              'Mois clôturé',
              bg: paper,
              fg: muted,
              icon: Icons.lock_outline,
            ),
        ],
      ),
    );
  }

  Widget timeline(List rows) => panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        bold('Suivi mensuel', 17),
        gap,
        for (int index = 0; index < rows.length; index++)
          Material(
            color: index == chosen ? mint : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            child: ListTile(
              selected: index == chosen,
              selectedColor: green,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              title: Text(months[index]),
              subtitle: Text("${money(rows[index]['earned'])} CFA"),
              trailing: Icon(
                rows[index]['delta'] == null
                    ? Icons.remove
                    : rows[index]['delta'] < 0
                    ? Icons.timelapse
                    : Icons.check_circle_outline,
                semanticLabel: rows[index]['delta'] == null
                    ? 'Sans objectif'
                    : rows[index]['delta'] < 0
                    ? 'Sous l’objectif'
                    : 'Objectif atteint',
              ),
              onTap: () => setState(() => chosen = index),
            ),
          ),
      ],
    ),
    padding: 12,
  );

  @override
  Widget build(BuildContext context) {
    final d = report;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1000),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(child: bold('Budget des commissions', 21)),
                IconButton(
                  tooltip: 'Actualiser',
                  onPressed: busy ? null : () => load(),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            gap,
            txt(
              'Montants en francs CFA, au mois de confirmation du versement. Les objectifs ne modifient ni les tarifs ni les paiements.',
              14,
              muted,
            ),
            space,
            if (busy) const LinearProgressIndicator(),
            if (error != null) ...[
              txt(error!),
              TextButton(
                onPressed: () => load(),
                child: const Text('Actualiser le budget'),
              ),
            ],
            if (d != null) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    tooltip: 'Année précédente',
                    onPressed: year! > 2000
                        ? () => load(target: year! - 1)
                        : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  bold('$year', 21),
                  IconButton(
                    tooltip: 'Année suivante',
                    onPressed: year! < 2099
                        ? () => load(target: year! + 1)
                        : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
              panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    txt('Commissions enregistrées', 14, mint),
                    bold("${money(d['earned'])} CFA", 24, Colors.white),
                    gap,
                    txt(
                      "Objectifs cumulés · ${money(d['planned'])} CFA",
                      14,
                      Colors.white,
                    ),
                  ],
                ),
                color: green,
                edge: green,
              ),
              space,
              LayoutBuilder(
                builder: (context, c) {
                  final selected = detail(d['items'][chosen]);
                  if (c.maxWidth < 740)
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          spacing: 5,
                          runSpacing: 3,
                          children: [
                            for (int i = 0; i < months.length; i++)
                              ChoiceChip(
                                label: Text(months[i]),
                                selected: i == chosen,
                                onSelected: (_) => setState(() => chosen = i),
                              ),
                          ],
                        ),
                        space,
                        selected,
                      ],
                    );
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: timeline(d['items'])),
                      space,
                      Expanded(child: selected),
                    ],
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EditTarget extends StatefulWidget {
  const _EditTarget({required this.label, required this.amount});
  final String label;
  final int amount;
  @override
  State<_EditTarget> createState() => _Edit();
}

class _Edit extends State<_EditTarget> {
  late int? amount = widget.amount;
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.label),
    scrollable: true,
    content: TextFormField(
      autofocus: true,
      initialValue: widget.amount == 0 ? '' : '${widget.amount}',
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      maxLength: 12,
      decoration: InputDecoration(
        labelText: 'Objectif en F CFA',
        helperText: widget.amount > 0
            ? 'Saisissez 0 pour désactiver cet objectif.'
            : 'Montant entier positif.',
        helperMaxLines: 3,
      ),
      onChanged: (value) => setState(() => amount = int.tryParse(value)),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      FilledButton(
        onPressed: amount == null || amount == widget.amount
            ? null
            : () => Navigator.pop(context, amount),
        child: Text(
          amount == 0 && widget.amount > 0 ? 'Désactiver' : 'Enregistrer',
        ),
      ),
    ],
  );
}
