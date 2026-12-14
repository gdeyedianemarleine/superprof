part of '../../main.dart';

const _rescheduleTitles = {
  'propose': 'Proposer un report',
  'accept': 'Accepter le report',
  'decline': 'Refuser le report',
  'withdraw': 'Retirer ma proposition',
};

String _bookingDay(DateTime utc) =>
    '${two(utc.day)}/${two(utc.month)}/${utc.year}';
String _bookingHour(DateTime utc) => '${two(utc.hour)}:${two(utc.minute)}';
String _slotLabel(DateTime utc) => '${_bookingDay(utc)} à ${_bookingHour(utc)}';

extension BookingReschedule on AppState {
  List<Widget> rescheduleControls(Data b) {
    if (staff || b['blocked'] == true || b['state'] != 'Confirmée') return [];
    final now = DateTime.now().toUtc();
    final original = DateTime.parse(b['start']).toUtc();
    if (!original.isAfter(now)) return [];
    final pending = b['reschedule'] as Data?;
    final target = DateTime.tryParse(pending?['start'] ?? '')?.toUtc();

    Widget command(String kind) => button(
      _rescheduleTitles[kind]!,
      () => run(() => _editSchedule(b, kind)),
      secondary: kind != 'accept',
    );
    if (pending == null || target == null || !target.isAfter(now)) {
      return [space, command('propose')];
    }
    final own = pending['author'] == role;
    final until = target.isBefore(original) ? target : original;
    return [
      space,
      panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            bold(
              own
                  ? 'Votre proposition de report'
                  : 'Un report vous est proposé',
              17,
            ),
            gap,
            bold(_slotLabel(target), 17, green),
            gap,
            txt(
              'La séance reste prévue le ${_slotLabel(original)} tant que le report n’est pas accepté.',
              14,
            ),
            gap,
            txt(
              'Réponse avant le ${_slotLabel(until)} · heure d’Abidjan',
              14,
              muted,
            ),
            if (own) ...[
              space,
              command('withdraw'),
            ] else if (pending['can_reply'] == true) ...[
              space,
              command('accept'),
              gap,
              command('decline'),
            ],
          ],
        ),
        padding: 14,
        color: paper,
      ),
    ];
  }

  Future<void> _editSchedule(Data booking, String action) async {
    final session = generation;
    final status = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: false,
      enableDrag: false,
      constraints: const BoxConstraints(maxWidth: 540),
      builder: (_) => RescheduleForm(
        booking: booking,
        action: action,
        submit: (payload) async {
          if (!mounted || session != generation) throw SessionExpired();
          final updated =
              await api.call("bookings/${booking['id']}/reschedule", payload)
                  as Data;
          if (mounted && session == generation)
            change(() => booking.addAll(updated));
        },
      ),
    );
    if (!mounted || session != generation) return;
    if (status == 'expired') throw SessionExpired();
    if (status != 'saved') return;
    say(switch (action) {
      'accept' => 'Report accepté. Le nouvel horaire est confirmé.',
      'decline' => 'Proposition refusée. L’horaire initial est maintenu.',
      'withdraw' => 'Proposition retirée. L’horaire initial est maintenu.',
      _ => 'Proposition envoyée. L’horaire initial reste confirmé.',
    });
  }
}

class RescheduleForm extends StatefulWidget {
  const RescheduleForm({
    super.key,
    required this.booking,
    required this.action,
    required this.submit,
  });
  final Data booking;
  final String action;
  final Future<void> Function(Data payload) submit;

  @override
  State<RescheduleForm> createState() => _RescheduleFormState();
}

class _RescheduleFormState extends State<RescheduleForm> {
  late final original = DateTime.parse(widget.booking['start']).toUtc();
  late final day = TextEditingController(text: _bookingDay(original));
  final time = TextEditingController();
  bool sending = false;
  String? error;
  bool get proposing => widget.action == 'propose';

  @override
  void dispose() {
    day.dispose();
    time.dispose();
    super.dispose();
  }

  DateTime? get proposedDay {
    final m = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$').firstMatch(day.text.trim());
    if (m == null) return null;
    final value = DateTime.utc(
      int.parse(m[3]!),
      int.parse(m[2]!),
      int.parse(m[1]!),
    );
    return _bookingDay(value) == day.text.trim() ? value : null;
  }

