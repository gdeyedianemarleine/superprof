import 'dart:convert';
import 'dart:math' as math;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

const _layers = {
  'demand': 'Demandes',
  'supply': 'Offre',
  'empty': 'Sans résultat',
  'priority': 'Priorités',
  'radiusMeters': 'Rayon moyen',
  'travelXof': 'Frais de déplacement',
  'report': 'Rapport',
};

String _supply(dynamic n) => switch (n) {
  5 => '5 à 9',
  10 => '10 à 19',
  20 => '20 à 49',
  50 => '50 et plus',
  _ => 'Non publié',
};

String _radius(int? n) => switch (n) {
  null => 'Non publié',
  0 => 'Moins de 1 km',
  9000 => '9 à 10 km inclus',
  _ => '${n ~/ 1000} à moins de ${n ~/ 1000 + 1} km',
};

String _travel(int? n) => switch (n) {
  null => 'Non publié',
  0 => 'Moins de 500 F CFA',
  99500 => '99 500 à 100 000 F CFA inclus',
  _ => '$n à moins de ${n + 500} F CFA',
};

String _rate(int n) => (n / 100).toStringAsFixed(2).replaceAll('.', ',');

String coverageCsv(Data report) {
  String field(Object? value) {
    var text = (value ?? '')
        .toString()
        .replaceAll(RegExp(r'[\r\n\t]'), ' ')
        .trim();
    if (RegExp(r'^[=+@-]').hasMatch(text)) text = "'$text";
    return '"${text.replaceAll('"', '""')}"';
  }

  final records = [
    [
      'Du',
      'Au',
      'Localité',
      'Demandes par matière',
      'Sans résultat',
      'Sans résultat (%)',
      'Rang de priorité',
      'Répétiteurs actifs par tranche',
      'Rayon moyen par répétiteur (tranche)',
      'Frais de déplacement moyens par répétiteur (tranche)',
      'Date du relevé UTC',
    ],
    for (final row in report['items'])
      [
        report['start'],
        report['end'],
        row['area'],
        row['demand'],
        row['empty'],
        row['emptyRateBp'] == null ? 'Non publié' : _rate(row['emptyRateBp']),
        row['priority'] ??
            (row['demand'] == null ? 'Non publié' : 'Non classé'),
        _supply(row['supply']),
        _radius(row['radiusMeters']),
        _travel(row['travelXof']),
        report['asOf'],
      ],
  ];
  return '\uFEFF${records.map((r) => r.map(field).join(';')).join('\r\n')}\r\n';
}

class CoverageMapDesk extends StatefulWidget {
  const CoverageMapDesk({
    super.key,
    required this.api,
    this.initialLayer = 'demand',
  });
  final Api api;
  final String initialLayer;
  @override
  State<CoverageMapDesk> createState() => _CoverageMapState();
}

