import 'dart:async';

import 'package:flutter/material.dart';

import '../../network.dart';
import '../../ui.dart';

Duration Function() _elapsed() {
  final watch = Stopwatch()..start();
  return () => watch.elapsed;
}

/// Only elapsed times live in the signed-in app's memory. No background job,
/// persistence, contact detail, media recording or billing integration.
class LessonClocks {
  LessonClocks({Duration Function()? read}) : _read = read ?? _elapsed();

  final Duration Function() _read;
  final _times = <String, _Timing>{};
  int? _generation;

  void clear() {
    _times.clear();
    _generation = null;
  }

  _Timing _for(int generation, String lesson) {
    if (generation != _generation) {
      clear();
      _generation = generation;
    }
    return _times.putIfAbsent(lesson, _Timing.new);
  }
}

class _Timing extends ChangeNotifier {
  Duration? started;
  Duration? paused;
  Duration breaks = Duration.zero;
  int pauses = 0;
  int extra = 0;

  void reflectAgreement(int minutes) {
    if (extra == minutes) return;
    extra = minutes;
    notifyListeners();
  }

  void reset() {
    started = null;
    paused = null;
    breaks = Duration.zero;
    pauses = 0;
    // Une remise à zéro locale ne modifie pas un accord serveur.
  }

  Duration elapsed(Duration at) =>
      started == null ? Duration.zero : (paused ?? at) - started! - breaks;

  void toggle(Duration at) {
    if (started == null) {
      started = at;
    } else if (paused == null) {
      paused = at;
      pauses++;
    } else {
      breaks += at - paused!;
      paused = null;
    }
  }
}

class LessonClock extends StatefulWidget {
  const LessonClock({
    super.key,
    required this.store,
    required this.lesson,
    required this.generation,
    required this.minutes,
    this.english = false,
  }) : assert(minutes > 0);

  final LessonClocks store;
  final String lesson;
  final int generation;
  final int minutes;
  final bool english;

  @override
  State<LessonClock> createState() => _ClockState();
}

class _ClockState extends State<LessonClock> {
  late _Timing time;
  Timer? ticker;
  bool confirming = false;
  String tr(String fr, String en) => widget.english ? en : fr;

  @override
  void initState() {
    super.initState();
    attach();
  }

  @override
  void didUpdateWidget(LessonClock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store ||
        oldWidget.generation != widget.generation ||
        oldWidget.lesson != widget.lesson) {
      time.removeListener(refreshAgreement);
      attach();
    }
  }

  void refreshAgreement() {
    if (mounted) setState(() {});
  }

  void attach() {
    time = widget.store._for(widget.generation, widget.lesson);
    time.addListener(refreshAgreement);
    confirming = false;
    refreshTimer();
  }

  void refreshTimer() {
    ticker?.cancel();
    if (time.started == null) return;
    ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && TickerMode.of(context)) setState(() {});
    });
  }

  @override
  void dispose() {
    ticker?.cancel();
    time.removeListener(refreshAgreement);
    super.dispose();
  }

  String clock(Duration elapsed) {
    final value = elapsed.abs();
    return '${two(value.inHours)}:${two(value.inMinutes % 60)}:${two(value.inSeconds % 60)}';
  }

  Future<void> reset() async {
    if (confirming) return;
    final timing = time;
    setState(() => confirming = true);
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(tr('Réinitialiser le chronomètre ?', 'Reset the timer?')),
        content: Text(
          tr(
            'Le temps mesuré et les pauses seront effacés. La prolongation acceptée par le parent reste valable.',
            'Elapsed time and breaks will be cleared. Any extension accepted by the parent remains valid.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Annuler', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Réinitialiser', 'Reset')),
          ),
        ],
      ),
    );
    if (!mounted || timing != time) return;
    setState(() {
      confirming = false;
      if (accepted == true && widget.store._times[widget.lesson] == timing) {
        time.reset();
        refreshTimer();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.store._read();
    final elapsed = time.elapsed(now);
    final active = time.started != null;
    final paused = time.paused != null;
    final breaks = time.breaks + (paused ? now - time.paused! : Duration.zero);
    final target = Duration(minutes: widget.minutes + time.extra);
    final remaining = target - elapsed;
    final overdue = remaining.isNegative;
    final label = !active
        ? tr('Démarrer le chronomètre', 'Start timer')
        : paused
        ? tr('Reprendre', 'Resume')
        : tr('Faire une pause', 'Pause');
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          bold(
            paused
                ? tr('En pause', 'Paused')
                : tr('Temps de cours', 'Lesson time'),
            16,
            green,
          ),
          gap,
          if (active) ...[
            bold(clock(elapsed), 26),
            gap,
            LinearProgressIndicator(
              value: (elapsed.inSeconds / target.inSeconds).clamp(0.0, 1.0),
              backgroundColor: line,
              color: overdue ? ink : green,
              minHeight: 7,
              borderRadius: BorderRadius.circular(6),
            ),
            gap,
            txt(
              '${overdue ? tr("Dépassement", "Overtime") : tr("Temps restant", "Remaining")} · ${clock(remaining)}',
              14,
            ),
            if (time.pauses > 0)
              txt(
                '${tr("Pauses", "Breaks")} (${time.pauses}) · ${clock(breaks)}',
                14,
                muted,
              ),
            if (time.extra > 0)
              txt(
                '${tr("Prolongation acceptée", "Extension accepted")} · +${time.extra} min',
                14,
                green,
              ),
            gap,
          ],
          txt(
            tr(
              'Durée facturée · ${widget.minutes} min. Chronomètre local et indicatif, sans effet sur le prix ni sur le compte rendu.',
              'Billed duration · ${widget.minutes} min. Local timer only. It does not change the price or lesson report.',
            ),
            13,
            muted,
          ),
          gap,
          button(
            label,
            confirming
                ? null
                : () {
                    setState(() => time.toggle(widget.store._read()));
                    refreshTimer();
                  },
            icon: active && !paused ? Icons.pause : Icons.play_arrow,
          ),
          if (active) ...[
            gap,
            TextButton(
              onPressed: confirming ? null : reset,
              child: Text(tr('Remettre à zéro', 'Reset timer')),
            ),
          ],
        ],
      ),
      color: paper,
      padding: 14,
    );
  }
}

