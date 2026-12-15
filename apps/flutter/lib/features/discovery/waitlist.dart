part of '../../main.dart';

const _waitlistTitle = 'Mes alertes de disponibilité';

Widget _alertCriteria(Data row) {
  final planned = row['start'] != null;
  final lang = row['language'] ?? '';
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      bold(
        "${row['subjects']?.join(' · ') ?? row['subject']} · ${row['grade']}",
        17,
      ),
      gap,
      txt(
        "${row['area']} · ${row['duration']} min${lang == '' ? '' : ' · $lang'}",
      ),
      if (row['publicName'] != null) txt("Nom public · ${row['publicName']}"),
      if (row['minRating'] != null)
        txt("Note minimale · ${row['minRating']} / 5"),
      if (planned)
        txt("Cours le ${dateStr(row['start'])} · Abidjan")
      else
        txt("Maintenant · ${row['radius'] ~/ 1000} km"),
      if (row['budget'] != 1000000)
        txt(
          "Maximum ${money(row['budget'])} CFA · déplacement compris",
          14,
          muted,
        ),
      if (row['expires'] != null) ...[
        gap,
        txt(
          "Fin de l’alerte le ${dateStr(row['expires'])} · Abidjan",
          14,
          green,
        ),
      ],
    ],
  );
}

extension AvailabilityAlerts on AppState {
  Future<void> createWaitAlert() async {
    final id = feed.id;
    final current = generation;
    if (busy ||
        !parent ||
        id.isEmpty ||
        feed.items.isNotEmpty ||
        feed.offline ||
        feed.error.isNotEmpty)
      return;
    final ok = await sheet<bool>(
      'Alerte de disponibilité',
      (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          panel(
            _alertCriteria({
              'subject': subject,
              'subjects': requestedSubjects,
              'grade': child!['grade'],
              'area': home!['area'],
              'duration': duration,
              'budget': budget,
              'radius': radius,
              'language': language,
              if (feed.publicName.isNotEmpty) 'publicName': feed.publicName,
              if (feed.minRating > 0) 'minRating': feed.minRating,
              'start': start?.toIso8601String(),
            }),
            color: paper,
          ),
          space,
          txt(
            'Vous recevrez une notification dans MINPROF dès qu’une offre correspondra à au moins une matière de cette recherche. Aucun créneau ne sera réservé.',
          ),
          gap,
          txt(
            start == null
                ? 'L’alerte s’arrête à la première correspondance ou après une heure.'
                : 'L’alerte s’arrête à la première correspondance ou au début du cours, dans la limite de sept jours.',
            14,
            muted,
          ),
          space,
          button('Activer l’alerte', () => Navigator.pop(ctx, true)),
        ],
      ),
    );
    if (ok != true || !mounted || generation != current) return;
    if (feed.id != id ||
        feed.items.isNotEmpty ||
        feed.offline ||
        feed.error.isNotEmpty) {
      say('La recherche a changé. Vérifiez les offres disponibles.');
      return;
    }
    await run(() async {
      final saved = await api.call('me/waitlist', {'search': id});
      if (mounted && generation == current) {
        say(
          "Alerte active jusqu’au ${dateStr(saved['expires'])} au plus tard.",
        );
      }
    });
  }

  Future<void> showWaitlist() async {
    final current = generation;
    Data? response;
    await run(() async {
      response = await api.call('me/waitlist');
    });
    final result = response;
    if (result == null || !mounted || tab != 0 || current != generation) return;
    final expired = await sheet<bool>(
      _waitlistTitle,
      (_) => _AlertList(api: api, initial: result),
    );
    if (expired == true && current == generation && mounted)
      await run(() async => throw SessionExpired());
  }
}

class _AlertList extends StatefulWidget {
  const _AlertList({required this.api, required this.initial});
  final Api api;
  final Data initial;
  @override
  State<_AlertList> createState() => _AlertListState();
}

class _AlertListState extends State<_AlertList> {
  late final rows = List<Data>.from(widget.initial['items']);
  String? removing, error;
  Future<void> remove(String id) async {
    if (removing != null) return;
    setState(() {
      removing = id;
      error = null;
    });
    try {
      final ack = await widget.api.call('me/waitlist/$id', {}, 'DELETE');
      if (ack['removed'] != true)
        throw 'Retrait non confirmé. Actualisez vos alertes.';
      if (mounted) rows.removeWhere((row) => row['id'] == id);
    } on SessionExpired {
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted)
        error = e is String
            ? e
            : 'Le retrait a échoué. Vérifiez votre connexion.';
    } finally {
      if (mounted) setState(() => removing = null);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      txt(
        'Une seule notification par alerte, sans réservation automatique. Consultez les offres avant de faire une demande.',
        14,
        muted,
      ),
      space,
      if (rows.isEmpty)
        panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              bold('Aucune alerte active'),
              gap,
              txt(
                'Vous pouvez créer une alerte lorsqu’une recherche ne donne aucun résultat.',
                14,
                muted,
              ),
            ],
          ),
          color: paper,
        )
      else ...[
        bold(
          "${rows.length} / ${widget.initial['limit']} alertes actives",
          16,
          green,
        ),
        for (final row in rows) ...[
          gap,
          panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _alertCriteria(row),
                gap,
                button(
                  removing == row['id'] ? 'Retrait…' : 'Désactiver l’alerte',
                  removing == null ? () => remove(row['id']) : null,
                  secondary: true,
                ),
              ],
            ),
            padding: 14,
          ),
        ],
      ],
      if (error != null) ...[
        gap,
        Semantics(
          liveRegion: true,
          child: txt(error!, 14, Theme.of(context).colorScheme.error),
        ),
      ],
    ],
  );
}