class _CoverageMapState extends State<CoverageMapDesk> {
  late final String session;
  late String layer;
  Data? report;
  String? error;
  String filter = '';
  int days = 30;
  bool busy = false, saving = false;
  Data? picked, other;
  Color get color => switch (layer) {
    'priority' => const Color(0xff9a2745),
    'empty' => const Color(0xffac4b19),
    'supply' => green,
    'radiusMeters' => const Color(0xff5b3a91),
    'travelXof' => const Color(0xff714619),
    _ => const Color(0xff245990),
  };

  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
    layer = _layers.containsKey(widget.initialLayer)
        ? widget.initialLayer
        : 'demand';
    load(days);
  }

  void verify() {
    if (session != widget.api.sessionId) throw SessionExpired();
  }

  Future<void> load(int duration) async {
    if (busy || saving) return;
    setState(() {
      busy = true;
      error = null;
      days = duration;
      picked = null;
      other = null;
      filter = '';
      report = null;
    });
    try {
      verify();
      final Data result = await widget.api.call(
        'admin/coverage-map?days=$duration',
      );
      if (!mounted) return;
      verify();
      report = result;
    } on SessionExpired {
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      error = e is String
          ? e
          : 'Carte indisponible. Réessayez dans un instant.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> export() async {
    final data = report;
    if (saving || data == null) return;
    setState(() => saving = true);
    try {
      verify();
      await FilePicker.platform.saveFile(
        fileName: 'couverture-${data['start']}-${data['end']}.csv',
        bytes: utf8.encode(coverageCsv(data)),
      );
    } on SessionExpired {
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Échec du téléchargement. Réessayez.')),
        );
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  String metric(Data item) => switch (layer) {
    'supply' => '${_supply(item['supply'])} répétiteurs',
    'priority' =>
      "Rang ${item['priority']} · ${item['empty']} sans résultat sur ${item['demand']} · ${_rate(item['emptyRateBp'])} %",
    'empty' => "${item['empty']} sans résultat",
    'radiusMeters' => _radius(item['radiusMeters']),
    'travelXof' => _travel(item['travelXof']),
    _ => "${item['demand']} demandes",
  };

  Widget summary(Data item) => panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        bold(item['area'], 18),
        gap,
        if (item['demand'] != null)
          txt("${item['demand']} demandes · ${item['empty']} sans résultat")
        else
          txt('Demande non publiée', 14, muted),
        if (item['emptyRateBp'] != null)
          bold(
            "${_rate(item['emptyRateBp'])} % sans résultat${item['priority'] == null ? '' : ' · Rang ${item['priority']}'}",
            14,
            green,
          ),
        txt(
          item['supply'] == null
              ? 'Offre non publiée'
              : 'Répétiteurs actifs · ${_supply(item['supply'])}',
          14,
          muted,
        ),
        if (item['supply'] != null) ...[
          gap,
          txt("Rayon moyen · ${_radius(item['radiusMeters'])}", 14, ink),
          txt("Frais moyens · ${_travel(item['travelXof'])}", 14, ink),
        ],
      ],
    ),
    color: mint,
    padding: 14,
  );

  Widget compare(Data first, List<Data> rows) {
    final options = rows
        .where((r) => r != first && r['emptyRateBp'] != null)
        .toList();
    if (options.isEmpty)
      return txt(
        'Comparaison indisponible. Une seconde localité avec des demandes publiables est nécessaire.',
        13,
        muted,
      );
    final second = options.contains(other) ? other : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<Data>(
          key: ValueKey((first['area'], second?['area'])),
          initialValue: second,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Comparer avec'),
          items: [
            for (final row in options)
              DropdownMenuItem(
                value: row,
                child: Text(row['area'], overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (row) => setState(() => other = row),
        ),
        if (second != null) ...[
          gap,
          summary(second),
          gap,
          txt("Écarts absolus entre les deux zones", 14, muted),
          bold(
            "${(first['empty'] - second['empty']).abs()} demandes sans résultat · ${_rate((first['emptyRateBp'] - second['emptyRateBp']).abs())} points de pourcentage",
            14,
          ),
        ],
      ],
    );
  }

  Widget coverage(Data data, List<Data> rows) {
    final points = rows.where((r) => r[layer] != null).toList();
    final selection = picked ?? points.firstOrNull;
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          bold("Côte d’Ivoire · ${_layers[layer]}", 18),
          gap,
          txt(
            switch (layer) {
              'priority' =>
                'Les localités sont classées par nombre de demandes sans résultat, puis par proportion décroissante à volume égal. Les ex æquo gardent le même rang. Chaque matière compte séparément. Les zones sans demande publiée ou sans échec restent hors classement.',
              'supply' =>
                'Répétiteurs validés avec offre active au moment du relevé.',
              'radiusMeters' =>
                'Rayon de déplacement déclaré dans les offres actives, par tranche de 1 km. Les cercles ne délimitent pas les zones desservies.',
              'travelXof' =>
                'Frais de déplacement déclarés par séance, par tranche de 500 F CFA. Le tarif du cours s’ajoute à ces frais.',
              _ =>
                'Chaque matière demandée compte une fois par recherche. Les groupes trop petits sont exclus.',
            },
            14,
            muted,
          ),
          space,
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: AspectRatio(
                aspectRatio: 1,
                child: LayoutBuilder(
                  builder: (context, c) {
                    final map = _CountryMap(
                      data['grid'],
                      points,
                      layer == 'priority' ? 'empty' : layer,
                      color,
                      selection,
                    );
                    return Semantics(
                      label:
                          'Carte de Côte d’Ivoire. ${points.length} localités publiables. Le rapport fournit les valeurs détaillées.',
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (details) {
                          var nearest = 24.0;
                          Data? choice;
                          for (final r in points) {
                            final d =
                                (map.location(c.biggest, r) -
                                        details.localPosition)
                                    .distance;
                            if (d < nearest) {
                              choice = r;
                              nearest = d;
                            }
                          }
                          if (choice != null)
                            setState(() {
                              picked = choice;
                              other = null;
                            });
                        },
                        child: CustomPaint(painter: map),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          gap,
          if (selection == null)
            txt('Aucun groupe publiable sur cette couche.')
          else ...[
            txt(
              'Touchez un repère ou choisissez une localité dans la liste.',
              13,
              muted,
            ),
            gap,
            summary(selection),
            if (layer == 'priority') ...[space, compare(selection, rows)],
          ],
          gap,
          txt(
            'Fond indicatif par mailles de localités · GeoNames (CC BY 4.0) et © contributeurs OpenStreetMap (ODbL). Les cercles indiquent la valeur ou la borne basse de la tranche au centre public de chaque localité.',
            12,
            muted,
          ),
        ],
      ),
      padding: 14,
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = report;
    final rows = List<Data>.from(data?['items'] ?? []);
    final display = rows
        .where(
          (r) =>
              (layer == 'report' || r[layer] != null) &&
              r['area'].toString().toLowerCase().contains(filter),
        )
        .toList();
    if (layer != 'report' && layer != 'priority')
      display.sort((a, b) => (b[layer] as int).compareTo(a[layer]));
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1040),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(child: bold('Couverture des localités', 21)),
                IconButton(
                  tooltip: 'Actualiser',
                  onPressed: busy || saving ? null : () => load(days),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final n in [7, 30, 90])
                  ChoiceChip(
                    label: Text('$n jours'),
                    selected: n == days,
                    onSelected: busy || saving ? null : (_) => load(n),
                  ),
              ],
            ),
            space,
            if (busy)
              const LinearProgressIndicator()
            else if (error != null) ...[
              txt(error!),
              gap,
              button('Réessayer', () => load(days)),
            ] else if (data != null) ...[
              txt(
                "${data['start']} → ${data['end']} · ${dateStr(data['asOf'])} GMT",
                14,
                muted,
              ),
              gap,
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final item in _layers.entries)
                    ChoiceChip(
                      label: Text(item.value),
                      selected: item.key == layer,
                      onSelected: (_) => setState(() {
                        layer = item.key;
                        picked = null;
                        other = null;
                        filter = '';
                      }),
                    ),
                ],
              ),
              space,
              if (layer != 'report') coverage(data, rows),
              space,
              txt(
                "Seuil de ${data['threshold']} parents distincts par jour, matière et localité, ou ${data['threshold']} répétiteurs par localité. Une donnée masquée ne vaut pas zéro. Seuls les secteurs actifs de cette instance sont représentés.",
                13,
                muted,
              ),
              space,
              if (['radiusMeters', 'travelXof', 'report'].contains(layer)) ...[
                ExpansionTile(
                  title: const Text('Calcul des moyennes'),
                  tilePadding: EdgeInsets.zero,
                  children: [
                    txt(
                      'Les offres reflètent le relevé actuel. La période choisie concerne les demandes. Chaque répétiteur validé compte une fois, via la moyenne de ses offres actives dans la localité. Au moins ${data["threshold"]} répétiteurs distincts sont requis pour chaque mesure. Les valeurs absentes, les rayons nuls ou supérieurs à 10 km et les frais hors de 0 à 100 000 F CFA sont exclus. Les déplacements gratuits sont inclus.',
                      13,
                      muted,
                    ),
                  ],
                ),
                space,
              ],
              if (rows.isNotEmpty) ...[
                button(
                  'Exporter le rapport complet en CSV',
                  saving ? null : export,
                  icon: Icons.download_outlined,
                  secondary: true,
                ),
                space,
                TextField(
                  key: ValueKey(layer),
                  decoration: const InputDecoration(
                    labelText: 'Filtrer les localités',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (s) =>
                      setState(() => filter = s.trim().toLowerCase()),
                ),
                space,
              ],
              if (display.isEmpty)
                txt(
                  filter.isEmpty
                      ? 'Aucune localité publiable pour cette sélection.'
                      : 'Aucune localité trouvée.',
                ),
              for (final item in display) ...[
                if (layer == 'report')
                  summary(item)
                else
                  ListTile(
                    selected: picked == item,
                    selectedTileColor: mint,
                    title: bold(item['area']),
                    subtitle: txt(metric(item), 14, color),
                    trailing: const Icon(Icons.place_outlined),
                    onTap: () => setState(() {
                      picked = item;
                      other = null;
                    }),
                  ),
                gap,
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _CountryMap extends CustomPainter {
  _CountryMap(this.grid, this.items, this.layer, this.color, this.selected);
  final List grid;
  final List<Data> items;
  final String layer;
  final Color color;
  final Data? selected;

  Offset project(Size size, num lon, num lat) =>
      Offset((lon + 9) * size.width / 7, (11 - lat) * size.height / 7);
  Offset location(Size size, Data row) => project(size, row['lon'], row['lat']);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(16)),
      Paint()..color = const Color(0xffeff6f5),
    );
    final base = Paint()..color = const Color(0xffb6cdc7);
    for (final cell in grid) {
      canvas.drawCircle(
        project(size, cell[0] / 10, cell[1] / 10),
        size.width / 163,
        base,
      );
    }
    final maxValue = items.fold<int>(
      1,
      (m, row) => math.max<int>(m, row[layer]),
    );
    for (final row in items) {
      final center = location(size, row);
      final radius = 4 + math.sqrt(row[layer] / maxValue) * 9;
      canvas.drawCircle(
        center,
        radius,
        Paint()..color = color.withValues(alpha: .23),
      );
      canvas.drawCircle(center, radius * .55, Paint()..color = color);
    }
    if (selected != null) {
      final center = location(size, selected!);
      canvas.drawCircle(
        center,
        15,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = ink
          ..strokeWidth = 2,
      );
      final painter = TextPainter(
        text: TextSpan(
          text: selected!['area'],
          style: const TextStyle(
            fontSize: 13,
            color: Colors.white,
            fontWeight: FontWeight.w700,
          ),
        ),
        maxLines: 1,
        ellipsis: '…',
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: size.width - 24);
      final anchor = Offset(
        (center.dx - painter.width / 2)
            .clamp(10.0, size.width - painter.width - 10)
            .toDouble(),
        center.dy > 48 ? center.dy - 42 : center.dy + 24,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            anchor.dx - 6,
            anchor.dy - 4,
            painter.width + 12,
            painter.height + 8,
          ),
          const Radius.circular(6),
        ),
        Paint()..color = ink,
      );
      painter.paint(canvas, anchor);
      painter.dispose();
    }
  }

  @override
  bool shouldRepaint(_CountryMap old) =>
      old.layer != layer || old.selected != selected || old.grid != grid;
}
