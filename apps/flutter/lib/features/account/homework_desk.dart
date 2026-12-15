import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

const _labels = {
  'all': 'Toutes les séances',
  'pending': 'À faire',
  'late': 'En retard',
  'done': 'À corriger',
  'corrected': 'Corrigés',
  'available': 'Sans devoir',
};
String _day(String value) => value.split('-').reversed.join('/');

class HomeworkDesk extends StatefulWidget {
  final Api api;
  final bool parent;
  const HomeworkDesk({super.key, required this.api, required this.parent});
  @override
  State<HomeworkDesk> createState() => _HomeworkState();
}

class _HomeworkState extends State<HomeworkDesk> {
  final scroll = ScrollController();
  String filter = 'all';
  bool busy = false;
  String? error;
  Data? result;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  Future<void> load({int page = 1, String? id, Data? payload}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
      result = null;
    });
    try {
      if (payload != null) {
        await widget.api.call('me/homework/$id', payload);
        if (!mounted) return;
        filter = 'all';
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Devoir mis à jour')));
      }
      final data =
          await widget.api.call('me/homework?filter=$filter&page=$page')
              as Data;
      if (mounted) result = data;
    } on SessionExpired {
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      error = e is String
          ? e
          : 'Connexion interrompue. Actualisez le suivi avant de réessayer.';
    } finally {
      if (mounted) {
        if (scroll.hasClients) scroll.jumpTo(0);
        setState(() => busy = false);
      }
    }
  }

  Future<void> change(Data item, String action, String title) async {
    final session = widget.api.sessionId;
    final today = DateTime.parse(result!['today']);
    DateTime due =
        DateTime.tryParse(item['due'] ?? '') ??
        today.add(const Duration(days: 7));
    if (due.isBefore(today)) due = today;
    String value = action == 'assign' ? item['exercise'] : '';
    final payload = await showDialog<Data>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                bold(item['subject']),
                gap,
                if (action == 'assign')
                  TextButton.icon(
                    onPressed: () async {
                      final date = await showDatePicker(
                        context: ctx,
                        initialDate: due,
                        firstDate: today,
                        lastDate: today.add(const Duration(days: 365)),
                      );
                      if (date != null && ctx.mounted) update(() => due = date);
                    },
                    icon: const Icon(Icons.event),
                    label: Text(
                      'Pour le ${_day(due.toIso8601String().substring(0, 10))}',
                    ),
                  ),
                if (action != 'assign') txt(item['exercise']),
                if (action == 'correct' && item['answer'] != '')
                  txt(item['answer'], 14, muted),
                space,
                TextFormField(
                  initialValue: value,
                  maxLength: 1200,
                  minLines: 3,
                  maxLines: 6,
                  decoration: InputDecoration(
                    labelText: switch (action) {
                      'assign' => 'Consigne',
                      'correct' => 'Correction',
                      _ => 'Réponse facultative',
                    },
                    helperText: 'Sans coordonnées personnelles',
                    helperMaxLines: 3,
                  ),
                  onChanged: (v) => update(() => value = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: action != 'done' && value.trim().isEmpty
                  ? null
                  : () => Navigator.pop(ctx, <String, dynamic>{
                      'action': action,
                      'version': item['version'],
                      'text': value.trim(),
                      if (action == 'assign')
                        'due': due.toIso8601String().substring(0, 10),
                    }),
              child: const Text('Envoyer'),
            ),
          ],
        ),
      ),
    );
    if (mounted && payload != null && session == widget.api.sessionId)
      await load(id: item['id'], payload: payload);
  }

  Widget card(Data item) {
    final state = item['state'];
    final (action, label) = switch ((widget.parent, state)) {
      (false, 'available') => ('assign', 'Donner un devoir'),
      (false, 'pending') => ('assign', 'Modifier le devoir'),
      (true, 'pending') => ('done', 'Marquer comme fait'),
      (false, 'done') => ('correct', 'Corriger'),
      _ => ('', ''),
    };
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              badge(_labels[state]!),
              if (item['late'] == true) badge('En retard', bg: warm, fg: ink),
              if (item['submittedLate'] == true)
                badge('Remis en retard', bg: warm, fg: ink),
            ],
          ),
          gap,
          bold(item['subject'], 19),
          txt("${item['learner']} · ${dateStr(item['start'])}", 14, muted),
          if (item['due'] != null) ...[
            space,
            bold('À rendre le ${_day(item['due'])}', 15, green),
            txt(item['exercise']),
          ],
          if (item['submitted'] != null) ...[
            space,
            bold('Remis le ${_day(item['submitted'])}'),
            if (item['answer'] != '') txt(item['answer']),
          ],
          if (item['feedback'] != null) ...[
            space,
            bold('Correction', 16, green),
            txt(item['feedback']),
          ],
          if (action != '') ...[
            space,
            button(label, () => change(item, action, label)),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = result;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 830),
        child: RefreshIndicator(
          onRefresh: load,
          child: ListView(
            controller: scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                children: [
                  Expanded(child: bold('Suivi des devoirs', 22)),
                  IconButton(
                    onPressed: busy ? null : load,
                    tooltip: 'Actualiser',
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              txt(
                widget.parent
                    ? 'Confirmez la réalisation du devoir pour recevoir la correction.'
                    : 'Associez un devoir à une séance terminée, puis corrigez le travail remis.',
                14,
                muted,
              ),
              space,
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final entry in _labels.entries)
                    if (entry.key != 'available' || !widget.parent)
                      ChoiceChip(
                        label: Text(
                          widget.parent && entry.key == 'all'
                              ? 'Tous les devoirs'
                              : entry.value,
                        ),
                        selected: filter == entry.key,
                        onSelected: busy
                            ? null
                            : (_) {
                                filter = entry.key;
                                load();
                              },
                      ),
                ],
              ),
              space,
              if (busy) const LinearProgressIndicator(),
              if (error != null) ...[
                Semantics(liveRegion: true, child: txt(error!)),
                gap,
                button('Réessayer', load),
              ],
              if (data != null) ...[
                txt('Mis à jour le ${dateStr(data["updated"])}', 13, muted),
                space,
                if (data['items'].isEmpty)
                  panel(
                    txt(
                      filter != 'all'
                          ? 'Aucun résultat pour ce filtre.'
                          : widget.parent
                          ? 'Aucun devoir à afficher pour le moment.'
                          : 'Aucune séance terminée à afficher.',
                    ),
                  ),
                for (final row in data['items']) ...[card(row), space],
                if (data['pages'] > 1)
                  Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      IconButton(
                        tooltip: 'Page précédente',
                        onPressed: data['page'] > 1
                            ? () => load(page: data['page'] - 1)
                            : null,
                        icon: const Icon(Icons.arrow_back),
                      ),
                      txt('${data["page"]} / ${data["pages"]}'),
                      IconButton(
                        tooltip: 'Page suivante',
                        onPressed: data['page'] < data['pages']
                            ? () => load(page: data['page'] + 1)
                            : null,
                        icon: const Icon(Icons.arrow_forward),
                      ),
                    ],
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
