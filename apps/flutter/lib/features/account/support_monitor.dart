import 'package:flutter/material.dart';

import '../../network.dart';
import '../../ui.dart';

const _root = 'admin/support-monitor';
const _queues = {
  'active': 'En traitement',
  'priority': 'Prioritaires',
  'waiting': 'À attribuer',
  'old': 'Depuis 24 h',
  'closed': 'Clôturés',
};
const _reasons = {
  'load': 'Répartition de la charge',
  'handoff': 'Relève',
  'priority': 'Priorité',
  'conflict': 'Conflit d’intérêts',
};

String _elapsed(Data row, Data report) {
  final delta = DateTime.parse(
    report['asOf'],
  ).difference(DateTime.parse(row['created']));
  if (delta.inDays > 0) return '${delta.inDays} j ${delta.inHours % 24} h';
  if (delta.inHours > 0)
    return '${delta.inHours} h ${delta.inMinutes % 60} min';
  if (delta.inMinutes > 0) return '${delta.inMinutes} min';
  return 'moins d’une minute';
}

class SupportMonitor extends StatefulWidget {
  const SupportMonitor({super.key, required this.api});
  final Api api;

  @override
  State<SupportMonitor> createState() => _SupportMonitorState();
}

class _SupportMonitorState extends State<SupportMonitor> {
  late final String session;
  String queue = 'active';
  int page = 1;
  Data? report;
  String? problem;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
    load();
  }

  Future<Data> request(String route, [Data? body]) async {
    if (widget.api.sessionId != session) throw SessionExpired();
    final Data result = await widget.api.call(route, body);
    if (widget.api.sessionId != session) throw SessionExpired();
    return result;
  }

  void fail(Object error) {
    if (error is SessionExpired || session != widget.api.sessionId) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      report = null;
      problem = error is String ? error : 'Impossible de charger les dossiers.';
      busy = false;
    });
  }

  Future<void> load({String? filter, int? target}) async {
    if (busy) return;
    setState(() {
      queue = filter ?? queue;
      page = target ?? page;
      busy = true;
      report = null;
      problem = null;
    });
    try {
      final fresh = await request('$_root?queue=$queue&page=$page');
      if (!mounted) return;
      setState(() {
        report = fresh;
        page = fresh['page'];
        busy = false;
      });
    } catch (error) {
      if (mounted) fail(error);
    }
  }

  Future<void> assign(Data row) async {
    if (busy) return;
    setState(() => busy = true);
    final path = '$_root/${row["id"]}';
    try {
      int cursor = 1;
      while (mounted) {
        final agents = await request('$path/agents?page=$cursor');
        if (!mounted) return;
        if (agents['version'] != row['version']) {
          throw 'Le dossier a changé. Actualisez avant toute affectation.';
        }
        // L’animation s’arrête pendant la décision, les actions restent bloquées.
        final answer = await showDialog<Data>(
          context: context,
          builder: (_) => _Agents(row: row, agents: agents),
        );
        if (!mounted) return;
        if (answer == null) {
          setState(() => busy = false);
          return;
        }
        if (answer['page'] != null) {
          cursor = answer['page'];
          continue;
        }
        await request('$path/reassign', answer);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Affectation enregistrée.')),
        );
        setState(() => busy = false);
        await load();
        return;
      }
    } catch (error) {
      if (mounted) fail(error);
    }
  }

  Widget ticket(Data row, Data data) {
    final bool priority = row['priority'] && queue != 'closed';
    final String code = row['agent'];
    final String id = row['id'].toString().substring(0, 8).toUpperCase();
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              bold('${row["kind"]} · $id'),
              badge(row['state']),
              if (priority)
                badge(
                  'Prioritaire',
                  bg: warm,
                  fg: ink,
                  icon: Icons.flag_outlined,
                ),
            ],
          ),
          gap,
          txt('Ouvert le ${dateStr(row["created"])} GMT', 14, muted),
          if (queue != 'closed') ...[
            txt('Ancienneté · ${_elapsed(row, data)}', 14),
            gap,
            Wrap(
              spacing: 16,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                txt(
                  code.isEmpty ? 'Aucun agent habilité affecté' : 'Agent $code',
                  14,
                ),
                button(
                  code.isEmpty ? 'Attribuer' : 'Réaffecter',
                  busy ? null : () => assign(row),
                  secondary: code.isNotEmpty,
                ),
              ],
            ),
          ],
        ],
      ),
      edge: priority ? warm : line,
      padding: 16,
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = session == widget.api.sessionId ? report : null;
    return RefreshIndicator(
      onRefresh: load,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: bold('Dossiers d’assistance', 22)),
                    IconButton(
                      onPressed: busy ? null : load,
                      tooltip: 'Actualiser',
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
                txt(
                  'Les agents habilités traitent les demandes. Les messages et les coordonnées restent privés.',
                  14,
                  muted,
                ),
                space,
                if (busy && data == null) const LinearProgressIndicator(),
                if (problem != null) ...[
                  txt(problem!),
                  gap,
                  button('Réessayer', load),
                ],
                if (data != null) ...[
                  txt('Mis à jour le ${dateStr(data["asOf"])} GMT', 13, muted),
                  gap,
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final item in _queues.entries)
                        ChoiceChip(
                          selected: queue == item.key,
                          label: Text(
                            '${item.value} · ${data["counts"][item.key]}',
                          ),
                          onSelected: busy
                              ? null
                              : (_) => load(filter: item.key, target: 1),
                        ),
                    ],
                  ),
                  gap,
                  txt(
                    'Les dossiers liés à une séance en revue sont prioritaires. Le filtre de 24 h concerne les dossiers encore ouverts.',
                    13,
                    muted,
                  ),
                  space,
                  if (busy) const Text('Vérification du dossier…'),
                  if ((data['items'] as List).isEmpty)
                    panel(txt('Aucun dossier pour ce filtre.'), color: mint),
                  for (final row in data['items']) ...[ticket(row, data), gap],
                  if (data['pages'] > 1)
                    _Pages(
                      page: page,
                      pages: data['pages'],
                      go: busy ? null : (x) => load(target: x),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Pages extends StatelessWidget {
  const _Pages({required this.page, required this.pages, required this.go});
  final int page, pages;
  final ValueChanged<int>? go;
  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      IconButton(
        onPressed: page > 1 && go != null ? () => go!(page - 1) : null,
        tooltip: 'Page précédente',
        icon: const Icon(Icons.chevron_left),
      ),
      txt('$page / $pages'),
      IconButton(
        onPressed: page < pages && go != null ? () => go!(page + 1) : null,
        tooltip: 'Page suivante',
        icon: const Icon(Icons.chevron_right),
      ),
    ],
  );
}

