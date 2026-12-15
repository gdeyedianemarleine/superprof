part of '../../main.dart';

const actions = {
  'counter': 'Proposer un autre horaire',
  'accept': 'Accepter cet horaire',
  'refuse': 'Refuser',
  'cancel': 'Annuler sans frais',
  'depart': 'Signaler le départ',
  'delay': 'Annoncer un retard',
  'arrive': 'Signaler l’arrivée',
  'pin': 'Afficher un code',
  'start': 'Démarrer le cours',
  'report': 'Déposer un bilan',
  'followup': 'Partager le résultat',
  'finish': 'Valider la séance',
  'paid': 'Déclarer le paiement',
  'received': 'Confirmer la réception',
  'review': 'Donner mon avis',
  'dispute': 'Contester',
  'absence': 'Signaler une absence',
  'absence_reply': 'Répondre à la déclaration',
  'block': 'Bloquer et signaler',
  'message': 'Nouveau message',
  'meeting': 'Voir le rendez-vous',
  'contact': 'Afficher le nom et le téléphone du répétiteur',
  'online_request': 'Demander un cours en ligne à titre exceptionnel',
  'online_withdraw': 'Retirer ma demande de cours en ligne',
  'online_reply': 'Répondre à la demande de cours en ligne',
};
String actionName(String x) => actions[x] ?? x;

extension BookingView on AppState {
  bool canReplace(Data b) =>
      parent &&
      b['state'] == 'Annulée' &&
      b['blocked'] != true &&
      b['id'] is String &&
      b['child'] is String &&
      b['subject'] is String &&
      b['grade'] is String &&
      b['price']?['duration'] is int;

  Future<void> findReplacement(Data b) async {
    if (!canReplace(b)) return;
    // Never replay a quote, private notes, a teacher identity or a past consent.
    await _replaySearch(
      {
        'subjects': [b['subject']],
        'grade': b['grade'],
        'duration': b['price']['duration'],
        'radius': radius,
        'budget': budget,
        'planned': false,
      },
      replacementChild: b['child'],
      replacement: b['id'],
    );
  }

  List<String> possible(Data b) {
    final s = b['state'];
    final pendingAbsence =
        b['absence'] != null && b['absence']['state'] != 'Clôturé';
    if (s == 'En revue' || b['blocked'] == true) return [];
    final online = b['online_request'];
    final upcoming =
        s == 'Confirmée' && DateTime.now().isBefore(DateTime.parse(b['start']));
    return [
      if (parent &&
          b['can_contact'] == true &&
          ['Confirmée', 'En route', 'Sur place', 'En cours'].contains(s))
        'contact',
      if (upcoming && parent && b['can_request_online'] == true)
        'online_request',
      if (upcoming && parent && ['requested', 'interested'].contains(online))
        'online_withdraw',
      if (upcoming &&
          teacher &&
          online == 'requested' &&
          b['can_reply_online'] == true)
        'online_reply',
      if ((!parent && s == 'En attente') ||
          (parent && s == 'Contre-proposition'))
        'accept',
      if (!parent && s == 'En attente') ...['counter', 'refuse'],
      if (!parent &&
          ['Confirmée', 'En route', 'Sur place', 'En cours'].contains(s))
        'meeting',
      if (!parent && s == 'Confirmée') 'depart',
      if (!parent && s == 'En route') 'arrive',
      if (!parent && ['Confirmée', 'En route'].contains(s)) 'delay',
      if (s == 'Sur place') parent ? 'pin' : 'start',
      if (!parent && s == 'En cours') 'report',
      if (parent && s == 'À valider') 'finish',
      if (s == 'Terminée') ...[
        if (!pendingAbsence &&
            parent &&
            b['payment'] == '' &&
            ['', 'error', 'cancelled'].contains(b['checkout'] ?? ''))
          'paid',
        if (!pendingAbsence && !parent && b['payment'] == 'Déclaré payé')
          'received',
        if (parent && b['rating'] == null) 'review',
      ],
      if (['Confirmée', 'En route', 'Sur place'].contains(s) ||
          (parent && ['En attente', 'Contre-proposition'].contains(s)))
        'cancel',
      if (b['absence']?['can_reply'] == true) 'absence_reply',
      if (b['absence'] == null &&
          ['Confirmée', 'Sur place'].contains(s) &&
          !DateTime.now().isBefore(
            DateTime.parse(b['start']).add(const Duration(minutes: 15)),
          ))
        'absence',
      'dispute',
    ];
  }

