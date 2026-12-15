part of 'operations.dart';

extension _ReservationAgenda on _OperationsPanelState {
  String get agendaUrl => Uri(
    path: 'admin/reservations',
    queryParameters: {
      'page': '$page',
      if (agendaRange != null) ...{
        'start': _iso(agendaRange!.start),
        'end': _iso(agendaRange!.end),
      },
      if (reservationState != null) 'state': reservationState!,
      if (reservationFlag != null) 'flag': reservationFlag!,
      if (reservationSubject != null) 'subject': reservationSubject!,
    },
  ).toString();

  Future<void> pickAgenda(Data data) async {
    final now = DateTime.now().toUtc();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 5, 12, 31),
      initialDateRange: DateTimeRange(
        start: DateTime.parse(data['start']),
        end: DateTime.parse(data['end']),
      ),
      helpText: 'Dates des cours · Abidjan',
      saveText: 'Appliquer',
      cancelText: 'Annuler',
    );
    if (!mounted || picked == null) return;
    if (picked.duration.inDays >= 366) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Choisissez au maximum 366 jours.')),
      );
      return;
    }
    agendaRange = picked;
    page = 1;
    await refresh();
  }

  Widget resetAgendaButton() => TextButton(
    onPressed: working
        ? null
        : () {
            reservationSubject = reservationState = reservationFlag = null;
            agendaRange = null;
            page = 1;
            refresh();
          },
    child: const Text('Réinitialiser le calendrier'),
  );

  List<Widget> agenda(Data data) {
    final items = (data['items'] as List).cast<Data>();
    final filters = [
      selector(
        'État',
        reservationState,
        {for (final v in data['states']) v: v},
        (v) {
          page = 1;
          reservationState = v;
        },
      ),
      selector(
        'Matière',
        reservationSubject,
        {for (final v in data['subjects']) v: v},
        (v) {
          page = 1;
          reservationSubject = v;
        },
      ),
      selector(
        'Suivi',
        reservationFlag,
        {
          'absence': 'Absence signalée',
          'dispute': 'Dossier ouvert',
          'delay': 'Retard annoncé',
          'pending': 'Report proposé',
          'rescheduled': 'Report accepté',
          'online': 'Demande en ligne',
          'report': 'Bilan transmis',
          'package': 'Forfait débité',
          if (data['stats']['weekly'] is int) 'weekly': 'Demande hebdomadaire',
          if (data['stats']['extensionLessons'] is int) ...{
            'extension': 'Prolongation proposée',
            'extended': 'Prolongation acceptée',
          },
        },
        (v) {
          page = 1;
          reservationFlag = v;
        },
      ),
    ];
    return [
      bold('Calendrier des cours', 21),
      gap,
      txt(
        'Séances individuelles à domicile · Heure d’Abidjan. Une demande en ligne ne modifie pas le lieu du cours.',
        14,
        muted,
      ),
      space,
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          button(
            "${_day(data['start'])} – ${_day(data['end'])}",
            () => pickAgenda(data),
            icon: Icons.date_range,
            secondary: true,
          ),
          resetAgendaButton(),
        ],
      ),
      space,
      LayoutBuilder(
        builder: (context, box) {
          final wide =
              box.maxWidth >= MediaQuery.textScalerOf(context).scale(660);
          return Wrap(
            spacing: 10,
            runSpacing: 14,
            children: [
              for (final filter in filters)
                SizedBox(
                  width: wide ? (box.maxWidth - 20) / 3 : box.maxWidth,
                  child: filter,
                ),
            ],
          );
        },
      ),
      space,
      metrics(data['stats'], const {
        'total': 'Demandes',
        'pending': 'En attente de réponse',
        'confirmed': 'Confirmées',
        'finished': 'Terminées',
        'cancelled': 'Annulées',
      }),
      space,
      if (data['stats']['weekly'] is int) ...[
        bold('Réservations hebdomadaires', 18),
        gap,
        txt(
          'Chaque date demandée via le calendrier hebdomadaire compte une fois. La séance initiale et les anciennes demandes sans origine enregistrée sont exclues.',
          14,
          muted,
        ),
        gap,
        metrics(data['stats'], const {
          'weekly': 'Dates demandées',
          'weeklyConfirmed': 'À l’état confirmé',
          'weeklyFinished': 'Terminées',
          'weeklyCancelled': 'Annulées',
        }),
        space,
      ],
      if (data['stats']['extensionLessons'] is int) ...[
        bold('Prolongations gratuites', 18),
        gap,
        txt(
          'Une séance compte une seule fois selon sa dernière proposition. Les minutes offertes correspondent aux accords des deux parties. La durée effective reste inconnue et le devis reste inchangé.',
          14,
          muted,
        ),
        gap,
        metrics(data['stats'], const {
          'extensionLessons': 'Séances avec proposition',
          'extensionPending': 'Sans réponse',
          'extensionAccepted': 'Acceptées',
          'extensionMinutes': 'Minutes offertes',
        }),
        space,
      ],
      if (items.isEmpty) txt('Aucun cours pour ces dates et filtres.'),
      for (final (index, row) in items.indexed) ...[
        if (index == 0 ||
            _day(row['start']) != _day(items[index - 1]['start'])) ...[
          bold(_day(row['start']), 18),
          gap,
        ],
        _agendaRow(row),
        gap,
      ],
      if (data['pages'] > 1) pages(data),
    ];
  }

  Widget _agendaRow(Data row) {
    final at = DateTime.parse(row['start']).toUtc();
    final flags = [
      if (row['delay'] == true) 'Retard annoncé',
      if (row['absence'] == true) 'Absence signalée',
      if (row['dispute'] == true) 'Dossier ouvert',
      if (row['report'] == true) 'Bilan transmis',
      if (row['pending'] == true) 'Report proposé',
      if (row['online'] == true) 'Demande en ligne',
    ];
    return panel(
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: bold(
          "${two(at.hour)} h ${two(at.minute)} · ${row['subject']} · ${row['grade']}",
          16,
        ),
        subtitle: txt(
          ["${row['duration']} min", row['state'], ...flags].join(' · '),
          14,
          muted,
        ),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          bold('Historique', 16),
          gap,
          txt("Demande du ${dateStr(row['requested'])}", 14),
          for (final event in row['history']) ...[
            gap,
            txt(
              "${dateStr(event['date'])} · ${event['role']} · ${event['action']}",
              14,
            ),
          ],
          if (row['closed'] != null)
            txt("Clôture le ${dateStr(row['closed'])}", 14),
        ],
      ),
      padding: 12,
    );
  }
}