class _Agents extends StatefulWidget {
  const _Agents({required this.row, required this.agents});
  final Data row, agents;
  @override
  State<_Agents> createState() => _AgentsState();
}

class _AgentsState extends State<_Agents> {
  String? agent, reason;

  @override
  Widget build(BuildContext context) {
    final agents = widget.agents;
    return AlertDialog(
      scrollable: true,
      title: const Text('Choisir un agent'),
      content: SizedBox(
        width: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if ((agents['items'] as List).isEmpty)
              txt('Aucun autre agent habilité pour ce dossier.')
            else ...[
              txt('Agents par nombre de dossiers en cours', 14, muted),
              for (final a in agents['items'])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  selected: agent == a['id'],
                  title: Text(a['code']),
                  subtitle: Text('En cours · ${a["workload"]}'),
                  trailing: Icon(
                    agent == a['id']
                        ? Icons.check_circle
                        : Icons.circle_outlined,
                  ),
                  onTap: () => setState(() => agent = a['id']),
                ),
              if (agents['pages'] > 1)
                _Pages(
                  page: agents['page'],
                  pages: agents['pages'],
                  go: (x) =>
                      Navigator.pop(context, <String, dynamic>{'page': x}),
                ),
              space,
              bold('Motif d’affectation'),
              gap,
              Wrap(
                spacing: 6,
                children: [
                  for (final option in _reasons.entries)
                    ChoiceChip(
                      label: Text(option.value),
                      selected: reason == option.key,
                      onSelected: (_) => setState(() => reason = option.key),
                    ),
                ],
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
          onPressed: agent == null || reason == null
              ? null
              : () => Navigator.pop(context, <String, dynamic>{
                  'agent': agent,
                  'reason': reason,
                  'version': widget.row['version'],
                }),
          child: const Text('Confirmer'),
        ),
      ],
    );
  }
}