  Future<void> act(Data b, String x, {String? messageId}) async {
    final base = "bookings/${b['id']}";
    if (x == 'contact') {
      if (!possible(b).contains(x)) return;
      final expired = await sheet<bool>(
        'Coordonnées du répétiteur',
        (_) => TutorContact(
          expires: DateTime.parse(
            b['start'],
          ).add(Duration(minutes: b['price']['duration'])),
          load: () async => await api.call('$base/contact') as Data,
        ),
      );
      if (expired == true) throw SessionExpired();
      return;
    }
    if (x.startsWith('online_')) {
      if (!possible(b).contains(x)) return;
      final answer = await sheet<bool>(
        actionName(x),
        (_) => OnlineRequestChoice(action: x),
      );
      if (answer == null) return;
      await api.call('$base/actions', {
        'action': x,
        'version': b['version'],
        if (x == 'online_reply') 'interested': answer,
      });
      bookings = await api.call('bookings');
      say('La séance reste prévue à domicile.');
      return;
    }
    if (x == 'meeting') {
      final m = await api.call('$base/meeting');
      await sheet(
        'Rendez-vous',
        (ctx) =>
            SelectableText("${m['instructions']} · ${m['lat']}, ${m['lon']}"),
      );
      return;
    }
    if ((x == 'chat' || x == 'message') &&
        (staff || b['blocked'] == true || b['state'] == 'En revue')) {
      return;
    }
    if (x == 'message') {
      final current = generation;
      final sent = await sheet<String>(
        tr('Nouveau message', 'New message'),
        (_) => QuickMessageForm(
          parent: parent,
          english: english,
          state: b['state'],
          send: (text) async {
            if (!mounted || generation != current) throw SessionExpired();
            await api.call('$base/actions', {
              'action': 'message',
              'version': b['version'],
              'text': text,
            });
          },
        ),
      );
      if (!mounted || current != generation) return;
      if (sent == 'expired') throw SessionExpired();
      if (sent == 'sent') {
        say(tr('Message envoyé.', 'Message sent.'));
        final fresh = await api.call('bookings');
        if (mounted && current == generation) bookings = fresh;
      }
      return;
    }
    if (x == 'chat') {
      final current = generation;
      final messages = await api.call('$base/messages');
      if (!mounted || current != generation) return;
      String? reportedId;
      final v = await sheet<String>(
        'Discussion entre adultes',
        (ctx) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (messages.isEmpty)
              txt('Aucun message. Évitez de communiquer votre adresse ici.'),
            for (final m in messages) ...[
              MessageBubble(
                message: m,
                block: () {
                  reportedId = m['id'];
                  Navigator.pop(ctx, 'block');
                },
                report: () async {
                  final result = await _messageAction(ctx, api, m, 'report');
                  if (ctx.mounted && result != null) Navigator.pop(ctx, result);
                },
              ),
              gap,
            ],
            space,
            button('Écrire', () => Navigator.pop(ctx, 'message')),
            gap,
            button(
              'Bloquer et signaler',
              () => Navigator.pop(ctx, 'block'),
              secondary: true,
            ),
          ],
        ),
      );
      if (!mounted || current != generation) return;
      if (v == 'expired') throw SessionExpired();
      if (v == 'success') {
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Message masqué et transmis à l’assistance.'),
            ),
          );
        return;
      }
      if (v != null) await act(b, v, messageId: reportedId);
      return;
    }
    final fields = <String, Map<String, String>>{
      'review': {'rating': 'Note de 1 à 5', 'text': 'Votre avis'},
      'delay': {'minutes': 'Retard en minutes'},
      'counter': {'start': 'Heure à Abidjan (HH:MM)'},
      'start': {'code': 'Code à 6 chiffres'},
      'dispute': {'reason': 'Motif'},
    };
    final d = <String, dynamic>{'action': x, 'version': b['version']};
    if ([
      'finish',
      'report',
      'followup',
      'block',
      'cancel',
      'absence',
      'absence_reply',
    ].contains(x)) {
      final sent = await sheet<bool>(
        actionName(x),
        (ctx) => LessonForm(
          api: api,
          booking: b,
          action: x,
          submit: (data) async {
            final response = await api.call('$base/actions', {
              ...d,
              ...data,
              if (messageId != null) 'message_id': messageId,
            });
            if (x == 'block' && mounted) {
              change(() {
                b['blocked'] = true;
                b['state'] = 'En revue';
                b['tickets'] = [
                  ...?b['tickets'],
                  if (response['ticket'] != null)
                    {'id': response['ticket'], 'state': 'Ouvert'},
                ];
              });
            }
          },
        ),
      );
      if (sent == true) {
        if (x == 'block')
          say('Signalement transmis. Consultez votre dossier dans Séances.');
        if (x == 'followup') say('Merci pour votre retour.');
        if (x == 'cancel') say('Séance annulée sans frais.');
        if (x == 'absence') say('Déclaration transmise à l’assistance.');
        if (x == 'absence_reply') say('Réponse transmise à l’assistance.');
        bookings = await api.call('bookings');
      }
      return;
    }
    if (x == 'refuse') {
      final reason = await choose('Motif', [
        'Indisponible',
        'Trajet impossible',
      ]);
      if (reason == null) return;
      d['reason'] = reason;
    } else if (x != 'pin') {
      final data = await form(
        actionName(x),
        fields[x] ?? {},
        action: 'Confirmer',
        note: x == 'review'
            ? 'Votre note et votre avis seront publics. Ne mentionnez ni enfant, ni école, ni adresse, ni coordonnées.'
            : x == 'accept'
            ? 'Je confirme que l’heure d’arrivée du ${dateStr(b['start'])} est possible.'
            : "${b['subject']} · ${money(b['price']['total'])}",
      );
      if (data == null) return;
      d.addAll(data);
      if (x == 'delay') {
        final delay = int.tryParse(d['minutes']);
        if (delay == null || delay < 1 || delay > 120)
          throw 'Indiquez un retard de 1 à 120 minutes.';
        d['minutes'] = delay;
      }
      if (x == 'review') {
        final rating = int.tryParse(d['rating']);
        if (rating == null || rating < 1 || rating > 5)
          throw 'Choisissez une note de 1 à 5.';
        d['rating'] = rating;
      }
      if (x == 'counter')
        d['start'] = "${b['start'].substring(0, 10)}T${d['start']}:00Z";
      if (x == 'accept') d['arrivalConfirmed'] = true;
    }
    final response = await api.call('$base/actions', d);
    if (x == 'pin')
      await sheet(
        'Code à communiquer sur place',
        (ctx) => Column(
          children: [
            bold(response['code'], 32),
            txt('Usage unique · Valable 10 minutes'),
          ],
        ),
      );
    bookings = await api.call('bookings');
  }

  Future<void> focusLessons(LessonFocus focus) async {
    if (staff || !focus.forRole(parent)) return;
    change(() => lessonFocus = focus);
    await visit(1);
  }

  Widget lessons(bool chat) => LessonHistory(
    key: ValueKey('$generation-$chat-$lessonFocus'),
    initialFocus: chat ? null : lessonFocus,
    bookings: bookings,
    chat: chat,
    english: english,
    parent: parent,
    open: () => run(() => visit(0)),
    buildCard: (b) => lessonCard(b, chat),
  );

  Widget lessonCard(Data b, bool chat) {
    final review = b['state'] == 'En revue';
    final blocked = review || b['blocked'] == true;
    final history = b['history'] as List? ?? [];
    final tickets = b['tickets'] as List? ?? [];
    final report = b['report'] as Map? ?? {};
    final prompt = b['exercise'] as String? ?? '';
    final objective = b['objective'] as String? ?? '';
    final due = DateTime.tryParse(b['followup_at'] ?? '');
    final result = observationLabels[b['result']];
    final options = possible(b);
    final absence = blocked ? null : b['absence'] as Data?;
    final cancelledBy = b['cancelled_by'];
    void dispatch(String action) => run(() => act(b, action));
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
                b['state'],
                bg: review ? warm : mint,
                fg: review ? ink : green,
              ),
              if (!chat) bold(money(b['price']['total']), 18, green),
            ],
          ),
          gap,
          bold("${b['subject']} · ${parent ? b['tutor'] : b['area']}", 20),
          txt(
            [
              if ((b['nickname'] ?? '') != '') b['nickname'],
              dateStr(b['start']),
              "${b['price']['duration']} min",
            ].join(' · '),
            14,
            muted,
          ),
          gap,
          Row(
            children: [
              const Icon(Icons.home_outlined, size: 18, color: green),
              gap,
              Flexible(child: bold('À domicile', 15, green)),
            ],
          ),
          if (!chat &&
              !blocked &&
              onlineStatus[b['online_request']] != null) ...[
            gap,
            txt(onlineStatus[b['online_request']]!, 14),
            if (['requested', 'interested'].contains(b['online_request']))
              txt(onlineNotice, 14, muted),
          ],
          if (review) ...[
            space,
            bold('Examen par l’assistance', 16),
            gap,
            txt(
              'La séance est suspendue. Les échanges et l’accès au lieu sont interrompus.',
              14,
              muted,
            ),
          ],
          if (!chat && !review) ...[
            if (['En attente', 'Contre-proposition'].contains(b['state']))
              txt("Réponse avant le ${dateStr(b['deadline'])}"),
            if (b['state'] == 'Annulée') ...[
              space,
              bold(switch (cancelledBy) {
                'parent' => 'Annulation par le parent',
                'teacher' => 'Annulation par l’enseignant',
                _ => 'Séance annulée',
              }),
              txt('Frais d’annulation · 0 F CFA', 15, green),
              if (canReplace(b)) ...[
                gap,
                button(
                  tr('Chercher un remplaçant', 'Find another tutor'),
                  busy ? null : () => findReplacement(b),
                  icon: Icons.person_search_outlined,
                ),
              ],
              if (!blocked &&
                  cancelledBy == role &&
                  (b['cancel_reason'] ?? '') != '')
                txt("Votre motif · ${b['cancel_reason']}"),
            ],
            if (absence != null) ...[
              space,
              panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    bold("Absence · ${absence['state']}", 17),
                    gap,
                    txt(
                      absence['author'] == role
                          ? 'Vous avez déclaré une absence.'
                          : 'L’autre personne a déclaré une absence.',
                    ),
                    if (absence['author'] == role &&
                        (absence['reason'] ?? '') != '')
                      txt("Votre déclaration · ${absence['reason']}"),
                    if (absence['author'] != role &&
                        (absence['reply'] ?? '') != '')
                      txt("Votre réponse · ${absence['reply']}"),
                    if ((absence['decision'] ?? '') != '') ...[
                      gap,
                      bold('Décision de l’assistance', 15),
                      txt(absence['decision']),
                    ],
                    gap,
                    txt(
                      absence['state'] == 'Clôturé'
                          ? 'Aucun débit automatique'
                          : 'Déclarations de paiement suspendues pendant l’examen. Aucun débit automatique.',
                      14,
                      green,
                    ),
                    if (options.contains('absence_reply')) ...[
                      space,
                      button(
                        actionName('absence_reply'),
                        () => dispatch('absence_reply'),
                      ),
                    ],
                  ],
                ),
                color: paper,
                padding: 14,
              ),
            ],
            if ((b['payment'] ?? '') != '')
              txt(
                b['payment'] == 'Couvert par abonnement'
                    ? (parent
                          ? 'Séance décomptée de votre abonnement'
                          : 'Couvert par abonnement · versement à vérifier')
                    : b['payment'] == 'Confirmé par Jèko'
                    ? 'Paiement confirmé par Jèko'
                    : "${b['payment']} · Paiement direct, sans preuve bancaire",
              ),
            if (teacher &&
                !chat &&
                !blocked &&
                b['state'] == 'En cours' &&
                b['id'] is String &&
                b['price']?['duration'] is int) ...[
              space,
              LessonClock(
                key: ValueKey(b['id']),
                store: lessonClocks,
                lesson: b['id'],
                generation: generation,
                minutes: b['price']['duration'],
                english: english,
              ),
            ],
            if ((parent || teacher) &&
                !chat &&
                !blocked &&
                b['state'] == 'En cours' &&
                b['id'] is String) ...[
              space,
              LessonExtension(
                key: ValueKey('extension-${b["id"]}'),
                api: api,
                lesson: b['id'],
                parent: parent,
                store: lessonClocks,
                generation: generation,
                english: english,
              ),
            ],
            checkoutPanel(b),
            if (!blocked) ...refundControls(b),
            if (parent &&
                !blocked &&
                b["checkout"] == "success" &&
                b["payment"] == "Confirmé par Jèko") ...[
              gap,
              button(
                "Justificatif de paiement",
                () => run(() => paymentProof(b)),
                secondary: true,
                icon: Icons.receipt_long_outlined,
              ),
            ],
            if (!blocked) ...rescheduleControls(b),
            if (!blocked) ...materialControls(b),
            if (!blocked && parent && b['can_repeat'] == true) ...[
              gap,
              button(
                'Répéter chaque semaine',
                () => run(() => weekly(b)),
                secondary: true,
                icon: Icons.repeat,
              ),
            ],
            if (!blocked && b['state'] == 'Terminée') ...[
              gap,
              button(
                'Progression scolaire',
                () => run(() => assessment(b)),
                secondary: true,
                icon: Icons.trending_up,
              ),
            ],
            if (objective.isNotEmpty) ...[
              space,
              bold('Objectif du cours', 15, green),
              txt(objective),
            ],
            if (report.isNotEmpty) ...[
              space,
              bold('Bilan de séance', 18),
              gap,
              if (observationLabels.containsKey(b['observation']))
                badge(
                  'Pendant le cours · ${observationLabels[b['observation']]}',
                ),
              for (final entry in reportFields.entries)
                if (report.containsKey(entry.key)) ...[
                  gap,
                  bold(entry.value, 14, muted),
                  txt(report[entry.key].toString()),
                ],
            ],
            if (prompt.isNotEmpty) ...[
              space,
              panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    bold('Exercice à refaire à J+7', 16, green),
                    if (due != null)
                      txt(
                        'À partir du ${dateStr(due.toIso8601String())}',
                        14,
                        muted,
                      ),
                    space,
                    txt(prompt),
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: const Text('Voir la correction'),
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: txt(b['correction']),
                        ),
                      ],
                    ),
                    if (result != null) ...[
                      gap,
                      bold('Retour de la famille', 14),
                      txt(result),
                    ] else if (!blocked &&
                        parent &&
                        due != null &&
                        b['state'] == 'Terminée') ...[
                      gap,
                      txt(
                        b['reminder'] == true
                            ? 'Rappel demandé · Retour facultatif'
                            : 'Retour facultatif',
                        14,
                        muted,
                      ),
                      if (!DateTime.now().isBefore(due)) ...[
                        gap,
                        button(
                          actionName('followup'),
                          () => dispatch('followup'),
                          secondary: true,
                        ),
                      ],
                    ],
                  ],
                ),
                color: paper,
                padding: 14,
              ),
            ],
            if (history.isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('Chronologie'),
                children: [
                  for (final h in history)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: txt(actionName(h['action'])),
                      subtitle: Text(dateStr(h['created'])),
                    ),
                ],
              ),
          ],
          for (final ticket in tickets) ...[
            space,
            bold('Assistance · ${ticket['state']}', 15),
            SelectableText('Dossier ${ticket['id']}'),
            if ((ticket['decision'] ?? '') != '') txt(ticket['decision']),
          ],
          if (!chat && options.isNotEmpty) ...[
            space,
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final x in options.where((x) => x != 'absence_reply'))
                  button(
                    actionName(x),
                    () => dispatch(x),
                    secondary: ![
                      'accept',
                      'depart',
                      'arrive',
                      'report',
                      'start',
                      'pin',
                      'finish',
                      'paid',
                      'received',
                    ].contains(x),
                  ),
              ],
            ),
          ],
          if (!blocked) ...[
            space,
            button(
              'Ouvrir la discussion',
              () => dispatch('chat'),
              secondary: true,
            ),
            TextButton.icon(
              onPressed: () => dispatch('block'),
              icon: const Icon(Icons.shield_outlined, size: 18),
              label: const Text('Bloquer et signaler'),
            ),
          ] else if (!review) ...[
            gap,
            txt('Contact bloqué', 14, muted),
          ],
        ],
      ),
    );
  }
}

