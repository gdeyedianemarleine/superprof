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

  Future<void> refresh() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
      report = null;
    });
    final session = widget.api.sessionId;
    final timer = Stopwatch()..start();
    try {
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