/// L’accord est conservé sur le serveur. Seule une réponse acceptée ajuste
/// l’objectif indicatif du chronomètre, jamais la durée du contrat.
class LessonExtension extends StatefulWidget {
  const LessonExtension({
    super.key,
    required this.api,
    required this.lesson,
    required this.parent,
    required this.store,
    required this.generation,
    this.english = false,
  });
  final Api api;
  final String lesson;
  final bool parent;
  final LessonClocks store;
  final int generation;
  final bool english;

  @override
  State<LessonExtension> createState() => _ExtensionState();
}

class _ExtensionState extends State<LessonExtension> {
  static const options = [5, 10, 15, 30];
  late _Timing timing;
  late String session;
  Data? report;
  String? error;
  int offer = options.first;
  bool busy = false;
  bool confirming = false;
  int epoch = 0;

  String tr(String fr, String en) => widget.english ? en : fr;

  @override
  void initState() {
    super.initState();
    bind();
  }

  void bind() {
    epoch++;
    timing = widget.store._for(widget.generation, widget.lesson);
    session = widget.api.sessionId;
    report = null;
    error = null;
    busy = false;
    confirming = false;
    offer = options.first;
  }

  @override
  void didUpdateWidget(LessonExtension oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.store != oldWidget.store ||
        widget.lesson != oldWidget.lesson ||
        widget.generation != oldWidget.generation ||
        widget.parent != oldWidget.parent ||
        widget.api != oldWidget.api ||
        widget.api.sessionId != session) {
      bind();
    }
  }

  bool current(int request) =>
      mounted &&
      request == epoch &&
      widget.api.sessionId == session &&
      widget.store._times[widget.lesson] == timing;

  bool valid(Data row) {
    final state = row['state'],
        version = row['version'],
        minutes = row['minutes'];
    if (version is! int || minutes is! int) return false;
    if (state == 'none') return version == 0 && minutes == 0;
    return version > 0 &&
        (switch (state) {
          'pending' || 'accepted' => options.contains(minutes),
          'declined' ||
          'withdrawn' => minutes == 0 || options.contains(minutes),
          _ => false,
        });
  }

  Future<void> send([String? action]) async {
    if (busy || !current(epoch)) return;
    final request = ++epoch;
    final before = report;
    final minutes = action == 'propose' ? offer : before?['minutes'];
    if (action != null && before == null) return;
    setState(() {
      busy = true;
      confirming = action == 'accept';
      error = null;
    });
    try {
      if (action == 'accept') {
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            scrollable: true,
            title: Text(
              tr(
                'Accepter $minutes min supplémentaires ?',
                'Accept $minutes extra minutes?',
              ),
            ),
            content: Text(
              tr(
                'J’autorise le répétiteur à prolonger cette séance de $minutes min sans frais. Le créneau sera prolongé dans l’agenda. La durée facturée, le prix et le crédit d’heures restent inchangés. Cette décision sera enregistrée.',
                'I agree to extend this lesson by $minutes minutes at no charge. The calendar slot will be extended. Billed duration, price and included hours stay the same. This decision will be recorded.',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(tr('Annuler', 'Cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(tr('Je donne mon accord', 'I agree')),
              ),
            ],
          ),
        );
        if (ok != true || !current(request)) return;
        setState(() => confirming = false);
      }
      final Data result = await widget.api.call(
        'bookings/${widget.lesson}/extension',
        action == null
            ? null
            : <String, dynamic>{
                'action': action,
                'version': before!['version'],
                if (action == 'propose') 'minutes': minutes,
              },
      );
      if (!current(request)) return;
      if (!valid(result) ||
          (action != null &&
              (result['version'] <= before!['version'] ||
                  result['state'] !=
                      const {
                        'propose': 'pending',
                        'accept': 'accepted',
                        'decline': 'declined',
                        'withdraw': 'withdrawn',
                      }[action] ||
                  ((action == 'accept' || action == 'propose') &&
                      result['minutes'] != minutes))))
        throw const FormatException();
      report = result;
      timing.reflectAgreement(
        result['state'] == 'accepted' ? result['minutes'] : 0,
      );
    } catch (e) {
      if (!current(request)) return;
      report = null;
      timing.reflectAgreement(0);
      error = e is String
          ? e
          : e is SessionExpired
          ? tr('Reconnectez-vous.', 'Sign in again.')
          : tr(
              'Impossible de vérifier la prolongation. Actualisez avant toute décision.',
              'Cannot verify the extension. Refresh before taking action.',
            );
    } finally {
      if (mounted && request == epoch) {
        setState(() {
          busy = false;
          confirming = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = current(epoch) ? report : null;
    final state = data?['state'];
    final minutes = data?['minutes'];
    final status = switch (state) {
      'pending' => tr(
        'En attente de l’accord du parent · +$minutes min',
        'Awaiting parent approval · +$minutes min',
      ),
      'accepted' => tr(
        'Accord du parent enregistré · +$minutes min',
        'Parent approval recorded · +$minutes min',
      ),
      'declined' => tr('Proposition refusée', 'Proposal declined'),
      'withdrawn' => tr('Proposition retirée', 'Proposal withdrawn'),
      _ => tr('Aucune prolongation proposée.', 'No extension proposed.'),
    };
    if (data == null && error == null && !busy) {
      return button(
        tr('Prolongation sans frais', 'Free extension'),
        send,
        secondary: true,
        icon: Icons.more_time,
      );
    }
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: bold(
                  tr('Prolongation sans frais', 'Free extension'),
                  15,
                  green,
                ),
              ),
              IconButton(
                tooltip: tr('Actualiser la prolongation', 'Refresh extension'),
                onPressed: busy ? null : send,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          if (busy && !confirming) const LinearProgressIndicator(),
          if (error != null)
            Semantics(liveRegion: true, child: txt(error!, 14)),
          if (data != null) ...[
            Semantics(liveRegion: true, child: txt(status)),
            gap,
            txt(
              tr(
                'L’accord du parent prolonge le créneau dans l’agenda. La durée facturée, le tarif et le crédit d’heures restent inchangés.',
                'Parent approval extends the calendar slot. Billed duration, price and included hours stay the same.',
              ),
              13,
              muted,
            ),
            if (state == 'pending') ...[
              gap,
              if (widget.parent) ...[
                button(
                  tr('Accepter', 'Accept'),
                  busy ? null : () => send('accept'),
                ),
                gap,
                button(
                  tr('Refuser', 'Decline'),
                  busy ? null : () => send('decline'),
                  secondary: true,
                ),
              ] else ...[
                txt(
                  tr(
                    'Attendez l’accord du parent. Actualisez pour vérifier sa réponse.',
                    'Wait for permission. Refresh to check the parent’s response.',
                  ),
                  14,
                  muted,
                ),
                gap,
                button(
                  tr('Retirer la proposition', 'Withdraw proposal'),
                  busy ? null : () => send('withdraw'),
                  secondary: true,
                ),
              ],
            ] else if (!widget.parent && state != 'accepted') ...[
              gap,
              txt(
                tr(
                  'Vérifiez votre disponibilité avant de proposer du temps supplémentaire.',
                  'Check your schedule before proposing extra time.',
                ),
                14,
              ),
              Wrap(
                spacing: 6,
                children: [
                  for (final value in options)
                    ChoiceChip(
                      label: Text('+$value min'),
                      selected: offer == value,
                      onSelected: busy
                          ? null
                          : (_) => setState(() => offer = value),
                    ),
                ],
              ),
              gap,
              button(
                tr('Proposer $offer min', 'Propose $offer min'),
                busy ? null : () => send('propose'),
              ),
            ],
          ],
        ],
      ),
      color: paper,
      padding: 12,
    );
  }
}
