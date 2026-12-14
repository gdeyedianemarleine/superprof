import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

class OperationsPanel extends StatefulWidget {
  const OperationsPanel({super.key, required this.api, this.onExpired});
  final Api api;
  final VoidCallback? onExpired;
  @override
  State<OperationsPanel> createState() => _OperationsPanelState();
}

class _OperationsPanelState extends State<OperationsPanel> {
  bool journal = false, working = false, truncated = false;
  String? error, agent, operation, day;
  List rows = [], agents = [], operations = [];
  String get auditUrl {
    final query = <String, String>{
      if (day != null) 'date': day!,
      if (agent != null) 'agent': agent!,
      if (operation != null) 'operation': operation!,
    };
    return Uri(
      path: 'admin/audit',
      queryParameters: query.isEmpty ? null : query,
    ).toString();
  }

  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh({Data? update}) async {
    if (working) return;
    final session = widget.api.sessionId;
    bool alive() => mounted && widget.api.sessionId == session;
    setState(() {
      working = true;
      error = null;
      rows = [];
    });
    try {
      if (update != null) {
        await widget.api.call("admin/subjects/${update['id']}", {
          'active': !update['active'],
          'version': update['version'],
        });
        if (!alive()) return;
      }
      final response = await widget.api.call(
        journal ? auditUrl : 'admin/subjects',
      );
      if (!alive()) return;
      if (journal) {
        rows = response['items'];
        agents = response['agents'];
        operations = response['operations'];
        truncated = response['truncated'];
      } else {
        rows = response;
      }
    } on SessionExpired {
      if (mounted) {
        error = 'Session terminée. Reconnectez-vous.';
        widget.onExpired?.call();
      }
    } catch (_) {
      if (alive())
        error = update == null
            ? 'Chargement impossible. Vérifiez votre connexion.'
            : 'Modification non confirmée. Actualisez pour vérifier l’état de la matière.';
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> toggle(Data item) async {
    final active = item['active'] as bool;
    final verb = active ? 'Désactiver' : 'Réactiver';
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: bold("$verb ${item['title']} ?", 20),
        content: txt(
          active
              ? 'La matière disparaîtra des recherches et des nouvelles offres. Les réservations existantes seront conservées.'
              : 'La matière sera de nouveau disponible pour les offres et recherches.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler'),
          ),
          button('Confirmer', () => Navigator.pop(ctx, true)),
        ],
      ),
    );
    if (confirm == true && mounted) await refresh(update: item);
  }

  Widget subjectCard(Data item) {
    final active = item['active'] as bool;
    return panel(
      Wrap(
        spacing: 16,
        runSpacing: 12,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              bold(item['title'], 18),
              gap,
              badge(
                active ? 'Active' : 'Inactive',
                bg: active ? mint : paper,
                fg: active ? green : muted,
              ),
            ],
          ),
          button(
            active ? 'Désactiver' : 'Réactiver',
            () => toggle(item),
            secondary: true,
          ),
        ],
      ),
      padding: 16,
    );
  }

  Widget eventCard(Data row) {
    final d = DateTime.parse(row['created']).toUtc();
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          bold(row['operation']),
          gap,
          txt(
            "${row['agent']} · ${two(d.day)}/${two(d.month)}/${d.year} à ${two(d.hour)} h ${two(d.minute)}",
            14,
            muted,
          ),
        ],
      ),
      padding: 16,
    );
  }

  Widget selector(
    String label,
    String? value,
    Map<String, String> values,
    ValueChanged<String?> apply,
  ) {
    return DropdownButtonFormField<String>(
      key: ValueKey((label, value)),
      initialValue: values.containsKey(value) ? value : '',
      decoration: InputDecoration(labelText: label),
      isExpanded: true,
      items: [
        const DropdownMenuItem(value: '', child: Text('Tous les choix')),
        for (final entry in values.entries)
          DropdownMenuItem(
            value: entry.key,
            child: Text(entry.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: working
          ? null
          : (v) {
              apply(v == '' ? null : v);
              refresh();
            },
    );
  }

  Future<void> dateFilter() async {
    final today = DateTime.now().toUtc();
    final d = await showDatePicker(
      context: context,
      initialDate: day == null ? today : DateTime.parse(day!),
      firstDate: DateTime(2000),
      lastDate: today,
      helpText: 'Jour à Abidjan',
      confirmText: 'Filtrer',
      cancelText: 'Annuler',
    );
    if (d == null || !mounted) return;
    day = '${d.year}-${two(d.month)}-${two(d.day)}';
    await refresh();
  }

  Widget filters() => panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        selector('Agent', agent, {
          for (final a in agents) a['id']: a['name'],
        }, (v) => agent = v),
        space,
        selector('Opération', operation, {
          for (final op in operations) op: op,
        }, (v) => operation = v),
        gap,
        Wrap(
          spacing: 12,
          children: [
            button(
              day ?? 'Toutes les dates',
              working ? null : dateFilter,
              secondary: true,
              icon: Icons.calendar_today_outlined,
            ),
            TextButton(
              onPressed: working
                  ? null
                  : () {
                      day = agent = operation = null;
                      refresh();
                    },
              child: const Text('Réinitialiser'),
            ),
          ],
        ),
      ],
    ),
    padding: 16,
  );
  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(child: bold('Administration', 24)),
                IconButton(
                  tooltip: 'Actualiser',
                  onPressed: working ? null : () => refresh(),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            space,
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final isLog in [false, true])
                  button(
                    isLog ? 'Journal' : 'Catalogue',
                    working
                        ? null
                        : () {
                            if (isLog == journal) return;
                            journal = isLog;
                            refresh();
                          },
                    secondary: journal != isLog,
                  ),
              ],
            ),
            space,
            txt(
              journal
                  ? 'Interventions du personnel · heure d’Abidjan'
                  : 'Gérez les matières disponibles pour les nouvelles offres.',
              14,
              muted,
            ),
            space,
            if (journal) ...[filters(), space],
            if (working)
              const LinearProgressIndicator()
            else if (error != null) ...[
              Semantics(
                liveRegion: true,
                child: txt(error!, 15, const Color(0xffa12a34)),
              ),
              gap,
              button('Réessayer', () => refresh()),
            ] else if (rows.isEmpty)
              txt(
                journal
                    ? 'Aucune opération pour ces critères.'
                    : 'Aucune matière dans le catalogue.',
              )
            else ...[
              if (journal && truncated) ...[
                txt(
                  '100 dernières opérations affichées. Affinez les filtres pour retrouver une intervention.',
                  14,
                ),
                space,
              ],
              for (final row in rows) ...[
                journal ? eventCard(row) : subjectCard(row),
                gap,
              ],
            ],
          ],
        ),
      ),
    );
  }
}
