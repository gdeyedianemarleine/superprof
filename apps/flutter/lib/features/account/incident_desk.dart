import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

const _categories = {
  'minor': 'Protection d’un mineur',
  'safety': 'Sécurité des personnes',
  'conduct': 'Comportement inapproprié',
};
const _states = {
  'open': 'Déposé',
  'urgent': 'Prioritaire',
  'active': 'Pris en charge',
  'closed': 'Clôturé',
};
const _actions = {
  'claim': 'Prendre en charge',
  'read': 'Consulter les faits',
  'refer': 'Alerter l’administration',
  'warn': 'Avertir le répétiteur',
  'resolve': 'Clôturer après examen',
  'dismiss': 'Clôturer sans suite',
};

class IncidentDesk extends StatefulWidget {
  const IncidentDesk({super.key, required this.api, required this.admin});
  final Api api;
  final bool admin;
  @override
  State<IncidentDesk> createState() => _IncidentDeskState();
}

class _IncidentDeskState extends State<IncidentDesk> {
  late final String session;
  String get root => widget.admin ? 'admin/incidents' : 'me/incidents';
  int page = 1;
  bool busy = false, courses = false, closed = false;
  Data? data;
  String? error;

  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
    load();
  }

  Future<Data> call(String path, [Data? body]) async {
    if (session != widget.api.sessionId) throw SessionExpired();
    final Data result = await widget.api.call(path, body);
    if (session != widget.api.sessionId) throw SessionExpired();
    return result;
  }

  void fail(Object e) {
    if (!mounted) return;
    if (e is SessionExpired || session != widget.api.sessionId) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      data = null;
      error = e is String
          ? e
          : 'Vérifiez le suivi avant toute nouvelle tentative.';
      busy = false;
    });
  }

  Future<void> load({int target = 1}) async {
    if (busy) return;
    setState(() {
      busy = true;
      page = target;
      error = null;
      data = null;
    });
    try {
      final pageData = await call(
        Uri(
          path: courses ? '$root/courses' : root,
          queryParameters: {
            'page': '$page',
            if (widget.admin) 'queue': closed ? 'closed' : 'open',
          },
        ).toString(),
      );
      if (!mounted) return;
      setState(() {
        page = pageData['page'];
        data = pageData;
        busy = false;
      });
    } catch (e) {
      fail(e);
    }
  }

  Future<void> report(Data row) async {
    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _IncidentForm(
        course: '${row["subject"]} · ${dateStr(row["start"])} GMT',
        send: (category, detail) => call(root, {
          'booking': row['id'],
          'category': category,
          'detail': detail,
        }),
      ),
    );
    if (!mounted) return;
    if (result == 'expired') {
      Navigator.pop(context, true);
      return;
    }
    if (result == 'sent') {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Signalement enregistré.')));
      courses = false;
      await load();
    }
  }

  Future<void> decide(Data row, String action) async {
    if (busy) return;
    final explanation = switch (action) {
      'warn' =>
        'Le répétiteur recevra un avertissement général de conduite. Aucun élément du dossier ne sera joint.',
      'refer' =>
        'Le dossier redeviendra prioritaire et disponible à la prise en charge. L’administration sera alertée dans MINPROF.',
      'claim' =>
        'Vous deviendrez responsable du traitement confidentiel de ce dossier.',
      'read' =>
        'Consultez ces faits uniquement sur un écran privé. La lecture est journalisée.',
      _ =>
        'La personne ayant signalé les faits sera informée de la clôture. Vérifiez que les mesures de protection nécessaires sont prises.',
    };
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(_actions[action]!),
        content: Text(explanation),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Retour'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirmer'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() => busy = true);
    try {
      final answer = await call('$root/${row["id"]}/action', {
        'version': row['version'],
        'action': action,
      });
      if (!mounted) return;
      if (action == 'read') {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            scrollable: true,
            title: const Text('Lecture confidentielle'),
            content: Text(answer['detail']),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Masquer'),
              ),
            ],
          ),
        );
        if (mounted) setState(() => busy = false);
        return;
      }
      setState(() => busy = false);
      await load(target: page);
    } catch (e) {
      fail(e);
    }
  }

  Widget entry(Data row) {
    if (courses) {
      return panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            bold(row['subject']),
            txt('${dateStr(row["start"])} GMT'),
            gap,
            button('Choisir cette séance', () => report(row), secondary: true),
          ],
        ),
        padding: 14,
      );
    }
    final urgent = row['state'] == 'urgent' || row['category'] == 'minor';
    final actions = [
      if (widget.admin && !closed && row['claimable'] == true) 'claim',
      if (widget.admin && !closed && row['mine'] == true) ...[
        'read',
        'refer',
        if (row['mayWarn'] == true) 'warn',
        'resolve',
        'dismiss',
      ],
    ];
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          badge(_states[row['state']]!, bg: urgent ? warm : mint),
          gap,
          bold(_categories[row['category']]!),
          txt('Séance · ${dateStr(row["course"])} GMT', 14, muted),
          txt('Déposé le ${dateStr(row["created"])} GMT', 14, muted),
          if (row['warned'] == true) txt('Avertissement adressé.', 14, green),
          if (actions.isNotEmpty) ...[
            gap,
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final action in actions)
                  button(
                    _actions[action]!,
                    busy ? null : () => decide(row, action),
                    secondary: !const ['claim', 'read'].contains(action),
                  ),
              ],
            ),
          ],
        ],
      ),
      padding: 14,
      edge: urgent ? warm : line,
    );
  }

  @override
  Widget build(BuildContext context) {
    final report = session == widget.api.sessionId ? data : null;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 800),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(child: bold('Signalements confidentiels', 22)),
                IconButton(
                  tooltip: 'Actualiser',
                  onPressed: busy ? null : () => load(target: page),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            if (!widget.admin) ...[
              panel(
                txt(
                  'Danger immédiat ? Mettez-vous à l’abri et contactez les secours locaux sans attendre une réponse de MINPROF.',
                  14,
                ),
                color: warm,
                padding: 14,
              ),
              gap,
              txt(
                'Le signalement informe l’administration. Pour interrompre les échanges, utilisez aussi le blocage dans la séance.',
                14,
                muted,
              ),
              gap,
              button(
                courses ? 'Retour au suivi' : 'Signaler un incident',
                busy
                    ? null
                    : () {
                        courses = !courses;
                        load();
                      },
              ),
              gap,
              bold(
                courses ? 'Sélectionnez le cours concerné' : 'Mes signalements',
              ),
            ] else ...[
              txt(
                'Les dossiers prioritaires apparaissent en premier. Seule la personne chargée du dossier peut consulter les faits. Chaque accès est journalisé.',
                14,
                muted,
              ),
              gap,
              Wrap(
                spacing: 8,
                children: [
                  for (final status in [false, true])
                    ChoiceChip(
                      label: Text(status ? 'Clôturés' : 'En traitement'),
                      selected: closed == status,
                      onSelected: busy
                          ? null
                          : (_) {
                              closed = status;
                              load();
                            },
                    ),
                ],
              ),
            ],
            space,
            if (busy && report == null) const LinearProgressIndicator(),
            if (error != null) ...[
              txt(error!),
              button('Actualiser le suivi', () => load()),
            ],
            if (report != null) ...[
              if ((report['items'] as List).isEmpty)
                txt(
                  courses
                      ? 'Aucune séance disponible.'
                      : 'Aucun signalement à afficher.',
                ),
              for (final item in report['items']) ...[entry(item), gap],
              if (report['pages'] > 1)
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    IconButton(
                      tooltip: 'Page précédente',
                      onPressed: page > 1 && !busy
                          ? () => load(target: page - 1)
                          : null,
                      icon: const Icon(Icons.chevron_left),
                    ),
                    txt('$page / ${report["pages"]}'),
                    IconButton(
                      tooltip: 'Page suivante',
                      onPressed: page < report['pages'] && !busy
                          ? () => load(target: page + 1)
                          : null,
                      icon: const Icon(Icons.chevron_right),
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

class _IncidentForm extends StatefulWidget {
  const _IncidentForm({required this.course, required this.send});
  final String course;
  final Future<Data> Function(String, String) send;
  @override
  State<_IncidentForm> createState() => _IncidentFormState();
}

class _IncidentFormState extends State<_IncidentForm> {
  final detail = TextEditingController();
  String? category, error;
  bool busy = false;
  @override
  void dispose() {
    detail.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy || category == null || detail.text.trim().isEmpty) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.send(category!, detail.text.trim());
      if (mounted) Navigator.pop(context, 'sent');
    } on SessionExpired {
      if (mounted) Navigator.pop(context, 'expired');
    } catch (e) {
      if (mounted)
        setState(() {
          error = e is String ? e : 'Envoi incertain. Vérifiez le suivi.';
          busy = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Signaler les faits'),
    content: SizedBox(
      width: 500,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          bold(widget.course),
          gap,
          txt(
            'Les alertes de sécurité ou concernant un mineur sont prioritaires. Les faits restent confidentiels. Aucun service externe n’est averti automatiquement.',
            14,
            muted,
          ),
          gap,
          for (final item in _categories.entries)
            ChoiceChip(
              label: Text(item.value),
              selected: category == item.key,
              onSelected: busy
                  ? null
                  : (_) => setState(() => category = item.key),
            ),
          gap,
          txt(
            'Limitez-vous aux faits nécessaires. Évitez noms, adresses et coordonnées.',
            14,
          ),
          TextField(
            controller: detail,
            enabled: !busy,
            autocorrect: false,
            enableSuggestions: false,
            maxLength: 1800,
            minLines: 3,
            maxLines: 6,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Faits observés'),
          ),
          if (error != null) txt(error!),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      FilledButton(
        onPressed: busy || category == null || detail.text.trim().isEmpty
            ? null
            : submit,
        child: const Text('Envoyer à MINPROF'),
      ),
    ],
  );
}
