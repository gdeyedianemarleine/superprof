part of 'operations.dart';

extension _Insights on _OperationsPanelState {
  String get insightsUrl => range == null
      ? 'admin/insights'
      : Uri(
          path: 'admin/insights',
          queryParameters: {
            'start': _iso(range!.start),
            'end': _iso(range!.end),
          },
        ).toString();

  List<Widget> insights(Data data) {
    final current = data['current'] as Data;
    final previous = data['previous'] as Data;
    final revenue = data['revenue'] as Data;
    final series = (data['series'] as List).cast<Data>();
    final maxAmount = series.fold<int>(
      0,
      (n, row) => row['amount'] > n ? row['amount'] as int : n,
    );
    const compare = {
      'registrations': 'Inscriptions',
      'pupils': 'Élèves accompagnés',
      'reserved': 'Cours réservés',
      'completed': 'Cours terminés',
      'cancelled': 'Cours annulés',
      'conversion': 'Conversion',
      'retention': 'Fidélisation',
      'reviews': 'Avis publics',
      'satisfaction': 'Note sur 5',
      'commissions': 'Commissions encaissées',
    };
    String value(Data row, String key) {
      final n = row[key];
      if (n == null) return '—';
      if (key == 'commissions') return money(n);
      if (key == 'conversion' || key == 'retention') return '$n %';
      return '$n';
    }

    return [
      bold('Communauté actuelle', 20),
      txt("Actualisé le ${dateStr(data['updated'])} · Abidjan", 14, muted),
      gap,
      metrics(data['live'], const {
        'registered': 'Comptes clients inscrits',
        'parents': 'Parents actifs',
        'tutors': 'Répétiteurs actifs et validés',
        'available': 'Disponibles en ce moment',
      }),
      space,
      bold('Activité comparée', 20),
      gap,
      txt("Du ${_day(data['start'])} au ${_day(data['end'])}"),
      txt(
        "Précédente du ${_day(data['previousStart'])} au ${_day(data['previousEnd'])}",
        14,
        muted,
      ),
      gap,
      _Downloads(
        api: widget.api,
        onExpired: widget.onExpired,
        start: data['start'],
        end: data['end'],
      ),
      gap,
      panel(
        Column(
          children: [
            _comparison('Indicateur', 'Période', 'Précédente'),
            for (final item in compare.entries) ...[
              const Divider(),
              _comparison(
                item.value,
                value(current, item.key),
                value(previous, item.key),
              ),
            ],
          ],
        ),
        padding: 12,
      ),
      gap,
      txt(
        'Les réservations et annulations concernent les demandes créées sur la période. Les cours terminés sont comptés à la clôture. La conversion mesure la part des devis suivis d’une demande. La fidélisation mesure la part des familles ayant terminé un cours à la période précédente puis à nouveau sur la période étudiée. Un tiret signale une absence de données.',
        14,
        muted,
      ),
      space,
      bold("Chiffre d’affaires au ${_day(data['end'])}", 20),
      gap,
      txt(
        'Commissions vérifiées sur les cours terminés, depuis le début du jour, du mois ou de l’année.',
        14,
        muted,
      ),
      gap,
      metrics(
        {for (final key in revenue.keys) key: money(revenue[key])},
        const {'day': 'Jour', 'month': 'Mois', 'year': 'Année'},
      ),
      gap,
      if (series.isEmpty)
        txt('Aucune commission enregistrée sur la période.', 14, muted)
      else ...[
        bold('Jours avec encaissement'),
        SizedBox(
          height: 206 + MediaQuery.textScalerOf(context).scale(60),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: series.length,
            separatorBuilder: (_, _) => gap,
            itemBuilder: (context, i) => SizedBox(
              width: MediaQuery.textScalerOf(context).scale(140),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  bold(money(series[i]['amount']), 14),
                  gap,
                  Container(
                    width: 38,
                    height: 130.0 * series[i]['amount'] / maxAmount,
                    decoration: BoxDecoration(
                      color: green,
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                  gap,
                  txt(_day(series[i]['day']), 14),
                ],
              ),
            ),
          ),
        ),
      ],
      space,
      if (data['parentActivity'] is Data)
        ..._familyActivity(data['parentActivity']),
      ..._top('Répétiteurs par cours terminés', data['tutors'], tutors: true),
      txt(
        "Les recherches ne sont comptées qu’à partir de ${data['threshold']} familles distinctes par jour, commune et matière.",
        14,
        muted,
      ),
      gap,
      ..._top('Matières demandées', data['subjects']),
      ..._top('Communes les plus recherchées', data['areas']),
    ];
  }

  List<Widget> _familyActivity(Data activity) {
    Widget group(String title, String key, Map<String, String> labels) {
      final values = activity[key] as Data?;
      return panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            bold(title, 17),
            gap,
            if (values == null)
              txt('Répartition masquée pour protéger les familles.', 14, muted)
            else
              for (final item in labels.entries)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(child: txt(item.value, 14)),
                      gap,
                      bold('${values[item.key]}', 16, green),
                    ],
                  ),
                ),
          ],
        ),
        padding: 14,
      );
    }

    return [
      bold('Activité des familles', 20),
      gap,
      txt(
        'Comptes parents actifs à ce jour. Tous les enfants d’un compte sont regroupés. Le filtre de dates et les exports ne concernent pas ce bilan.',
        14,
        muted,
      ),
      gap,
      if (activity['hasParents'] != true)
        txt('Aucun compte parent actif à ce jour.', 14, muted)
      else ...[
        txt(
          'Chaque répartition est masquée si un groupe non vide compte moins de ${activity["threshold"]} familles.',
          14,
          muted,
        ),
        gap,
        group('Dernier cours terminé', 'recency', const {
          'empty': 'Aucun cours terminé',
          'recent': '30 jours ou moins',
          'occasional': 'Plus de 30 à 90 jours',
          'inactive': 'Plus de 90 jours',
        }),
        gap,
        group('Nombre de cours terminés', 'frequency', const {
          'empty': 'Aucun cours terminé',
          'once': '1 cours',
          'returning': '2 à 4 cours',
          'regular': '5 cours ou plus',
        }),
      ],
      space,
    ];
  }

  Widget _comparison(String label, String value, String previous) => Row(
    children: [
      Expanded(flex: 4, child: txt(label, 14)),
      Expanded(flex: 3, child: bold(value, 14, green)),
      Expanded(flex: 3, child: txt(previous, 14, muted)),
    ],
  );

  List<Widget> _top(String title, List rows, {bool tutors = false}) => [
    bold(title, 19),
    gap,
    if (rows.isEmpty)
      txt('Aucune donnée publiable sur la période.', 14, muted)
    else
      panel(
        Column(
          children: [
            for (final (i, row) in rows.indexed) ...[
              if (i > 0) const Divider(),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: bold("${i + 1}. ${row['label']}", 15),
                  ),
                  Expanded(
                    flex: 2,
                    child: txt(
                      tutors
                          ? "${row['count']} cours · ${row['rating'] ?? '—'}/5"
                          : "${row['count']} recherches",
                      14,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    space,
  ];
}

class _Downloads extends StatefulWidget {
  const _Downloads({
    required this.api,
    required this.start,
    required this.end,
    this.onExpired,
  });
  final Api api;
  final String start, end;
  final VoidCallback? onExpired;
  @override
  State<_Downloads> createState() => _DownloadsState();
}

class _DownloadsState extends State<_Downloads> {
  bool busy = false;
  String? error;
  Future<void> download(String fmt) async {
    if (busy) return;
    final session = widget.api.sessionId;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final route = Uri(
        path: 'admin/insights',
        queryParameters: {
          'start': widget.start,
          'end': widget.end,
          'export': fmt,
        },
      );
      final data = await widget.api.call(route.toString());
      if (!mounted ||
          session != widget.api.sessionId ||
          ModalRoute.of(context)?.isCurrent != true)
        return;
      if (data['fixture'] != false) throw const FormatException();
      await FilePicker.platform.saveFile(
        fileName: 'minprof-${widget.start}-${widget.end}.$fmt',
        bytes: base64Decode(data['content']),
      );
    } on SessionExpired {
      if (mounted) widget.onExpired?.call();
      error = 'Session terminée. Reconnectez-vous.';
    } catch (_) {
      error = 'Export impossible. Vérifiez vos accès et réessayez.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final file in const {'pdf': 'PDF', 'xlsx': 'Excel'}.entries)
        button(
          file.value,
          busy ? null : () => download(file.key),
          secondary: true,
          icon: Icons.download_outlined,
        ),
      if (busy) const LinearProgressIndicator(),
      if (error != null) Semantics(liveRegion: true, child: txt(error!, 14)),
    ],
  );
}
