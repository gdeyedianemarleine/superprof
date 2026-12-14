part of '../../main.dart';

extension WeeklyBooking on AppState {
  Future<void> weekly(Data booking) async {
    if (!parent ||
        booking['state'] != 'Confirmée' ||
        booking['can_repeat'] != true ||
        booking['blocked'] == true)
      return;
    final current = generation;
    final result = await showModalBottomSheet<String>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 540),
      builder: (_) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: WeeklyForm(api: api, booking: booking),
        ),
      ),
    );
    if (!mounted || generation != current) return;
    if (result == 'expired') throw SessionExpired();
    final fresh = await api.call('bookings');
    if (mounted && current == generation) change(() => bookings = fresh);
  }
}

class WeeklyForm extends StatefulWidget {
  const WeeklyForm({super.key, required this.api, required this.booking});
  final Api api;
  final Data booking;
  @override
  State<WeeklyForm> createState() => _WeeklyFormState();
}

class _WeeklyFormState extends State<WeeklyForm> {
  late final String session;
  String get route => "bookings/${widget.booking['id']}/weekly";
  final selected = <String>{};
  Data? preview, receipt;
  bool reviewing = false, busy = false, retry = false;
  String? error;
  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
    load();
  }

  bool get active => mounted && session == widget.api.sessionId;
  List<Data> get dates => List<Data>.from(preview?['items'] ?? []);
  List<String> get starts => [
    for (final d in dates)
      if (selected.contains(d['start'])) d['start'] as String,
  ];
  int get total => (preview!['price']['total'] as int) * selected.length;

  Future<void> load() async {
    if (busy || !active) return;
    setState(() {
      busy = true;
      selected.clear();
      reviewing = false;
      preview = null;
      error = null;
      retry = false;
    });
    try {
      final result = await widget.api.call(route);
      if (!active) return;
      final items = List<Data>.from(result['items']);
      if (items.length != 4 ||
          items.map((d) => d['start']).toSet().length != 4 ||
          items.any(
            (d) =>
                DateTime.tryParse(d['start'] ?? '') == null ||
                d['available'] is! bool,
          ) ||
          result['price']['total'] is! int ||
          result['version'] is! int) {
        throw 'Calendrier incomplet. Actualisez les dates.';
      }
      if ([
        'total',
        'duration',
        'travel',
      ].any((key) => result['price'][key] != widget.booking['price'][key])) {
        throw 'Tarif modifié. Lancez une nouvelle recherche.';
      }
      preview = result;
    } on SessionExpired {
      if (mounted) Navigator.pop(context, 'expired');
    } catch (e) {
      error = e is String
          ? e
          : 'Dates indisponibles. Vérifiez votre connexion.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> send() async {
    if (!active || busy || !reviewing || selected.isEmpty || receipt != null)
      return;
    final request = <String, dynamic>{
      'version': preview!['version'],
      'starts': starts,
      'total': total,
    };
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.api.call(route, request);
      if (!active) return;
      receipt = result;
      retry = false;
    } on SessionExpired {
      if (mounted) Navigator.pop(context, 'expired');
    } catch (e) {
      if (e is String && e != 'Service indisponible. Réessayez.') {
        preview = null;
        reviewing = false;
        selected.clear();
        retry = false;
        error = e;
      } else {
        // Conserver le même corps pour la clé d’idempotence de l’API.
        retry = true;
        error =
            'Envoi non confirmé. Réessayez les mêmes dates ou vérifiez vos séances avant toute autre demande.';
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget choice(Data date) {
    final start = date['start'] as String;
    final available = date['available'] == true;
    final checked = selected.contains(start);
    return Material(
      color: !available
          ? paper
          : checked
          ? mint
          : Colors.white,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: checked ? green : line),
        borderRadius: BorderRadius.circular(14),
      ),
      child: CheckboxListTile(
        key: ValueKey(start),
        value: checked,
        activeColor: green,
        title: bold(dateStr(start), 16, available ? ink : muted),
        subtitle: available
            ? null
            : txt(
                (date['reason'] ?? '') == '' ? 'Indisponible' : date['reason'],
                14,
                muted,
              ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        onChanged: !available || busy
            ? null
            : (yes) => setState(() {
                if (yes == true) {
                  selected.add(start);
                } else {
                  selected.remove(start);
                }
              }),
      ),
    );
  }

  Widget amount(int value) => Semantics(
    liveRegion: true,
    child: panel(
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10,
        runSpacing: 6,
        children: [
          txt(
            "Total · ${selected.length} date${selected.length > 1 ? 's' : ''}",
            15,
            green,
          ),
          bold('${money(value)} CFA', 20, green),
        ],
      ),
      padding: 14,
      color: mint,
      edge: mint,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final b = widget.booking;
    final price = preview?['price'];
    final result = receipt;
    void close() => Navigator.pop(context, result == null ? 'closed' : 'sent');
    return PopScope(
      canPop: !busy,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: bold(
                  result != null
                      ? 'Demandes envoyées'
                      : reviewing
                      ? 'Vérifier les dates'
                      : 'Répéter chaque semaine',
                  22,
                ),
              ),
              IconButton(
                onPressed: busy ? null : close,
                tooltip: 'Fermer',
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          gap,
          bold(
            [b['subject'], b['tutor']].whereType<String>().join(' · '),
            17,
            green,
          ),
          txt(
            [
              b['nickname'],
              b['area'],
              'Heure d’Abidjan',
            ].whereType<String>().join(' · '),
            14,
            muted,
          ),
          space,
          if (result != null) ...[
            Semantics(
              liveRegion: true,
              child: txt(
                'Chaque date attend une réponse du répétiteur. Retrouvez les demandes dans Séances.',
              ),
            ),
            space,
            for (final d in result['items']) ...[
              bold(dateStr(d['start'])),
              txt("Réponse avant le ${dateStr(d['deadline'])}", 14, muted),
              gap,
            ],
            space,
            amount(result['total']),
            space,
            button('Terminer', close),
          ] else if (price != null) ...[
            txt(
              "${price['duration']} min · ${money(price['total'])} par séance, dont ${money(price['travel'])} de déplacement.",
              15,
            ),
            space,
            if (!reviewing) ...[
              txt(
                'Choisissez parmi les quatre semaines suivantes. Chaque date fera l’objet d’une nouvelle demande.',
                14,
                muted,
              ),
              space,
              for (final date in dates) ...[choice(date), gap],
            ] else ...[
              for (final start in starts) ...[
                Row(
                  children: [
                    const Icon(Icons.check_circle_outline, color: green),
                    gap,
                    Expanded(child: bold(dateStr(start))),
                  ],
                ),
                gap,
              ],
              space,
              txt(
                'La séance initiale reste inchangée. Son objectif privé ne sera pas recopié. Aucun paiement à cette étape.',
                14,
                muted,
              ),
              gap,
            ],
            amount(total),
            space,
            if (!reviewing) ...[
              button(
                'Vérifier la sélection',
                selected.isEmpty
                    ? null
                    : () => setState(() => reviewing = true),
              ),
              gap,
              button(
                'Actualiser les dates',
                busy ? null : load,
                secondary: true,
              ),
            ] else ...[
              button(
                retry
                    ? 'Réessayer le même envoi'
                    : selected.length == 1
                    ? 'Envoyer la demande'
                    : 'Envoyer les demandes',
                busy ? null : send,
              ),
              if (!retry) ...[
                gap,
                button(
                  'Modifier les dates',
                  busy ? null : () => setState(() => reviewing = false),
                  secondary: true,
                ),
              ],
            ],
          ],
          if (busy) ...[
            gap,
            const LinearProgressIndicator(
              semanticsLabel: 'Mise à jour en cours',
            ),
          ],
          if (error != null) ...[
            gap,
            Semantics(
              liveRegion: true,
              child: txt(error!, 14, Theme.of(context).colorScheme.error),
            ),
            if (preview == null) ...[
              space,
              button('Actualiser les dates', load),
            ],
          ],
        ],
      ),
    );
  }
}