  Future<void> pickDay() async {
    final now = DateTime.now().toUtc();
    final today = DateTime(now.year, now.month, now.day);
    final date = proposedDay ?? original;
    final initial = DateTime(date.year, date.month, date.day);
    final selected = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(today) ? today : initial,
      firstDate: today,
      lastDate: DateTime(9999, 12, 31),
      helpText: 'Jour de la séance',
      cancelText: 'Annuler',
      confirmText: 'Choisir',
    );
    if (mounted && selected != null) day.text = _bookingDay(selected);
  }

  Future<void> pickTime() async {
    final selected = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(original),
      helpText: 'Heure à Abidjan',
      cancelText: 'Annuler',
      confirmText: 'Choisir',
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (mounted && selected != null)
      time.text = '${two(selected.hour)}:${two(selected.minute)}';
  }

  Future<void> submit() async {
    if (sending) return;
    final now = DateTime.now().toUtc();
    final data = <String, dynamic>{
      'version': widget.booking['version'],
      'action': widget.action,
    };
    void invalid(String warning) => setState(() => error = warning);
    if (!original.isAfter(now)) {
      invalid(
        'Le début de la séance est passé. Fermez cette fenêtre pour actualiser.',
      );
      return;
    }
    if (proposing) {
      final date = proposedDay;
      final match = RegExp(
        r'^([01]?\d|2[0-3]):([0-5]\d)$',
      ).firstMatch(time.text.trim());
      if (date == null || match == null) {
        invalid(
          'Indiquez une date valide au format JJ/MM/AAAA et une heure au format HH:MM.',
        );
        return;
      }
      final slot = date.add(
        Duration(hours: int.parse(match[1]!), minutes: int.parse(match[2]!)),
      );
      if (!slot.isAfter(now) || slot.isAtSameMomentAs(original)) {
        invalid('Choisissez un horaire futur différent de l’horaire initial.');
        return;
      }
      data['start'] = slot.toIso8601String();
    } else if (!DateTime.parse(
      widget.booking['reschedule']['start'],
    ).isAfter(now)) {
      invalid(
        'Cette proposition a expiré. Fermez cette fenêtre pour actualiser.',
      );
      return;
    }
    setState(() {
      sending = true;
      error = null;
    });
    try {
      await widget.submit(data);
      if (mounted) Navigator.pop(context, 'saved');
    } on SessionExpired {
      if (mounted) Navigator.pop(context, 'expired');
    } catch (e) {
      if (mounted)
        setState(() {
          sending = false;
          error = e is String
              ? e
              : 'Réponse non reçue. Vérifiez la séance avant de réessayer.';
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final booking = widget.booking;
    return PopScope(
      canPop: !sending,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          24,
          20,
          24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            bold(_rescheduleTitles[widget.action]!, 21),
            space,
            bold(
              "${booking['subject']} · ${booking['price']['duration']} min",
              17,
              green,
            ),
            gap,
            txt('Horaire confirmé · ${_slotLabel(original)}'),
            gap,
            txt(
              "Heure d’Abidjan · Tarif inchangé de ${money(booking['price']['total'])}",
              14,
              muted,
            ),
            space,
            if (proposing) ...[
              txt(
                'L’horaire actuel est conservé jusqu’à l’accord des deux parties. Le créneau proposé sera vérifié à l’acceptation.',
              ),
              space,
              TextField(
                controller: day,
                enabled: !sending,
                keyboardType: TextInputType.datetime,
                decoration: InputDecoration(
                  labelText: 'Nouvelle date',
                  hintText: 'JJ/MM/AAAA',
                  suffixIcon: IconButton(
                    tooltip: 'Calendrier',
                    onPressed: sending ? null : pickDay,
                    icon: const Icon(Icons.calendar_month_outlined),
                  ),
                ),
              ),
              space,
              TextField(
                controller: time,
                enabled: !sending,
                keyboardType: TextInputType.datetime,
                decoration: InputDecoration(
                  labelText: 'Heure à Abidjan',
                  hintText: 'HH:MM',
                  suffixIcon: IconButton(
                    tooltip: 'Choisir l’heure',
                    onPressed: sending ? null : pickTime,
                    icon: const Icon(Icons.schedule),
                  ),
                ),
              ),
            ] else ...[
              bold(
                "Proposition · ${_slotLabel(DateTime.parse(booking['reschedule']['start']).toUtc())}",
              ),
              space,
              txt(
                widget.action == 'accept'
                    ? 'En cas de confirmation, le nouveau créneau remplacera l’ancien. Les rappels seront recalculés.'
                    : 'L’horaire initial reste confirmé. Cette action concerne uniquement la proposition de report.',
              ),
            ],
            if (error != null) ...[
              space,
              Semantics(
                liveRegion: true,
                child: txt(error!, 14, Theme.of(context).colorScheme.error),
              ),
            ],
            space,
            button(
              sending
                  ? 'Envoi…'
                  : proposing
                  ? 'Envoyer la proposition'
                  : 'Confirmer',
              sending ? null : submit,
            ),
            gap,
            button(
              'Fermer',
              sending ? null : () => Navigator.pop(context),
              secondary: true,
            ),
          ],
        ),
      ),
    );
  }
}
