import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

class PlatformStatus extends StatefulWidget {
  const PlatformStatus({super.key, required this.api});
  final Api api;
  @override
  State<PlatformStatus> createState() => _PlatformStatusState();
}

class _PlatformStatusState extends State<PlatformStatus> {
  Data? report;
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  String? result;

  Future<void> retry() async {
    final session = widget.api.sessionId;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Relancer les alertes internes ?'),
        content: const Text(
          'Jusqu’à 100 alertes en échec seront remises en file. Le service de notifications doit être actif. Chaque message reste présent une seule fois dans la boîte de réception. Aucun SMS ni e-mail ne sera envoyé.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Relancer'),
          ),
        ],
      ),
    );
    if (!mounted ||
        confirmed != true ||
        busy ||
        widget.api.sessionId != session)
      return;
    await refresh(retryFailed: true);
  }

  Future<void> refresh({bool retryFailed = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
      report = null;
      result = null;
    });
    final session = widget.api.sessionId;
    final timer = Stopwatch()..start();
    try {
      if (retryFailed) {
        final reply = await widget.api.call(
          'admin/platform-status/retry-inbox',
          {'confirm': true},
        );
        if (!mounted) return;
        if (widget.api.sessionId != session) throw SessionExpired();
        final queued = reply['queued'];
        if (queued is! int || queued < 0 || queued > 100)
          throw const FormatException();
        result = 'Alertes remises en file · $queued';
        timer.reset();
      }
      final data = await widget.api.call('admin/platform-status') as Data;
      timer.stop();
      if (!mounted) return;
      if (session != widget.api.sessionId) throw SessionExpired();
      final db = data['database'] as Map;
      final actions = data['attention'] as Map;
      final config = data['configured'] as Map;
      if (DateTime.tryParse(data['updated']) == null ||
          [
            db['postgis'],
            db['btreeGist'],
            for (final key in ['redis', 'sms', 'email', 'jeko']) config[key],
          ].any((v) => v is! bool) ||
          [
            db['latencyMs'],
            db['pending'],
            db['applied'],
            actions['tickets'],
            actions['unassigned'],
            actions['payments'],
            if (actions.containsKey('inboxFailed')) actions['inboxFailed'],
          ].any((v) => v is! int || v < 0)) {
        throw const FormatException();
      }
      report = {...data, 'elapsed': timer.elapsedMilliseconds};
    } on SessionExpired {
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      error = 'Diagnostic indisponible. Vérifiez votre accès et réessayez.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget lineItem(String title, String value, {bool issue = false}) => Padding(
    padding: const EdgeInsets.only(top: 13),
    child: Wrap(
      spacing: 12,
      runSpacing: 5,
      alignment: WrapAlignment.spaceBetween,
      children: [
        txt(title, 14, muted),
        bold(value, 14, issue ? const Color(0xff8a4100) : ink),
      ],
    ),
  );

  Widget group(String title, IconData icon, List<Widget> entries) => panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(icon, color: green),
            gap,
            Expanded(child: bold(title, 17)),
          ],
        ),
        ...entries,
      ],
    ),
    padding: 16,
  );

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 1040),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  runSpacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    bold('État de la plateforme', 22, Colors.white),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: mint,
                        foregroundColor: green,
                      ),
                      onPressed: busy ? null : refresh,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Actualiser'),
                    ),
                  ],
                ),
                gap,
                txt(
                  'Chaque actualisation mesure la réponse du serveur et de la base à cet instant.',
                  14,
                  mint,
                ),
                if (report case final Data data) ...[
                  space,
                  txt(
                    "${switch (data['environment']) {
                      'production' => 'Production',
                      'test' => 'Test',
                      _ => 'Local',
                    }} · ${dateStr(data['updated'])} UTC",
                    14,
                    Colors.white,
                  ),
                ],
              ],
            ),
            color: green,
            edge: green,
          ),
          space,
          if (busy) const LinearProgressIndicator(),
          if (error != null) Semantics(liveRegion: true, child: txt(error!)),
          if (report case final Data data)
            LayoutBuilder(
              builder: (context, c) {
                final db = data['database'] as Map;
                final attention = data['attention'] as Map;
                final config = data['configured'] as Map;
                final cards = [
                  group('Réponses mesurées', Icons.speed, [
                    lineItem('Requête API complète', "${data['elapsed']} ms"),
                    lineItem('Lecture PostgreSQL', "${db['latencyMs']} ms"),
                    space,
                    txt(
                      'La durée API inclut le réseau. Une mesure ponctuelle ne garantit pas la disponibilité du service.',
                      13,
                      muted,
                    ),
                  ]),
                  group('Base de données', Icons.storage, [
                    for (final kv in const {
                      'postgis': 'PostGIS',
                      'btreeGist': 'btree_gist',
                    }.entries)
                      lineItem(
                        kv.value,
                        db[kv.key] ? 'Installé' : 'Absent',
                        issue: !db[kv.key],
                      ),
                    lineItem('Migrations appliquées', "${db['applied']}"),
                    lineItem(
                      'Migrations en attente',
                      "${db['pending']}",
                      issue: db['pending'] > 0,
                    ),
                  ]),
                  group('Points à traiter', Icons.flag_outlined, [
                    for (final kv in const {
                      'payments': 'Paiements à vérifier',
                      'tickets': 'Tickets non clôturés',
                      'unassigned': 'Dont sans agent',
                    }.entries)
                      lineItem(
                        kv.value,
                        "${attention[kv.key]}",
                        issue: attention[kv.key] > 0,
                      ),
                    space,
                    txt(
                      'Les paiements à vérifier ont un état incertain ou nécessitent une revue.',
                      13,
                      muted,
                    ),
                  ]),
                  if (attention.containsKey('inboxFailed'))
                    group('Notifications internes', Icons.notifications_none, [
                      lineItem(
                        'Alertes en échec',
                        "${attention['inboxFailed']}",
                        issue: attention['inboxFailed'] > 0,
                      ),
                      if (result != null) ...[gap, txt(result!, 14, green)],
                      if (attention['inboxFailed'] > 0) ...[
                        gap,
                        txt(
                          'Vérifiez Redis et le service de notifications avant de relancer les alertes.',
                          14,
                          muted,
                        ),
                        gap,
                        OutlinedButton(
                          onPressed: busy ? null : retry,
                          child: const Text('Relancer les alertes'),
                        ),
                      ],
                    ]),
                  group('Configuration des services', Icons.tune, [
                    gap,
                    txt(
                      'Aucune connexion aux prestataires pendant ce contrôle. La disponibilité externe reste à vérifier.',
                      13,
                      muted,
                    ),
                    for (final kv in const {
                      'redis': 'Cache Redis',
                      'sms': 'Passerelle SMS',
                      'email': 'Envoi SMTP',
                      'jeko': 'Jèko',
                    }.entries)
                      lineItem(
                        kv.value,
                        config[kv.key] ? 'Configuré' : 'Inactif ou incomplet',
                        issue: !config[kv.key],
                      ),
                  ]),
                ];
                final wide =
                    c.maxWidth >= 720 &&
                    MediaQuery.textScalerOf(context).scale(16) <= 21;
                return Wrap(
                  spacing: 16,
                  runSpacing: 16,
                  children: [
                    for (final card in cards)
                      SizedBox(
                        width: wide ? (c.maxWidth - 16) / 2 : c.maxWidth,
                        child: card,
                      ),
                  ],
                );
              },
            ),
        ],
      ),
    ),
  );
}