const reportFields = {
  'acquis': 'Acquis',
  'difficultés': 'Difficultés',
  'devoirs': 'Devoirs',
  'suite': 'Prochaine étape',
  'durée': 'Durée réelle (min)',
};
const observationLabels = {
  'seul': 'Réussi sans aide',
  'avec_indice': 'Réussi avec un indice',
  'a_reprendre': 'À retravailler',
  'non_observe': 'Non observé',
};

enum LessonFocus {
  quotes('Devis en attente', 'Pending quotes'),
  reschedule('Cours à reporter', 'Reschedule'),
  start('Code de début', 'Start code'),
  reports('Rapports de cours', 'Lesson reports'),
  payments('Paiements par séance', 'Lesson payments'),
  unpaid('Paiement à vérifier', 'Check payment'),
  help('Demander de l’aide', 'Get help'),
  tickets('Suivre mes tickets', 'My tickets');

  const LessonFocus(this.fr, this.en);
  final String fr, en;
  bool forRole(bool parent) => switch (this) {
    start || unpaid => !parent,
    payments => parent,
    _ => true,
  };
  bool matches(Data b) {
    final state = b['state'];
    final blocked = b['blocked'] == true || state == 'En revue';
    return switch (this) {
      quotes =>
        !blocked && (state == 'En attente' || state == 'Contre-proposition'),
      reschedule =>
        !blocked &&
            state == 'Confirmée' &&
            (DateTime.tryParse(b['start'] ?? '')?.isAfter(DateTime.now()) ??
                false),
      start => !blocked && state == 'Sur place',
      reports =>
        !blocked &&
            (state == 'En cours' || (b['report'] as Map?)?.isNotEmpty == true),
      payments => state == 'Terminée',
      unpaid =>
        !blocked &&
            state == 'Terminée' &&
            (b['payment'] == '' || b['payment'] == 'Déclaré payé'),
      help => !blocked,
      tickets => (b['tickets'] as List?)?.isNotEmpty == true,
    };
  }
}

