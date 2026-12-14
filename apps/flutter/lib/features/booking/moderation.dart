part of '../../main.dart';

extension ReviewModeration on AppState {
  Future<void> moderationPanel() async {
    final expired = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ReviewPanel(api: api, role: role),
      ),
    );
    if (expired == true) throw SessionExpired();
  }
}

class ReviewPanel extends StatefulWidget {
  const ReviewPanel({super.key, required this.api, required this.role});
  final Api api;
  final String role;
  @override
  State<ReviewPanel> createState() => _ReviewPanelState();
}

class _ReviewPanelState extends State<ReviewPanel> {
  bool get support => widget.role == 'support';
  bool get author => widget.role == 'parent';
  bool loading = true;
  String? error;
  List<Data> rows = [];
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
      rows = [];
    });
    try {
      final result =
          await widget.api.call(support ? 'admin/reviews' : 'bookings') as List;
      if (!mounted) return;
      rows = result
          .cast<Data>()
          .where(
            (r) => support || r['rating'] != null || r['moderation'] != null,
          )
          .toList();
      if (support) rows.sort((a, b) => priority(a).compareTo(priority(b)));
    } on SessionExpired {
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      error = e.toString();
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  int priority(Data row) =>
      ['Signalé', 'Réexamen'].contains(row['state']) ? 0 : 1;
  Future<void> action(Data row, String kind) async {
    final appeal = kind == 'appeal';
    final item = appeal ? row['moderation'] : row;
    final id = item['id'];
    final route = support ? 'admin/reviews/$id' : 'reviews/$id/$kind';
    final result = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      constraints: const BoxConstraints(maxWidth: 540),
      builder: (ctx) => _ModerationForm(
        kind: kind,
        submit: (text) async {
          await widget.api.call(route, {
            'version': item['version'],
            if (support) ...{
              'hide': kind == 'hide',
              'decision': text,
            } else
              'reason': text,
          });
        },
      ),
    );
    if (!mounted) return;
    if (result == 'expired') {
      Navigator.pop(context, true);
      return;
    }
    if (result == 'success') {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            support
                ? 'Décision enregistrée.'
                : appeal
                ? 'Demande de réexamen transmise.'
                : 'Avis retiré en attendant la décision.',
          ),
        ),
      );
      await load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final heading = support
        ? 'Modération des avis'
        : author
        ? 'Avis déposés'
        : 'Avis reçus';
    final published = rows
        .where(
          (r) =>
              r['state'] == 'Terminée' &&
              (r['moderation'] == null ||
                  r['moderation']['state'] == 'Rétabli'),
        )
        .length;
    final waiting = rows.where((r) => priority(r) == 0).length;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Avis'),
        actions: [
          IconButton(
            tooltip: 'Actualiser',
            onPressed: loading ? null : load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
              itemCount: rows.length + 1,
              separatorBuilder: (_, _) => space,
              itemBuilder: (ctx, i) {
                if (i != 0) return card(rows[i - 1]);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    bold(heading, 26),
                    space,
                    if (loading)
                      const LinearProgressIndicator()
                    else if (error != null) ...[
                      txt(error!, 15, Theme.of(context).colorScheme.error),
                      space,
                      button('Réessayer', load),
                    ] else if (rows.isEmpty)
                      txt(
                        support
                            ? 'Aucun avis à examiner.'
                            : author
                            ? 'Une fois le cours terminé, vous pouvez laisser un avis dans Mes séances.'
                            : 'Aucun avis reçu pour le moment.',
                      )
                    else ...[
                      badge(
                        support
                            ? '$waiting dossier${waiting == 1 ? '' : 's'} à traiter'
                            : '$published avis publié${published == 1 ? '' : 's'}',
                        icon: support
                            ? Icons.flag_outlined
                            : Icons.star_outline,
                      ),
                      gap,
                      txt(
                        support
                            ? 'Seuls les dossiers attribués sont affichés. Examinez le texte et motivez chaque décision.'
                            : 'Un avis par séance terminée. Les avis signalés sont retirés pendant leur examen.',
                        14,
                        muted,
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget card(Data row) {
    final m = support ? row : row['moderation'] as Data?;
    final state =
        m?['state'] ?? (row['state'] == 'Terminée' ? 'Publié' : 'Retiré');
    final published =
        (support || row['state'] == 'Terminée') &&
        (state == 'Publié' || state == 'Rétabli');
    final review = row['review'] ?? '';
    final decision = m?['decision'] ?? '';
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              badge(
                state,
                bg: published ? mint : warm,
                fg: published ? green : ink,
              ),
              if ((support || author || published) && row['rating'] != null)
                Semantics(
                  label: "Note de ${row['rating']} sur 5",
                  excludeSemantics: true,
                  child: badge(
                    "${row['rating']} / 5",
                    bg: paper,
                    fg: ink,
                    icon: Icons.star_rounded,
                  ),
                ),
            ],
          ),
          if (!support) ...[
            space,
            bold([row['subject'], if (author) row['tutor']].join(' · '), 18),
            txt(dateStr(row['start']), 14, muted),
          ],
          if (review != '' && (support || author || published)) ...[
            space,
            txt(review, 16),
          ],
          if (m != null) ...[
            space,
            SelectableText(
              "Dossier ${m['id']}",
              style: const TextStyle(fontSize: 14, color: muted),
            ),
            if (support) ...[
              gap,
              bold('Motif du signalement', 14, green),
              txt(row['reason']),
              if ((row['appeal'] ?? '') != '') ...[
                gap,
                bold('Motif du réexamen', 14, green),
                txt(row['appeal']),
              ],
            ],
            if ((author || support) && decision != '') ...[
              gap,
              bold('Décision motivée', 14, green),
              txt(decision),
            ],
          ],
          if (support && priority(row) == 0) ...[
            space,
            button('Rétablir l’avis', () => action(row, 'restore')),
            gap,
            button(
              state == 'Réexamen' ? 'Confirmer le masquage' : 'Masquer l’avis',
              () => action(row, 'hide'),
              secondary: true,
            ),
          ] else if (author && state == 'Masqué') ...[
            space,
            button(
              'Demander un réexamen',
              () => action(row, 'appeal'),
              secondary: true,
            ),
          ] else if (widget.role == 'teacher' &&
              m == null &&
              published &&
              row['blocked'] != true) ...[
            space,
            button(
              'Signaler cet avis',
              () => action(row, 'report'),
              icon: Icons.flag_outlined,
              secondary: true,
            ),
          ],
        ],
      ),
    );
  }
}

