import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../network.dart';
import '../../ui.dart';

class StudyGoals extends StatefulWidget {
  const StudyGoals({super.key, required this.api, required this.parent});
  final Api api;
  final bool parent;

  @override
  State<StudyGoals> createState() => _StudyGoalsState();
}

const _root = 'me/study-goals';
const _fields = {
  'objective': 'Objectif du mois',
  'chapter': 'Chapitre étudié',
  'skill': 'Compétence visée',
};
const _choices = {
  'level': ['À travailler', 'En cours', 'Acquis'],
  'exam': ['Aucun', 'CEPE', 'BEPC', 'Baccalauréat', 'Contrôle', 'Concours'],
};
const _instructions = {
  'share':
      'Ce répétiteur pourra consulter et renseigner ce bilan pendant le mois choisi et sa préparation. Vous pourrez retirer votre accord à tout moment. Un fichier déjà enregistré restera chez son destinataire.',
  'revoke':
      'Le répétiteur ne pourra plus lire ni modifier ce bilan. La demande de cours éventuelle sera fermée. Les fichiers déjà exportés resteront accessibles à leurs détenteurs.',
  'export':
      'Le fichier contient les objectifs pédagogiques de cet élève. Enregistrez-le dans un dossier privé.',
  'ask':
      'Le répétiteur verra votre demande dans ce bilan. Il faudra ensuite choisir une séance et la réserver séparément. Aucun paiement maintenant.',
  'withdraw': 'Votre demande de séance supplémentaire sera retirée.',
  'accept':
      'La famille sera invitée à réserver séparément. Aucun créneau ne sera bloqué.',
  'decline':
      'La famille verra que vous êtes indisponible pour une séance supplémentaire ce mois-ci.',
};

String _label(String month) {
  final parts = month.split('-');
  return '${parts.last}/${parts.first}';
}