class LessonHistory extends StatefulWidget {
  const LessonHistory({
    super.key,
    required this.bookings,
    required this.chat,
    this.english = false,
    required this.parent,
    required this.open,
    this.initialFocus,
    required this.buildCard,
  });
  final List bookings;
  final bool chat, parent, english;
  final VoidCallback open;
  final LessonFocus? initialFocus;
  final Widget Function(Data b) buildCard;
  @override
  State<LessonHistory> createState() => _LessonHistoryState();
}

class _LessonHistoryState extends State<LessonHistory> {
  late LessonFocus? focus = widget.initialFocus;
  final filters = <String, String>{};

  Widget focusPicker() => ActionChip(
    avatar: Icon(
      focus == null ? Icons.tune : Icons.check,
      size: 17,
      color: green,
    ),
    backgroundColor: focus == null ? Colors.white : mint,
    label: Text(widget.english ? focus?.en ?? 'Action' : focus?.fr ?? 'Action'),
    onPressed: () async {
      final choice = await showModalBottomSheet<LessonFocus>(
        context: context,
        useSafeArea: true,
        showDragHandle: true,
        builder: (ctx) => ListView(
          shrinkWrap: true,
          children: [
            for (final option in LessonFocus.values.where(
              (e) => e.forRole(widget.parent),
            ))
              ListTile(
                selected: focus == option,
                title: Text(widget.english ? option.en : option.fr),
                trailing: Text(
                  widget.bookings
                      .where((b) => option.matches(b))
                      .length
                      .toString(),
                ),
                onTap: () => Navigator.pop(ctx, option),
              ),
          ],
        ),
      );
      if (mounted && choice != null) setState(() => focus = choice);
    },
  );
  String value(Data b, String key) => key == 'month'
      ? DateTime.parse(b['start']).toUtc().toIso8601String().substring(0, 7)
      : b[key]?.toString() ?? '';
  static const months = [
    'janvier',
    'février',
    'mars',
    'avril',
    'mai',
    'juin',
    'juillet',
    'août',
    'septembre',
    'octobre',
    'novembre',
    'décembre',
  ];
  String label(Data b, String key) {
    final v = value(b, key);
    if (key == 'month')
      return '${months[int.parse(v.substring(5)) - 1]} ${v.substring(0, 4)}';
    if (key == 'child') return b['nickname'] ?? '';
    return v;
  }

