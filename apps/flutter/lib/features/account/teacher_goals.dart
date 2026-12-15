import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../network.dart';
import '../../ui.dart';

class TeacherGoals extends StatefulWidget {
  final Api api;
  const TeacherGoals({super.key, required this.api});
  @override
  State<TeacherGoals> createState() => _Goals();
}

class _Goals extends State<TeacherGoals> {
  static const path = 'me/teacher-goals';
  static const metrics = {
    'attendance': (
      'Assiduité',
      'Séances démarrées avec le code du parent parmi les séances acceptées dont l’heure est passée, hors annulations du parent.',
    ),
    'punctuality': (
      'Ponctualité',
      'Arrivées déclarées avant ou à l’heure du cours parmi les arrivées déclarées. Aucune preuve de position.',
    ),
    'response': (
      'Réponse',
      'Acceptations, refus et contre-propositions parmi les demandes du mois avec réponse ou arrivées à échéance, hors retraits sans réponse du parent.',
    ),
    'retention': (
      'Fidélisation',
      'Familles avec au moins un cours terminé ce mois-ci parmi celles du mois précédent.',
    ),
  };
  late final String session;
  bool busy = false;
  String? error, month;
  Data? data;

  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
    load();
  }

  Future<void> load({String? label, Data? body}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
      data = null;
    });
    final key = label ?? month;
    try {
      if (session != widget.api.sessionId) throw SessionExpired();
      final Data result = await widget.api.call(
        body == null && key != null ? '$path?month=$key' : path,
        body,
      );
      if (!mounted) return;
      if (session != widget.api.sessionId) throw SessionExpired();
      month = result['month'];
      data = result;
    } catch (e) {
      if (!mounted) return;
      if (e is SessionExpired || session != widget.api.sessionId) {
        Navigator.pop(context, true);
        return;
      }
      error = e is String
          ? e
          : 'Bilan indisponible. Vérifiez les données avant de réessayer.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String shift(int months) {
    final date = DateTime.parse('$month-01');
    final d = DateTime.utc(date.year, date.month + months);
    return '${d.year}-${two(d.month)}';
  }

  Future<void> edit(Data d) async {
    final body = await showDialog<Data>(
      context: context,
      builder: (_) => _GoalForm(d: d),
    );
    if (body != null && mounted) await load(body: body);
  }

  Widget amount(String title, int value) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Wrap(
      spacing: 10,
      alignment: WrapAlignment.spaceBetween,
      children: [txt(title, 14, muted), bold('${money(value)} CFA', 15)],
    ),
  );

  Widget moneyPanel(Data d) {
    final int goal = d['goal'], result = d['result'];
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          txt('Résultat après frais déclarés', 14, muted),
          bold('${money(result)} CFA', 24, result < 0 ? ink : green),
          gap,
          if (goal > 0) ...[
            LinearProgressIndicator(
              value: (result / goal).clamp(0.0, 1.0),
              semanticsLabel: 'Progression vers votre objectif',
              minHeight: 8,
              color: green,
              backgroundColor: line,
            ),
            gap,
            txt(
              result >= goal
                  ? 'Objectif atteint'
                  : "Reste à gagner · ${money(goal - result)} CFA",
              14,
            ),
            space,
            amount('Objectif', goal),
          ] else ...[
            txt('Aucun objectif défini.', 14),
            space,
          ],
          amount('Versements confirmés', d['paid']),
          amount('Commissions déjà déduites', d['commission']),
          amount('Frais personnels', d['costs']),
          button('Objectif et frais', () => edit(d), icon: Icons.edit_outlined),
        ],
      ),
      padding: 16,
    );
  }

  Widget metric(String key, Data row) {
    final int total = row['total'], value = row['value'];
    final labels = metrics[key]!;
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          bold(labels.$1),
          gap,
          if (total == 0)
            txt('Données insuffisantes', 14, muted)
          else ...[
            bold(
              '${(value / total * 100).round()} % · $value sur $total',
              18,
              green,
            ),
            gap,
            LinearProgressIndicator(
              value: value / total,
              color: green,
              backgroundColor: line,
            ),
          ],
          gap,
          txt(labels.$2, 14, muted),
        ],
      ),
      padding: 16,
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 880),
        child: ListView(
          key: ValueKey(month),
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(child: bold('Mon bilan personnel', 20)),
                IconButton(
                  tooltip: 'Actualiser',
                  onPressed: busy ? null : () => load(),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            gap,
            txt(
              'Les versements vérifiés sont comptés au mois de leur enregistrement. Les frais sont vos propres estimations. Ce bilan reste privé et indicatif.',
              14,
              muted,
            ),
            space,
            if (busy) const LinearProgressIndicator(),
            if (error != null) ...[
              txt(error!),
              TextButton(
                onPressed: () => load(),
                child: const Text('Réessayer'),
              ),
            ],
            if (d != null) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    tooltip: 'Mois précédent',
                    onPressed: month == '2000-01'
                        ? null
                        : () => load(label: shift(-1)),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Flexible(
                    child: bold(month!.split('-').reversed.join('/'), 18),
                  ),
                  IconButton(
                    tooltip: 'Mois suivant',
                    onPressed: month == '2099-12'
                        ? null
                        : () => load(label: shift(1)),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
              moneyPanel(d),
              space,
              bold('Activité du mois', 18),
              gap,
              txt(
                'Heure d’Abidjan. Les taux évoluent avec les séances et les demandes.',
                14,
                muted,
              ),
              space,
              LayoutBuilder(
                builder: (ctx, c) => Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final key in metrics.keys)
                      SizedBox(
                        width: c.maxWidth >= 650
                            ? (c.maxWidth - 12) / 2
                            : c.maxWidth,
                        child: metric(key, d[key]),
                      ),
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

class _GoalForm extends StatefulWidget {
  final Data d;
  const _GoalForm({required this.d});
  @override
  State<_GoalForm> createState() => _Form();
}

class _Form extends State<_GoalForm> {
  final key = GlobalKey<FormState>();
  late final Data values = {
    for (final field in ['month', 'version', 'goal', 'costs'])
      field: widget.d[field],
  };
  Widget field(String name, String label) => TextFormField(
    initialValue: '${values[name]}',
    keyboardType: TextInputType.number,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    decoration: InputDecoration(labelText: label, suffixText: 'F CFA'),
    validator: (s) {
      final n = int.tryParse(s ?? '');
      if (n == null || n < 0 || n > 1000000000) return 'De 0 à 1 milliard';
      return null;
    },
    onSaved: (s) => values[name] = int.parse(s!),
  );
  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text("Bilan de ${values['month']}"),
    content: Form(
      key: key,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          txt(
            'Visez un résultat après frais. Saisissez 0 pour retirer l’objectif. N’incluez pas les commissions dans vos frais.',
            14,
            muted,
          ),
          space,
          field('goal', 'Objectif'),
          space,
          field('costs', 'Frais personnels'),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      FilledButton(
        onPressed: () {
          if (!key.currentState!.validate()) return;
          key.currentState!.save();
          Navigator.pop<Data>(context, values);
        },
        child: const Text('Enregistrer'),
      ),
    ],
  );
}
