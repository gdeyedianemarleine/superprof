part of 'operations.dart';

extension _Coverage on _OperationsPanelState {
  bool get coverageFiltered => coverageArea != null || coverageSubject != null;

  String get coverageUrl {
    final filters = <String, String>{
      if (range != null) ...{
        'start': _iso(range!.start),
        'end': _iso(range!.end),
      },
      if (coverageArea != null) 'area': coverageArea!,
      if (coverageSubject != null) 'subject': coverageSubject!,
    };
    return Uri(
      path: 'admin/coverage',
      queryParameters: filters.isEmpty ? null : filters,
    ).toString();
  }

  Widget clearCoverageButton() => TextButton.icon(
    onPressed: working
        ? null
        : () {
            coverageArea = coverageSubject = null;
            refresh();
          },
    icon: const Icon(Icons.filter_alt_off_outlined),
    label: const Text('Toutes les communes et matières'),
  );

  Widget coverageFilters(Data data) {
    final area = selector('Commune', coverageArea, {
      for (final a in data['areas']) a: a,
      if (coverageArea != null) coverageArea!: coverageArea!,
    }, (v) => coverageArea = v);
    final subject = selector('Matière', coverageSubject, {
      for (final s in data['subjects']) s: s,
      if (coverageSubject != null) coverageSubject!: coverageSubject!,
    }, (v) => coverageSubject = v);
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < MediaQuery.textScalerOf(context).scale(500)) {
          return Column(children: [area, space, subject]);
        }
        return Row(
          children: [
            Expanded(child: area),
            space,
            Expanded(child: subject),
          ],
        );
      },
    );
  }

  List<Widget> coverageReport(Data data) {
    final items = (data['items'] as List).cast<Data>().toList()
      ..sort((a, b) {
        final difference = (b['empty'] as int).compareTo(a['empty']);
        if (difference != 0) return difference;
        return (a['area'] as String).compareTo(b['area']);
      });
    return [
      bold('Couverture des recherches', 21),
      gap,
      txt(
        "Du ${_day(data['start'])} au ${_day(data['end'])} · heure d’Abidjan",
        14,
        muted,
      ),
      space,
      coverageFilters(data),
      if (coverageFiltered)
        Align(alignment: Alignment.centerLeft, child: clearCoverageButton()),
      space,
      if (items.isEmpty)
        panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              bold('Pas assez de données', 18),
              gap,
              txt(
                'Élargissez la période ou retirez un filtre. Un résultat masqué ne signifie pas que la demande est nulle.',
                14,
              ),
            ],
          ),
          color: paper,
          padding: 16,
        )
      else
        _CoverageBreakdown(data: data['totals'], summary: true),
      space,
      txt(
        "Les chiffres incluent uniquement les groupes d’au moins ${data['threshold']} parents distincts pour une même commune, une même matière et un même jour. Les actualisations et les recherches antérieures au début du suivi sont exclues.",
        14,
        muted,
      ),
      if (items.isNotEmpty) ...[
        space,
        bold('Par commune et matière', 19),
        gap,
        txt(
          'Les groupes avec le plus de recherches sans résultat apparaissent en premier.',
          14,
          muted,
        ),
        space,
        for (final item in items) ...[_CoverageBreakdown(data: item), gap],
      ],
    ];
  }
}

class _CoverageBreakdown extends StatelessWidget {
  const _CoverageBreakdown({required this.data, this.summary = false});
  final Data data;
  final bool summary;

  @override
  Widget build(BuildContext context) {
    final n = data['searches'] as int;
    final matched = data['matched'] as int;
    final rate = data['coverage'] as int;
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!summary) ...[
            bold("${data['area']} · ${data['subject']}", 17),
            gap,
          ],
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            runSpacing: 8,
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              bold('$rate % avec résultat', summary ? 22 : 16, green),
              badge(
                "${data['empty']} sans résultat",
                bg: data['empty'] == 0 ? mint : warm,
                fg: ink,
              ),
            ],
          ),
          gap,
          LinearProgressIndicator(
            value: rate / 100,
            semanticsLabel: 'Couverture des recherches',
            minHeight: 9,
            borderRadius: BorderRadius.circular(5),
            color: green,
            backgroundColor: warm,
          ),
          gap,
          txt(
            '$matched sur $n recherches ont trouvé au moins une offre.',
            14,
            muted,
          ),
        ],
      ),
      padding: 16,
      color: summary ? mint : Colors.white,
    );
  }
}
