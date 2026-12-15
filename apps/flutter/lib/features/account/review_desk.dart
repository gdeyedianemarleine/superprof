import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

class ReviewDesk extends StatefulWidget {
  const ReviewDesk({super.key, required this.api, required this.role});
  final Api api;
  final String role;
  @override
  State<ReviewDesk> createState() => _ReviewDeskState();
}

class _ReviewDeskState extends State<ReviewDesk> {
  late final String session;
  bool get support => widget.role == 'support';
  bool get teacher => widget.role == 'teacher';
  bool busy = false, more = false;
  int page = 1;
  List<Data> rows = [];
  String? error;
  final drafts = <String, String>{};

  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
    load(1);
  }

  void guard() {
    if (session != widget.api.sessionId) throw SessionExpired();
  }

  Future<void> load(int target, {Data? row, Data? body}) async {
    if (busy) return;
    setState(() {
      page = target;
      busy = true;
      rows = [];
      error = null;
      more = false;
    });
    try {
      guard();
      if (row != null && body != null) {
        await widget.api.call(
          support
              ? 'admin/review-replies/${row['id']}'
              : 'reviews/${row['id']}/reply',
          {...body, 'version': row['version']},
        );
        if (!mounted) return;
        guard();
        drafts.remove(row['id']);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              support
                  ? 'Décision enregistrée.'
                  : 'Réponse transmise à l’assistance.',
            ),
          ),
        );
      }
      final path = support ? 'admin/review-replies' : 'me/verified-reviews';
      final Data result = await widget.api.call('$path?page=$page');
      if (!mounted) return;
      guard();
      rows = List<Data>.from(result['items']);
      more = result['more'];
    } on SessionExpired {
      drafts.clear();
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      error = e is String
          ? e
          : 'Impossible de charger les avis. Actualisez le registre.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> reply(Data row) async {
    final id = row['id'] as String;
    var text = drafts[id] ?? '';
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          scrollable: true,
          title: const Text('Réponse publique'),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              txt(row['review']),
              gap,
              txt(
                'Une seule réponse est possible. L’assistance la relira avant publication. Ne citez aucun nom, lieu ou contact.',
                14,
                muted,
              ),
              space,
              TextFormField(
                initialValue: text,
                autofocus: true,
                maxLength: 400,
                minLines: 3,
                maxLines: 6,
                decoration: const InputDecoration(labelText: 'Votre réponse'),
                onChanged: (s) => update(() => text = s),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(ctx, text.trim()),
              child: const Text('Soumettre'),
            ),
          ],
        ),
      ),
    );
    if (mounted && result != null) {
      drafts[id] = result;
      await load(page, row: row, body: {'text': result});
    }
  }

  Future<void> decide(Data row, bool publish) async {
    String reason = '';
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          scrollable: true,
          title: Text(publish ? 'Publier cette réponse ?' : 'Motif du refus'),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              txt(row['text']),
              space,
              if (publish)
                txt(
                  'Confirmez que le texte respecte la famille et ne contient aucune donnée personnelle. Il sera visible sur le profil du répétiteur.',
                )
              else
                for (final choice in [
                  'Confidentialité',
                  'Propos inadaptés',
                  'Hors sujet',
                ])
                  ChoiceChip(
                    label: Text(choice),
                    selected: reason == choice,
                    onSelected: (_) => update(() => reason = choice),
                  ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: publish || reason.isNotEmpty
                  ? () => Navigator.pop(ctx, true)
                  : null,
              child: const Text('Confirmer'),
            ),
          ],
        ),
      ),
    );
    if (mounted && accepted == true) {
      await load(1, row: row, body: {'publish': publish, 'reason': reason});
    }
  }

  Widget card(Data row) {
    final state = row['state'];
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            children: [
              bold(row['subject'], 17),
              bold('★ ${row['rating']} / 5', 16, green),
            ],
          ),
          txt('${dateStr(row['at'])} GMT', 13, muted),
          space,
          txt(row['review']),
          if (state != 'none') ...[
            space,
            panel(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  bold(switch (state) {
                    'published' => 'Réponse publiée',
                    'declined' => 'Réponse refusée · ${row['reason']}',
                    _ =>
                      support
                          ? 'Réponse à examiner'
                          : 'En attente de relecture',
                  }, 14),
                  gap,
                  txt(row['text'], 15, ink, FontWeight.w500),
                ],
              ),
              padding: 12,
              color: state == 'published' ? mint : paper,
            ),
          ],
          if (teacher && state == 'none') ...[
            gap,
            button(
              'Répondre',
              () => reply(row),
              secondary: true,
              icon: Icons.reply,
            ),
          ],
          if (support) ...[
            space,
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                button('Publier', () => decide(row, true)),
                button('Refuser', () => decide(row, false), secondary: true),
              ],
            ),
          ],
        ],
      ),
      padding: 16,
    );
  }

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 760),
      child: ListView(
        key: ValueKey(page),
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(
                child: bold(
                  support
                      ? 'Réponses à relire'
                      : teacher
                      ? 'Avis reçus'
                      : 'Mes avis vérifiés',
                  21,
                ),
              ),
              IconButton(
                tooltip: 'Actualiser',
                onPressed: busy ? null : () => load(page),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          txt(
            support
                ? 'Contrôlez les réponses qui vous sont attribuées. Une publication devient visible sur le profil.'
                : 'Seules les séances terminées dont l’avis est visible figurent ici.',
            14,
            muted,
          ),
          space,
          if (busy)
            const LinearProgressIndicator()
          else if (error != null) ...[
            txt(error!),
            gap,
            button('Réessayer', () => load(page)),
          ] else ...[
            if (rows.isEmpty)
              txt(
                support
                    ? 'Aucune réponse à examiner.'
                    : 'Aucun avis à afficher.',
              ),
            for (final row in rows) ...[card(row), space],
            if (page > 1 || more)
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (page > 1)
                    button('Précédent', () => load(page - 1), secondary: true),
                  txt('Page $page'),
                  if (more) button('Suivant', () => load(page + 1)),
                ],
              ),
          ],
        ],
      ),
    ),
  );
}