class _StudyGoalsState extends State<StudyGoals> {
  late final String session;
  String? month, error;
  Data? report;
  int page = 1;
  bool busy = false;
  bool get parent => widget.parent;
  bool get editable => report?['editable'] == true;

  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
    refresh();
  }

  void checkSession() {
    if (session != widget.api.sessionId) throw SessionExpired();
  }

  Future<void> refresh({
    String? period,
    int? number,
    Data? row,
    Data? command,
  }) async {
    if (busy) return;
    setState(() {
      error = null;
      busy = true;
      month = period ?? month;
      page = number ?? page;
      report = null;
    });
    try {
      checkSession();
      if (row != null && command != null) {
        final Data response = await widget.api.call('$_root/${row['lesson']}', {
          'month': month,
          'version': row['version'],
          ...command,
        });
        if (!mounted) return;
        checkSession();
        if (command['action'] == 'export') {
          await FilePicker.platform.saveFile(
            fileName: 'bilan-$month.csv',
            bytes: utf8.encode(response['csv']),
          );
          if (!mounted) return;
          checkSession();
        }
      }
      final Data result = await widget.api.call(
        '$_root?page=$page${month == null ? "" : "&month=$month"}',
      );
      if (!mounted) return;
      checkSession();
      report = result;
      page = result['page'];
      month = result['month'];
    } on SessionExpired {
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      error = e is String
          ? e
          : 'Bilan indisponible. Vérifiez votre connexion et actualisez.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> request(Data row, String action, String label) async {
    var allowExport = false;
    final command = await showDialog<Data>(
      context: context,
      builder: (context) {
        final title =
            '${row['learner']} · ${row['subject']} · ${_label(month!)}';
        if (action == 'update')
          return _EditGoal(title: title, fields: row['fields']);
        return StatefulBuilder(
          builder: (context, update) => AlertDialog(
            scrollable: true,
            title: Text(label),
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                bold(title),
                if (parent) txt(row['tutor'], 14, green),
                space,
                txt(_instructions[action]!),
                if (action == 'share')
                  CheckboxListTile(
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Autoriser aussi le répétiteur à exporter le bilan',
                    ),
                    value: allowExport,
                    onChanged: (v) => update(() => allowExport = v == true),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Annuler'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, <String, dynamic>{
                  'action': action,
                  if (action == 'share') 'allowExport': allowExport,
                }),
                child: const Text('Confirmer'),
              ),
            ],
          ),
        );
      },
    );
    if (mounted && command != null) await refresh(row: row, command: command);
  }

  Widget card(Data row) {
    final Data? fields = row['fields'];
    final bool shared = row['shared'];
    Widget action(String key, String label, {bool primary = false}) => button(
      label,
      busy ? null : () => request(row, key, label),
      secondary: !primary,
      icon: key == 'export' ? Icons.download_outlined : null,
    );
    final extra = switch (row['extra']) {
      'pending' => 'Séance supplémentaire demandée',
      'accepted' =>
        'Séance supplémentaire acceptée. La réservation reste à faire.',
      'declined' => 'Répétiteur indisponible pour une séance supplémentaire.',
      _ => null,
    };
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          bold('${row['learner']} · ${row['subject']}', 18),
          if (parent) txt(row['tutor'], 14, muted),
          gap,
          badge(
            !editable
                ? 'Mois clos'
                : shared
                ? 'Bilan partagé'
                : 'Accès privé',
            icon: editable && shared
                ? Icons.people_outline
                : Icons.lock_outline,
            bg: editable && shared ? mint : paper,
          ),
          space,
          if (fields != null) ...[
            for (final entry in _fields.entries) ...[
              txt(entry.value, 13, muted),
              bold(fields[entry.key]),
              gap,
            ],
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                badge(fields['level'], bg: paper),
                if (fields['exam'] != 'Aucun')
                  badge(fields['exam'], bg: warm, fg: ink),
              ],
            ),
          ] else if (shared)
            txt(
              parent
                  ? 'En attente du bilan du répétiteur.'
                  : 'Renseignez les objectifs avec la famille.',
            )
          else
            txt('Ce bilan est réservé à la famille.'),
          if (shared && editable) ...[
            gap,
            txt(
              row['exportAllowed'] == true
                  ? 'Export autorisé pour le répétiteur.'
                  : 'Export réservé à la famille.',
              13,
              muted,
            ),
          ],
          if (extra != null) ...[space, bold(extra, 15, green)],
          space,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!parent && shared && editable)
                action(
                  'update',
                  fields == null ? 'Créer le bilan' : 'Modifier le bilan',
                  primary: true,
                ),
              if (parent && !shared && editable)
                action('share', 'Partager ce mois', primary: true),
              if (shared && fields != null && editable) ...[
                if (parent && extra == null)
                  action('ask', 'Demander une séance', primary: true),
                if (row['extra'] == 'pending')
                  if (parent)
                    action('withdraw', 'Retirer la demande')
                  else ...[
                    action('accept', 'Accepter la demande'),
                    action('decline', 'Décliner'),
                  ],
              ],
              if (row['canExport'] == true)
                action('export', 'Exporter le bilan CSV'),
              if (parent && shared) action('revoke', 'Retirer le partage'),
            ],
          ),
        ],
      ),
      padding: 16,
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = List<Data>.from(report?['items'] ?? []);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1000),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(child: bold('Objectifs mensuels', 22)),
                IconButton(
                  tooltip: 'Actualiser',
                  icon: const Icon(Icons.refresh),
                  onPressed: busy ? null : () => refresh(),
                ),
              ],
            ),
            gap,
            txt(
              parent
                  ? 'Après un premier cours terminé, choisissez avec qui partager chaque bilan. Le partage prend fin à la clôture du mois.'
                  : 'Les familles autorisent le suivi par matière et par mois. Une séance supplémentaire se réserve séparément.',
              14,
              muted,
            ),
            space,
            if (busy)
              const LinearProgressIndicator()
            else if (error != null) ...[
              txt(error!),
              gap,
              button('Actualiser les bilans', () => refresh()),
              if (month != null)
                TextButton(
                  onPressed: () {
                    month = null;
                    refresh(number: 1);
                  },
                  child: const Text('Revenir au mois en cours'),
                ),
            ] else if (report != null) ...[
              Wrap(
                spacing: 8,
                children: [
                  for (final String m in report!['months'])
                    ChoiceChip(
                      label: Text(_label(m)),
                      selected: m == month,
                      onSelected: (_) => refresh(period: m, number: 1),
                    ),
                ],
              ),
              space,
              if (rows.isEmpty)
                panel(
                  txt(
                    parent
                        ? 'Aucun suivi disponible ce mois.'
                        : 'Aucun bilan partagé pour ce mois.',
                  ),
                )
              else
                LayoutBuilder(
                  builder: (context, box) => Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final row in rows)
                        SizedBox(
                          width: box.maxWidth > 720
                              ? (box.maxWidth - 12) / 2
                              : box.maxWidth,
                          child: card(row),
                        ),
                    ],
                  ),
                ),
              if (report!['pages'] > 1)
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      tooltip: 'Page précédente',
                      icon: const Icon(Icons.chevron_left),
                      onPressed: page > 1
                          ? () => refresh(number: page - 1)
                          : null,
                    ),
                    txt('$page / ${report!['pages']}'),
                    IconButton(
                      tooltip: 'Page suivante',
                      icon: const Icon(Icons.chevron_right),
                      onPressed: page < report!['pages']
                          ? () => refresh(number: page + 1)
                          : null,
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

class _EditGoal extends StatefulWidget {
  const _EditGoal({required this.title, this.fields});
  final String title;
  final Data? fields;
  @override
  State<_EditGoal> createState() => _EditGoalState();
}

class _EditGoalState extends State<_EditGoal> {
  final form = GlobalKey<FormState>();
  final Data payload = {'action': 'update'};
  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.title),
    content: Form(
      key: form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          txt(
            'Indiquez uniquement des éléments pédagogiques. Évitez noms, coordonnées ou données de santé.',
            13,
            muted,
          ),
          space,
          for (final entry in _fields.entries)
            TextFormField(
              initialValue: widget.fields?[entry.key],
              maxLength: 140,
              maxLines: 2,
              decoration: InputDecoration(labelText: entry.value),
              validator: (s) =>
                  s == null || s.trim().isEmpty ? 'Champ obligatoire' : null,
              onSaved: (s) => payload[entry.key] = s!.trim(),
            ),
          for (final entry in _choices.entries) ...[
            gap,
            DropdownButtonFormField<String>(
              initialValue: widget.fields?[entry.key] ?? entry.value.first,
              decoration: InputDecoration(
                labelText: entry.key == 'level' ? 'Maîtrise' : 'Examen préparé',
              ),
              isExpanded: true,
              items: [
                for (final option in entry.value)
                  DropdownMenuItem(value: option, child: Text(option)),
              ],
              onChanged: (_) {},
              onSaved: (s) => payload[entry.key] = s,
            ),
          ],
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
          if (!form.currentState!.validate()) return;
          form.currentState!.save();
          Navigator.pop(context, payload);
        },
        child: const Text('Enregistrer'),
      ),
    ],
  );
}
