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
  'finish': 'Valider la séance',
  'paid': 'Déclarer le paiement',
  'received': 'Confirmer la réception',
  'review': 'Donner mon avis',
  'dispute': 'Contester',
  'absence': 'Signaler une absence',
  'block': 'Bloquer et signaler',
  'message': 'Nouveau message',
  'meeting': 'Voir le rendez-vous',
};
String actionName(String x) => actions[x] ?? x;

extension BookingView on AppState {
  List<String> possible(Data b) {
    final s = b['state'];
    return [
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
        if (parent && b['payment'] == '') 'paid',
        if (!parent && b['payment'] == 'Déclaré payé') 'received',
        if (parent && b['rating'] == null) 'review',
      ],
      if (['Confirmée', 'En route', 'Sur place'].contains(s) ||
          (parent && ['En attente', 'Contre-proposition'].contains(s)))
        'cancel',
      if (['Confirmée', 'Sur place'].contains(s) &&
          DateTime.now().isAfter(
            DateTime.parse(b['start']).add(const Duration(minutes: 15)),
          ))
        'absence',
      'dispute',
    ];
  }

  Future<void> act(Data b, String x) async {
    final base = "bookings/${b['id']}";
    if (x == 'meeting') {
      final m = await api.call('$base/meeting');
      await sheet(
        'Rendez-vous',
        (ctx) =>
            SelectableText("${m['instructions']} · ${m['lat']}, ${m['lon']}"),
      );
      return;
    }
    if (x == 'chat') {
      final messages = await api.call('$base/messages');
      final v = await sheet<String>(
        'Discussion entre adultes',
        (ctx) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (messages.isEmpty)
              txt('Aucun message. Évitez de communiquer votre adresse ici.'),
            for (final m in messages) ...[
              panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    txt(m['text']),
                    txt(
                      "${m['mine'] ? 'Moi' : 'Contact'} · ${m['read'] != null ? 'Lu' : 'Envoyé'}",
                      13,
                      muted,
                    ),
                  ],
                ),
                color: m['mine'] ? mint : paper,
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
      if (v != null) await act(b, v);
      return;
    }
    final fields = <String, Map<String, String>>{
      'report': {
        for (final k in ['acquis', 'difficultés', 'devoirs', 'suite', 'durée'])
          k: k,
      },
      'review': {'rating': 'Note de 1 à 5', 'text': 'Votre avis'},
      'delay': {'minutes': 'Retard en minutes'},
      'counter': {'start': 'Heure à Abidjan (HH:MM)'},
      'message': {'text': 'Message'},
      'start': {'code': 'Code à 6 chiffres'},
      for (final k in ['cancel', 'dispute', 'block', 'absence'])
        k: {'reason': 'Motif'},
    };
    final d = <String, dynamic>{'action': x, 'version': b['version']};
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
        note: x == 'cancel'
            ? 'Aucuns frais. Une adresse déjà lue peut être mémorisée.'
            : x == 'accept'
            ? 'Je confirme que l’heure d’arrivée du ${dateStr(b['start'])} est possible.'
            : "${b['subject']} · ${money(b['price']['total'])}",
      );
      if (data == null) return;
      d.addAll(data);
      if (x == 'delay') d['minutes'] = int.parse(d['minutes']);
      if (x == 'review') d['rating'] = int.parse(d['rating']);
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
    if (x == 'message') say('Message envoyé.');
  }

  Widget lessons(bool chat) => page(chat ? 'Messages' : 'Mes séances', [
    if (bookings.isEmpty) ...[
      txt('Aucune séance pour le moment.'),
      button(
        parent ? 'Trouver un répétiteur' : 'Ma disponibilité',
        () => run(() => visit(0)),
      ),
    ],
    for (final b in bookings)
      panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(alignment: Alignment.centerLeft, child: badge(b['state'])),
            gap,
            bold("${b['subject']} · ${parent ? b['tutor'] : b['area']}", 20),
            txt(
              "${b['nickname']} · ${dateStr(b['start'])} · ${b['price']['duration']} min",
            ),
            gap,
            if (!chat) ...[
              bold(money(b['price']['total']), 20, green),
              if (['En attente', 'Contre-proposition'].contains(b['state']))
                txt("Réponse avant le ${dateStr(b['deadline'])}"),
              if (b['cancel_reason'] != '') txt(b['cancel_reason']),
              if (b['payment'] != '')
                txt("${b['payment']} · Paiement direct, sans preuve bancaire"),
              for (final k in b['report'].keys) txt("$k · ${b['report'][k]}"),
              for (final ticket in b['tickets'])
                txt(
                  "Dossier ${ticket['id']} · ${ticket['state']} · ${ticket['decision']}",
                ),
              ExpansionTile(
                title: const Text('Chronologie'),
                children: [
                  for (final h in b['history'])
                    ListTile(
                      title: txt(actionName(h['action'])),
                      subtitle: Text(dateStr(h['created'])),
                    ),
                ],
              ),
              space,
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final x in possible(b))
                    button(
                      actionName(x),
                      () => run(() => act(b, x)),
                      secondary: [
                        'cancel',
                        'dispute',
                        'refuse',
                        'absence',
                        'counter',
                        'meeting',
                      ].contains(x),
                    ),
                ],
              ),
            ],
            gap,
            button(
              'Ouvrir la discussion',
              () => run(() => act(b, 'chat')),
              secondary: true,
            ),
          ],
        ),
      ),
  ]);
}