class _ModerationForm extends StatefulWidget {
  const _ModerationForm({required this.kind, required this.submit});
  final String kind;
  final Future<void> Function(String text) submit;
  @override
  State<_ModerationForm> createState() => _ModerationFormState();
}

class _ModerationFormState extends State<_ModerationForm> {
  final form = GlobalKey<FormState>();
  String text = '';
  bool sending = false;
  String? error;
  Future<void> send() async {
    if (sending || !form.currentState!.validate()) return;
    setState(() {
      sending = true;
      error = null;
    });
    try {
      await widget.submit(text.trim());
      if (mounted) Navigator.pop(context, 'success');
    } on SessionExpired {
      if (mounted) Navigator.pop(context, 'expired');
    } catch (e) {
      if (mounted)
        setState(() {
          sending = false;
          error = e.toString();
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final (title, hint) = switch (widget.kind) {
      'message-report' => (
        'Signaler ce message',
        'Le message sera masqué pendant son examen. Pour arrêter les échanges, choisissez « Bloquer et signaler » dans la discussion.',
      ),
      'message-restore' => (
        'Rétablir le message',
        'Le message redeviendra visible si la discussion reste accessible. Votre décision sera transmise à l’auteur. Le blocage éventuel reste actif.',
      ),
      'message-hide' => (
        'Maintenir le message masqué',
        'Votre décision sera transmise à l’auteur. Ne révélez aucune information sur la personne qui a signalé le message.',
      ),
      'report' => (
        'Signaler cet avis',
        'L’avis sera retiré dès le signalement, en attendant l’examen par l’assistance.',
      ),
      'appeal' => (
        'Demander un réexamen',
        'Vous pouvez contester la décision une fois. Précisez les éléments à réexaminer.',
      ),
      'restore' => (
        'Rétablir l’avis',
        'Le texte et la note seront de nouveau publics. La décision motivée sera transmise au parent.',
      ),
      _ => (
        'Maintenir l’avis masqué',
        'Le texte et la note resteront retirés. La décision motivée sera transmise au parent.',
      ),
    };
    return PopScope(
      canPop: !sending,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          24,
          20,
          24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Form(
          key: form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              bold(title, 21),
              space,
              txt(hint),
              gap,
              txt(
                'N’indiquez ni nom d’enfant, ni adresse, ni téléphone.',
                14,
                muted,
              ),
              space,
              TextFormField(
                enabled: !sending,
                minLines: 3,
                maxLines: 6,
                maxLength: 500,
                decoration: const InputDecoration(
                  labelText: 'Motif',
                  errorMaxLines: 3,
                ),
                onChanged: (v) => text = v,
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Indiquez votre motif.' : null,
              ),
              if (error != null) ...[
                Semantics(
                  liveRegion: true,
                  child: txt(error!, 14, Theme.of(context).colorScheme.error),
                ),
                gap,
              ],
              button(sending ? 'Envoi…' : 'Confirmer', sending ? null : send),
              gap,
              button(
                'Annuler',
                sending ? null : () => Navigator.pop(context),
                secondary: true,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