  Widget filter(String key, String title) {
    final entries = <String, String>{
      for (final b in widget.bookings)
        if (value(b, key).isNotEmpty) value(b, key): label(b, key),
    };
    final chosen = filters[key];
    return ActionChip(
      avatar: Icon(
        chosen == null ? Icons.expand_more : Icons.check,
        size: 17,
        color: green,
      ),
      backgroundColor: chosen == null ? Colors.white : mint,
      label: Text(entries[chosen] ?? title),
      onPressed: () async {
        final picked = await showModalBottomSheet<String>(
          context: context,
          useSafeArea: true,
          showDragHandle: true,
          builder: (ctx) => ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            children: [
              bold(title, 19),
              ListTile(
                title: const Text('Tout afficher'),
                onTap: () => Navigator.pop(ctx, ''),
              ),
              for (final entry in entries.entries)
                ListTile(
                  selected: chosen == entry.key,
                  title: Text(entry.value),
                  onTap: () => Navigator.pop(ctx, entry.key),
                ),
            ],
          ),
        );
        if (picked == null || !mounted) return;
        setState(() {
          if (picked == '') {
            filters.remove(key);
          } else {
            filters[key] = picked;
          }
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.bookings
        .where(
          (b) =>
              widget.chat ||
              focus == null ||
              (focus!.forRole(widget.parent) && focus!.matches(b)),
        )
        .where((b) => filters.entries.every((e) => value(b, e.key) == e.value))
        .toList();
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView.separated(
          padding: const EdgeInsets.all(20),
          itemCount: list.length + 1,
          separatorBuilder: (_, _) => space,
          itemBuilder: (ctx, index) {
            if (index != 0) {
              final b = list[index - 1];
              return KeyedSubtree(
                key: ValueKey(b['id']),
                child: widget.buildCard(b),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                bold(
                  widget.chat
                      ? 'Messages'
                      : (widget.english ? 'My lessons' : 'Mes séances'),
                  27,
                ),
                space,
                if (widget.bookings.isEmpty) ...[
                  txt(
                    widget.english
                        ? 'No lessons yet.'
                        : 'Aucune séance pour le moment.',
                  ),
                  space,
                  button(
                    widget.parent
                        ? 'Trouver un répétiteur'
                        : 'Ma disponibilité',
                    widget.open,
                  ),
                ] else if (!widget.chat) ...[
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (widget.parent)
                        filter('child', widget.english ? 'Child' : 'Enfant'),
                      filter('month', widget.english ? 'Month' : 'Mois'),
                      filter('state', widget.english ? 'Status' : 'État'),
                      focusPicker(),
                      if (filters.isNotEmpty || focus != null)
                        TextButton(
                          onPressed: () => setState(() {
                            filters.clear();
                            focus = null;
                          }),
                          child: const Text('Réinitialiser'),
                        ),
                    ],
                  ),
                  if (focus == LessonFocus.help || focus == LessonFocus.unpaid)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: txt(
                        widget.english
                            ? 'Select Dispute on the lesson to contact support. Never share a payment code.'
                            : 'Choisissez « Contester » sur la séance concernée. Expliquez la difficulté sans communiquer de code de paiement.',
                        14,
                        muted,
                      ),
                    ),
                  if (list.isEmpty) ...[
                    space,
                    txt('Aucune séance ne correspond aux filtres.'),
                  ],
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Le bilan reste en mémoire dans le formulaire en cas d’échec du réseau.
class LessonForm extends StatefulWidget {
  final Api? api;
  const LessonForm({
    this.api,
    super.key,
    required this.action,
    required this.booking,
    required this.submit,
  });
  final String action;
  final Data booking;
  final Future<void> Function(Data data) submit;
  @override
  State<LessonForm> createState() => _LessonFormState();
}

class _LessonFormState extends State<LessonForm> {
  Map<String, String> prompts = {};
  final formKey = GlobalKey<FormState>();
  final fields = <String, dynamic>{};
  bool exercise = false, reminder = false, sending = false;
  String? error, level;
  Widget input(
    String field,
    String title, {
    int max = 800,
    bool optional = false,
  }) {
    final duration = field == 'durée';
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          bold(title, 15),
          gap,
          TextFormField(
            key: ValueKey(field),
            initialValue:
                fields[field] ??
                (duration
                    ? widget.booking['price']['duration'].toString()
                    : null),
            keyboardType: duration
                ? TextInputType.number
                : TextInputType.multiline,
            minLines: duration ? 1 : 2,
            maxLines: duration ? 1 : 5,
            maxLength: max,
            decoration: InputDecoration(
              counterText: '',
              hintText: prompts[field] ?? (optional ? 'Facultatif' : null),
              hintMaxLines: 3,
            ),
            onChanged: (v) => fields[field] = v,
            validator: (v) {
              final raw = (v ?? '').trim();
              if (!optional && raw.isEmpty) return 'Champ requis';
              if (duration && (int.tryParse(raw) ?? 0) <= 0)
                return 'Nombre de minutes requis';
              return null;
            },
            onSaved: (v) => fields[field] = v?.trim() ?? '',
          ),
        ],
      ),
    );
  }

  Future<void> submit() async {
    if (sending) return;
    if (!formKey.currentState!.validate()) return;
    formKey.currentState!.save();
    final data = <String, dynamic>{};
    switch (widget.action) {
      case 'report':
        for (final k in reportFields.keys) {
          data[k] = fields[k];
        }
        if (exercise)
          data.addAll({
            'exercise': fields['exercise'],
            'observation': level,
            'correction': fields['correction'],
          });
      case 'finish':
        data['reminder'] = reminder;
      case 'followup':
        data['result'] = level;
      case 'cancel':
      case 'absence':
      case 'absence_reply':
        data['reason'] = fields['reason'];
      case 'block':
        data['reason'] = (fields['reason'] ?? '') == ''
            ? 'Signalement de sécurité'
            : fields['reason'];
    }
    setState(() {
      error = null;
      sending = true;
    });
    try {
      await widget.submit(data);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted)
        setState(() {
          error = e.toString();
          sending = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.booking;
    final report = widget.action == 'report';
    final block = widget.action == 'block';
    final finish = widget.action == 'finish';
    final cancel = widget.action == 'cancel';
    final reply = widget.action == 'absence_reply';
    return Form(
      key: formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (cancel || reply || widget.action == 'absence') ...[
            bold("${b['subject']} · ${dateStr(b['start'])}", 17),
            space,
            if (cancel) ...[
              bold('Frais d’annulation · 0 F CFA', 18, green),
              gap,
              txt(
                'Le créneau sera libéré et les rappels supprimés. L’accès au lieu sera fermé. Une adresse déjà consultée peut avoir été mémorisée.',
              ),
            ] else ...[
              bold('Aucun débit automatique', 17, green),
              gap,
              txt(
                reply
                    ? 'Présentez votre version des faits à l’assistance. Vous ne pouvez répondre qu’une seule fois.'
                    : 'Le délai de 15 minutes est écoulé. L’assistance examinera la déclaration et la réponse de l’autre personne.',
              ),
            ],
            space,
            txt(
              'Évitez tout nom d’enfant, adresse ou numéro de téléphone.',
              14,
              muted,
            ),
            gap,
            input(
              'reason',
              cancel
                  ? 'Motif de l’annulation'
                  : reply
                  ? 'Votre réponse'
                  : 'Que s’est-il passé ?',
              max: cancel ? 100 : 500,
            ),
          ] else if (block) ...[
            txt(
              'Le contact sera bloqué et l’assistance examinera la séance. Une adresse déjà consultée peut avoir été mémorisée.',
            ),
            space,
            input(
              'reason',
              'Que souhaitez-vous signaler ?',
              max: 500,
              optional: true,
            ),
          ] else ...[
            bold(b['subject'], 18, green),
            if ((b['objective'] ?? '') != '') txt(b['objective']),
            space,
            if (report) ...[
              if (widget.api != null)
                TemplatePicker(
                  api: widget.api!,
                  onChanged: (v) => setState(() => prompts = v),
                ),
              for (final entry in reportFields.entries)
                input(
                  entry.key,
                  entry.value,
                  max: entry.key == 'durée' ? 4 : 800,
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: bold('Préparer un exercice à J+7'),
                subtitle: const Text(
                  'Facultatif · La famille pourra partager le résultat une semaine après la validation du bilan.',
                ),
                value: exercise,
                onChanged: (v) => setState(() => exercise = v),
              ),
              if (exercise) ...[
                space,
                input('exercise', 'Énoncé à refaire', max: 400),
                input('correction', 'Correction expliquée', max: 400),
              ],
            ],
            if (finish) ...[
              txt(
                'Je confirme que la séance a eu lieu et que le bilan correspond au travail réalisé. Le paiement est déclaré séparément.',
              ),
              if ((b['exercise'] ?? '') != '')
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Me rappeler l’exercice dans 7 jours'),
                  value: reminder,
                  onChanged: (v) => setState(() => reminder = v ?? false),
                ),
            ],
            if ((report && exercise) || widget.action == 'followup') ...[
              if (!report) ...[
                txt(
                  'Ce retour est facultatif et ne peut être envoyé qu’une fois. Il ne constitue pas une note.',
                ),
                space,
                txt(b['exercise']),
                space,
              ],
              bold(report ? 'Pendant la séance' : 'Résultat de l’exercice', 16),
              FormField<String>(
                initialValue: level,
                validator: (v) =>
                    v == null ? 'Sélectionnez une observation.' : null,
                builder: (state) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final choice in observationLabels.entries)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        selected: state.value == choice.key,
                        leading: Icon(
                          state.value == choice.key
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                        ),
                        title: Text(choice.value),
                        onTap: () {
                          state.didChange(choice.key);
                          level = choice.key;
                        },
                      ),
                    if (state.hasError)
                      txt(
                        state.errorText!,
                        14,
                        Theme.of(context).colorScheme.error,
                      ),
                  ],
                ),
              ),
            ],
          ],
          if (error != null)
            Semantics(
              liveRegion: true,
              child: txt(error!, 14, Theme.of(context).colorScheme.error),
            ),
          space,
          button(
            sending
                ? 'Envoi en cours…'
                : cancel
                ? 'Confirmer l’annulation'
                : reply
                ? 'Envoyer ma réponse'
                : widget.action == 'absence'
                ? 'Déclarer l’absence'
                : block
                ? 'Bloquer et signaler maintenant'
                : finish
                ? 'Valider la séance'
                : 'Envoyer',
            sending ? null : submit,
          ),
        ],
      ),
    );
  }
}

