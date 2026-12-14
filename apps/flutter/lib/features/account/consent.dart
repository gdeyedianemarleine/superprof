import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

/// Le consentement est propre à chaque finalité et distinct du démarrage GPS.
class ConsentPanel extends StatefulWidget {
  const ConsentPanel({
    super.key,
    required this.api,
    required this.onGpsRevoked,
  });
  final Api api;
  final Future<void> Function() onGpsRevoked;
  @override
  State<ConsentPanel> createState() => _ConsentPanelState();
}

class _ConsentPanelState extends State<ConsentPanel> {
  List<Data> history = [];
  bool busy = true;
  String? error;
  String? expanded;
  late final String session;

  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
    refresh();
  }

  Future<void> refresh({String? purpose, bool? granted}) async {
    if (purpose != null && busy) return;
    if (!busy)
      setState(() {
        busy = true;
        error = null;
      });
    try {
      if (session != widget.api.sessionId) throw SessionExpired();
      if (purpose != null) {
        if (purpose == 'gps' && granted == false) await widget.onGpsRevoked();
        if (session != widget.api.sessionId) throw SessionExpired();
        await widget.api.call('consents', {
          'purpose': purpose,
          'granted': granted,
        });
      }
      if (!mounted || session != widget.api.sessionId) return;
      final rows = await widget.api.call('consents');
      final events = List<Data>.from(rows as List);
      events.sort(
        (a, b) => DateTime.parse(
          b['created'],
        ).compareTo(DateTime.parse(a['created'])),
      );
      if (mounted) setState(() => history = events);
    } on SessionExpired {
      if (mounted) Navigator.maybePop(context);
    } catch (_) {
      if (mounted)
        setState(() {
          history = [];
          error = purpose == null
              ? 'Historique indisponible. Vérifiez votre connexion.'
              : 'Le serveur n’a pas confirmé votre choix. Actualisez pour vérifier son état.';
        });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String stamp(Data item) {
    final date = DateTime.parse(item['created']).toUtc();
    return 'Version ${item['version']} · ${two(date.day)}/${two(date.month)}/${date.year} à ${two(date.hour)} h ${two(date.minute)}';
  }

  Widget purpose(String kind, String title, String explanation) {
    final rows = history.where((e) => e['purpose'] == kind).toList();
    final current = rows.firstOrNull;
    final granted = current?['granted'] as bool?;
    final open = expanded == kind;
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          bold(title, 18),
          gap,
          txt(explanation, 14, muted),
          space,
          Semantics(
            liveRegion: true,
            child: bold(
              switch (granted) {
                null => 'Aucun choix enregistré',
                true => 'Accord donné',
                false => 'Accord non donné ou retiré',
              },
              15,
              granted == true ? green : ink,
            ),
          ),
          if (current != null) txt(stamp(current), 14, muted),
          gap,
          if (granted != true)
            button(
              'J’accepte',
              busy ? null : () => refresh(purpose: kind, granted: true),
              secondary: true,
            ),
          if (granted == null) gap,
          if (granted != false)
            button(
              granted == true ? 'Retirer mon accord' : 'Je refuse',
              busy ? null : () => refresh(purpose: kind, granted: false),
              secondary: true,
            ),
          if (rows.isNotEmpty) ...[
            gap,
            button(
              open ? 'Masquer l’historique' : 'Historique (${rows.length})',
              () => setState(() => expanded = open ? null : kind),
              secondary: true,
              icon: open ? Icons.expand_less : Icons.expand_more,
            ),
            if (open)
              for (final entry in rows) ...[
                const Divider(height: 24),
                bold(entry['granted'] ? 'Accord' : 'Refus ou retrait', 14),
                txt(stamp(entry), 14, muted),
              ],
          ],
        ],
      ),
      padding: 16,
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      txt(
        'Chaque choix est indépendant et modifiable. Les dates sont affichées à l’heure d’Abidjan.',
        14,
        muted,
      ),
      space,
      if (busy)
        const LinearProgressIndicator(
          semanticsLabel: 'Vérification des consentements',
        ),
      if (error != null) ...[
        Semantics(
          liveRegion: true,
          child: txt(error!, 15, const Color(0xffa12a34)),
        ),
        gap,
        button('Actualiser', () => refresh()),
      ] else if (!busy || history.isNotEmpty) ...[
        purpose(
          'gps',
          'Localisation volontaire',
          'En mode répétiteur, votre position sert à classer les offres proches pendant une disponibilité de 60 minutes au premier plan. Cet accord seul ne démarre pas le GPS. Le retrait arrête la diffusion. La planification reste possible.',
        ),
        space,
        purpose(
          'marketing',
          'Communications commerciales',
          'Recevoir des offres et des nouveautés de MINPROF. Le refus ne change rien aux alertes de séance. Aucun envoi commercial en démonstration.',
        ),
      ],
    ],
  );
}
