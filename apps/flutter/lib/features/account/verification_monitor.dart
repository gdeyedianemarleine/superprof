import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

/// Les décisions et les documents restent dans l’espace du vérificateur habilité.
class VerificationMonitor extends StatefulWidget {
  const VerificationMonitor({
    super.key,
    required this.api,
    required this.admin,
  });
  final Api api;
  final bool admin;
  @override
  State<VerificationMonitor> createState() => _Monitor();
}

class _Monitor extends State<VerificationMonitor> {
  static const path = 'admin/verification-monitor';
  late final String session;
  bool busy = false, unassigned = false;
  int page = 1;
  String? error;
  Data? data;

  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
    load();
  }

  Future<void> load({Data? decision, Data? row, int? target}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
      data = null;
      if (target != null) page = target;
    });
    try {
      if (session != widget.api.sessionId) throw SessionExpired();
      if (row != null && decision != null && widget.admin) {
        await widget.api.call("$path/${row['id']}/assign", {
          ...decision,
          'version': row['version'],
        });
        if (!mounted) return;
        if (session != widget.api.sessionId) throw SessionExpired();
      }
      final Data result = await widget.api.call(
        widget.admin
            ? '$path?page=$page&unassigned=${unassigned ? 1 : 0}'
            : 'me/verification-monitor',
      );
      if (!mounted) return;
      if (session != widget.api.sessionId) throw SessionExpired();
      if (widget.admin) page = result['page'];
      data = result;
    } catch (e) {
      if (!mounted) return;
      if (e is SessionExpired || session != widget.api.sessionId) {
        Navigator.pop(context, true);
        return;
      }
      error = e is String
          ? e
          : 'Vérification indisponible. Actualisez pour consulter le dossier.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String when(String stamp) {
    final date = DateTime.parse(stamp).toUtc();
    return '${two(date.day)}/${two(date.month)}/${date.year} à ${two(date.hour)} h ${two(date.minute)} GMT';
  }

  Future<void> assign(Data row, List<Data> available, List causes) async {
    String? reviewer, cause;
    final selected = await showDialog<Data>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text("Dossier ${row['label']}"),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              txt(
                'Le vérificateur désigné pourra examiner les pièces de cette candidature.',
                14,
                muted,
              ),
              space,
              DropdownButtonFormField<String>(
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Vérificateur'),
                items: [
                  for (final a in available)
                    DropdownMenuItem<String>(
                      value: a['id'],
                      child: Text(
                        "${a['label']} · ${a['load']} en cours",
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) => update(() => reviewer = value),
              ),
              gap,
              DropdownButtonFormField<String>(
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Motif'),
                items: [
                  for (final String label in causes)
                    DropdownMenuItem<String>(
                      value: label,
                      child: Text(label, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (value) => update(() => cause = value),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: reviewer == null || cause == null
                  ? null
                  : () => Navigator.pop<Data>(ctx, {
                      'reviewer': reviewer,
                      'cause': cause,
                    }),
              child: const Text('Confirmer'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || selected == null) return;
    await load(row: row, decision: selected);
  }

  Widget adminRow(Data row, List<Data> staff, List causes) {
    final current = staff.where((s) => s['id'] == row['reviewer']).firstOrNull;
    final available = staff.where((s) => s['id'] != row['reviewer']).toList();
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          bold("Dossier ${row['label']}", 17),
          if (row['submitted'] != null)
            txt("Envoi · ${when(row['submitted'])}", 13, muted),
          gap,
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              badge(
                row['identity'] ? 'Identité reçue' : 'Identité manquante',
                bg: row['identity'] ? mint : warm,
                fg: ink,
              ),
              badge(
                row['diploma'] ? 'Diplôme reçu' : 'Diplôme manquant',
                bg: row['diploma'] ? mint : warm,
                fg: ink,
              ),
            ],
          ),
          space,
          if (current == null)
            txt('Sans vérificateur habilité')
          else
            txt(
              "Vérificateur ${current['label']} · ${current['load']} en cours",
              14,
              muted,
            ),
          gap,
          if (available.isNotEmpty)
            button(
              current == null ? 'Affecter' : 'Réaffecter',
              () => assign(row, available, causes),
              secondary: current != null,
            )
          else
            txt(
              current == null
                  ? 'Aucun vérificateur disponible.'
                  : 'Aucun autre vérificateur disponible.',
              14,
              muted,
            ),
        ],
      ),
      padding: 16,
    );
  }

  List<Widget> board(Data d) {
    final staff = (d['staff'] as List).cast<Data>();
    return [
      txt(
        'Seul le vérificateur habilité chargé du dossier peut lire ses pièces et rendre une décision.',
        14,
        muted,
      ),
      gap,
      FilterChip(
        label: const Text('À affecter'),
        selected: unassigned,
        onSelected: (value) {
          unassigned = value;
          load(target: 1);
        },
      ),
      space,
      bold("${d['total']} dossier(s) · Page $page sur ${d['pages']}", 15),
      for (final Data item in d['items']) ...[
        space,
        adminRow(item, staff, d['causes']),
      ],
      space,
      Wrap(
        alignment: WrapAlignment.center,
        children: [
          if (page > 1)
            TextButton(
              onPressed: () => load(target: page - 1),
              child: const Text('Précédent'),
            ),
          if (page < d['pages'])
            TextButton(
              onPressed: () => load(target: page + 1),
              child: const Text('Suivant'),
            ),
        ],
      ),
    ];
  }

  List<Widget> own(Data d) {
    final docs = (d['documents'] as List).cast<Data>();
    final state = d['state'];
    return [
      panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            bold(switch (state) {
              'approved' => 'Candidature validée',
              'pending' =>
                d['assigned'] ? 'En vérification' : 'En attente d’affectation',
              'rejected' => 'Dossier à reprendre',
              _ => 'Candidature à compléter',
            }, 20),
            if (d['submitted'] != null) ...[
              gap,
              txt("Transmission · ${when(d['submitted'])}", 14),
            ],
            if (d['decided'] != null) ...[
              gap,
              txt("Décision · ${when(d['decided'])}", 14),
            ],
            if (d['reason'] != '') ...[gap, txt(d['reason'])],
          ],
        ),
        color: state == 'approved' ? mint : paper,
      ),
      space,
      bold('Vos justificatifs', 17),
      gap,
      txt(
        'La réception d’une pièce ne vaut pas validation du dossier.',
        14,
        muted,
      ),
      for (final kind in ['Identité', 'Diplôme']) ...[
        space,
        document(kind, docs.where((doc) => doc['kind'] == kind).firstOrNull),
      ],
      if (state != 'approved') ...[
        space,
        txt(
          'Pour compléter ou corriger un justificatif, ouvrez votre dossier enseignant depuis le compte.',
          14,
          muted,
        ),
      ],
    ];
  }

  Widget document(String kind, Data? doc) => panel(
    Row(
      children: [
        Icon(
          doc == null ? Icons.pending_outlined : Icons.task_alt,
          color: doc == null ? muted : green,
        ),
        space,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              bold(kind),
              txt(
                doc == null ? 'À déposer' : "Reçu le ${when(doc['created'])}",
                14,
                muted,
              ),
            ],
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final d = data;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          key: ValueKey('$page-$unassigned'),
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(
                  child: bold(
                    widget.admin
                        ? 'Candidatures à vérifier'
                        : 'Suivi de ma candidature',
                    20,
                  ),
                ),
                IconButton(
                  tooltip: 'Actualiser',
                  onPressed: busy ? null : () => load(),
                  icon: const Icon(Icons.refresh),
                ),
              ],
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
            if (d != null) ...(widget.admin ? board(d) : own(d)),
          ],
        ),
      ),
    );
  }
}