const onlineStatus = {
  'requested': 'Cours en ligne demandé · En attente de réponse',
  'interested': 'Cours en ligne · Accord de principe du répétiteur',
  'declined': 'Cours en ligne · Demande refusée',
  'withdrawn': 'Cours en ligne · Demande retirée',
};
const onlineNotice =
    'MINPROF ne propose pas encore de visioconférence. La séance reste à domicile, au même lieu et au même prix.';

class OnlineRequestChoice extends StatelessWidget {
  const OnlineRequestChoice({super.key, required this.action});
  final String action;

  @override
  Widget build(BuildContext context) {
    final reply = action == 'online_reply';
    final withdraw = action == 'online_withdraw';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        txt(
          reply
              ? 'Le parent souhaite exceptionnellement un cours en ligne. Votre réponse vaut uniquement avis de principe.'
              : withdraw
              ? 'Vous retirez uniquement la demande de cours en ligne.'
              : 'Souhaitez-vous demander au répétiteur si un cours en ligne serait envisageable pour cette séance ? Son avis ne modifie pas la réservation.',
        ),
        gap,
        txt(onlineNotice, 15, muted),
        space,
        button(
          reply
              ? 'Donner mon accord de principe'
              : withdraw
              ? 'Retirer la demande'
              : 'Envoyer la demande',
          () => Navigator.pop(context, true),
        ),
        if (reply) ...[
          gap,
          button(
            'Refuser le cours en ligne',
            () => Navigator.pop(context, false),
            secondary: true,
          ),
        ],
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
      ],
    );
  }
}

