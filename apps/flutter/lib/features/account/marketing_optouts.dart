import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

class MarketingOptouts extends StatefulWidget {
  const MarketingOptouts({super.key, required this.api});
  final Api api;
  @override
  State<MarketingOptouts> createState() => _MarketingOptoutsState();
}

class _MarketingOptoutsState extends State<MarketingOptouts> {
  static const route = 'admin/marketing-optouts';
  late final session = widget.api.sessionId;
  Data? data;
  String? error;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load([String? request]) async {
    if (busy) return;
    setState(() {
      busy = true;
      data = null;
      error = null;
    });
    try {
      if (widget.api.sessionId != session) throw SessionExpired();
      if (request != null) {
        await widget.api.call(route, {'request': request});
        if (!mounted) return;
      }
      if (widget.api.sessionId != session) throw SessionExpired();
      data = await widget.api.call(route);
      if (widget.api.sessionId != session) throw SessionExpired();
    } on SessionExpired {
      data = null;
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      error = e is String ? e : 'Données indisponibles. Actualisez la page.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> verify(Data row) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Vérifier ce retrait ?'),
        scrollable: true,
        content: Text(
          'Demande du ${dateStr(row['created'])} à Abidjan. Les communications commerciales ont déjà cessé. La clôture vérifie ce retrait, efface la préférence inactive et confirme la prise en compte au client. Un choix ultérieur reste prioritaire.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Vérifier et clôturer'),
          ),
        ],
      ),
    );
    if (mounted && ok == true) await load(row['id']);
  }

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 760),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(child: bold('Choix des abonnés', 22)),
              IconButton(
                tooltip: 'Actualiser',
                onPressed: busy ? null : load,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          gap,
          txt(
            'Les clients gèrent eux-mêmes leurs abonnements. Seules les demandes explicites de vérification apparaissent ici.',
            14,
            muted,
          ),
          space,
          if (busy) const LinearProgressIndicator(),
          if (error != null) ...[txt(error!), button('Réessayer', load)],
          if (data case final Data report) ...[
            panel(
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  bold("${report['subscribed']} abonné(s)", 22, green),
                  gap,
                  txt("Lettre d’information · ${report['newsletter']}"),
                  txt("Annonces · ${report['announcement']}"),
                  gap,
                  txt(
                    'Un même compte peut avoir choisi les deux catégories.',
                    13,
                    muted,
                  ),
                ],
              ),
              color: mint,
            ),
            space,
            bold("Demandes à vérifier · ${report['pending']}", 18),
            gap,
            if (report['pending'] == 0)
              txt('Aucune demande en attente.')
            else if (report['pending'] > 20)
              txt('Les vingt plus anciennes demandes s’affichent en premier.'),
            for (final row in report['items']) ...[
              gap,
              panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    bold('Retrait du ${dateStr(row['created'])}'),
                    txt('Diffusion interrompue', 14, green),
                    gap,
                    button(
                      'Contrôler le retrait',
                      () => verify(row),
                      secondary: true,
                      icon: Icons.fact_check_outlined,
                    ),
                  ],
                ),
                padding: 14,
              ),
            ],
          ],
        ],
      ),
    ),
  );
}
