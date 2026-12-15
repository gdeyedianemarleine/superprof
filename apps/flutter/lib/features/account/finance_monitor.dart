import 'dart:async';
import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

class FinanceMonitor extends StatefulWidget {
  const FinanceMonitor({super.key, required this.api});
  final Api api;

  @override
  State<FinanceMonitor> createState() => _MonitorState();
}

class _MonitorState extends State<FinanceMonitor> with WidgetsBindingObserver {
  late final String session;
  late final Timer timer;
  bool loading = false;
  Data? data;
  String? error;

  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
    WidgetsBinding.instance.addObserver(this);
    load();
    timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          ModalRoute.of(context)?.isCurrent == true) {
        load();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        ModalRoute.of(context)?.isCurrent == true)
      load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer.cancel();
    super.dispose();
  }

  Future<void> load() async {
    if (loading) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      if (session != widget.api.sessionId) throw SessionExpired();
      final Data result = await widget.api.call('admin/finance-monitor');
      if (!mounted) return;
      if (session != widget.api.sessionId) throw SessionExpired();
      data = result;
    } catch (e) {
      data = null;
      if (!mounted) return;
      if (e is SessionExpired || session != widget.api.sessionId) {
        Navigator.pop(context, true);
        return;
      }
      error = e is String
          ? e
          : 'Le bilan est indisponible. Réessayez dans un instant.';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Widget card(
    String title,
    String value,
    String detail, {
    bool accent = false,
  }) => panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        txt(title, 14, accent ? mint : muted),
        gap,
        bold(value, 23, accent ? Colors.white : green),
        gap,
        txt(detail, 13, accent ? Colors.white : muted),
      ],
    ),
    color: accent ? green : Colors.white,
    edge: accent ? green : line,
  );

  Widget cards(List<Widget> items) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final n = width >= 620 ? 2 : 1;
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final item in items)
            SizedBox(width: (width - 12 * (n - 1)) / n, child: item),
        ],
      );
    },
  );

  Widget queue(Data row, String label, String hint, {bool accent = false}) {
    final n = row['count'];
    return card(
      label,
      '${money(row["amount"])} CFA',
      '$n dossier${n == 1 ? "" : "s"} · $hint',
      accent: accent,
    );
  }

  Widget status(Data d) {
    final ok = d['worker'] == 'ok';
    final text = switch (d['worker']) {
      'ok' => 'Dernier cycle terminé sans erreur.',
      'failed' =>
        'Échecs au dernier cycle : ${d["failed"]}. Vérifiez les journaux avant la prochaine reprise.',
      'missing' =>
        'Aucun bilan récent. Vérifiez le service de renouvellement et sa planification.',
      _ => 'Suivi indisponible. Vérifiez la connexion à Redis.',
    };
    return Semantics(
      liveRegion: true,
      child: panel(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              ok ? Icons.check_circle_outline : Icons.warning_amber_rounded,
              color: ok ? green : ink,
            ),
            gap,
            Expanded(child: txt(text, 14)),
          ],
        ),
        color: ok ? mint : warm,
        padding: 14,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = session == widget.api.sessionId ? data : null;
    return RefreshIndicator(
      onRefresh: load,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: bold('Situation financière', 22)),
                    IconButton(
                      onPressed: loading ? null : load,
                      tooltip: 'Actualiser',
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
                if (loading) const LinearProgressIndicator(),
                if (error != null) ...[
                  space,
                  txt(error!),
                  space,
                  button('Réessayer', load),
                ],
                if (d != null) ...[
                  txt('Bilan du ${dateStr(d["asOf"])} · Abidjan', 14, muted),
                  space,
                  cards([
                    queue(
                      d['payouts'],
                      'Brut à rapprocher',
                      'Brut avant commission, hors litiges et remboursements en attente',
                      accent: true,
                    ),
                    queue(
                      d['planApproved'],
                      'Abonnements à rembourser',
                      'Remboursements approuvés, en attente du versement',
                    ),
                  ]),
                  space,
                  bold('Demandes à examiner', 18),
                  gap,
                  cards([
                    queue(
                      d['lessonPending'],
                      'Séances',
                      'Remboursements en attente',
                    ),
                    queue(
                      d['planPending'],
                      'Abonnements',
                      'Remboursements en attente',
                    ),
                  ]),
                  space,
                  bold('Renouvellements', 18),
                  gap,
                  status(d),
                  gap,
                  cards([
                    card(
                      'Échéances à traiter',
                      '${d["due"]}',
                      'Contrôle prévu toutes les cinq minutes',
                    ),
                    card(
                      'Abonnements payants actifs',
                      '${d["activePaid"]}',
                      'Paiements vérifiés',
                    ),
                  ]),
                  space,
                  bold('Versements confirmés', 18),
                  gap,
                  cards([
                    card(
                      'Répétiteurs',
                      '${money(d["paid"])} CFA',
                      'Montant net cumulé',
                    ),
                    card(
                      'Commissions',
                      '${money(d["commission"])} CFA',
                      'Montant cumulé de la plateforme',
                    ),
                  ]),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