/// Aucune coordonnée dans la réservation, le cache de l’application ou la navigation.
class TutorContact extends StatefulWidget {
  const TutorContact({super.key, required this.load, this.expires});
  final DateTime? expires;
  final Future<Data> Function() load;
  @override
  State<TutorContact> createState() => _TutorContactState();
}

class _TutorContactState extends State<TutorContact>
    with WidgetsBindingObserver {
  Data? contact;
  bool failed = false;
  Timer? timeout;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(load());
  }

  Future<void> load() async {
    try {
      final data = await widget.load();
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      const maximum = Duration(minutes: 1);
      final remaining = widget.expires?.difference(DateTime.now()) ?? maximum;
      if (remaining <= Duration.zero) return close();
      setState(() => contact = data);
      timeout = Timer(remaining < maximum ? remaining : maximum, close);
    } on SessionExpired {
      if (mounted && ModalRoute.of(context)?.isCurrent == true)
        Navigator.pop(context, true);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) close();
  }

  void close() {
    if (!mounted) return;
    setState(() => contact = null);
    if (ModalRoute.of(context)?.isCurrent == true) Navigator.pop(context);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timeout?.cancel();
    contact = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (failed)
        txt('Coordonnées indisponibles. Vérifiez la séance et réessayez.')
      else if (contact == null)
        const LinearProgressIndicator()
      else ...[
        bold(contact!['name'], 20),
        gap,
        bold(contact!['phone'], 18, green),
        space,
        txt(
          'Contact privé réservé à cette séance. Ne partagez pas ces informations. Fermeture automatique dans une minute au plus.',
          14,
          muted,
        ),
      ],
      space,
      button('Fermer les coordonnées', close),
    ],
  );
}
