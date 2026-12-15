import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../../network.dart';
import '../../ui.dart';

Future<Data?> pickHome(
  BuildContext context, {
  List places = const [],
  List<String> areas = const ["Cocody", "Angré"],
}) => showModalBottomSheet<Data>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  backgroundColor: Colors.white,
  constraints: const BoxConstraints(maxWidth: 540),
  builder: (_) => _LocationPicker(places, areas),
);

enum _Method { approximate, nearby, landmark, manual, gps }

class _LocationPicker extends StatefulWidget {
  const _LocationPicker(this.places, this.areas);
  final List<String> areas;
  final List places;
  @override
  State<_LocationPicker> createState() => _LocationPickerState();
}

class _LocationPickerState extends State<_LocationPicker> {
  final form = GlobalKey<FormState>();
  String label = 'Maison', instructions = '', lat = '', lon = '';
  late String area = widget.areas.first;
  String? landmark, error;
  _Method method = _Method.approximate;
  Position? fix;
  bool waiting = false;
  int request = 0;
  void clearPoint() {
    request++;
    waiting = false;
    fix = null;
    error = null;
    lat = lon = instructions = '';
    landmark = null;
    method = _Method.approximate;
  }

  Future<void> locate() async {
    final version = ++request;
    setState(() {
      waiting = true;
      fix = null;
      error = null;
    });
    try {
      var permission = await Geolocator.checkPermission();
      if (!mounted || version != request) return;
      if (permission == LocationPermission.denied)
        permission = await Geolocator.requestPermission();
      if (!mounted || version != request) return;
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always)
        throw 'Permission refusée';
      final result = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
      if (!mounted || version != request) return;
      if (result.accuracy <= 0 ||
          result.accuracy > 150 ||
          DateTime.now().difference(result.timestamp).inSeconds.abs() > 45) {
        setState(
          () => error =
              'Signal trop ancien ou imprécis. Réessayez ou choisissez un repère.',
        );
      } else if (!inRange(result.latitude, true) ||
          !inRange(result.longitude, false)) {
        setState(
          () => error =
              'Position hors de la zone pilote. Choisissez un autre point.',
        );
      } else {
        setState(() => fix = result);
      }
    } catch (_) {
      if (mounted && version == request)
        setState(
          () => error =
              'Position indisponible. Vérifiez la permission GPS ou choisissez une autre méthode.',
        );
    } finally {
      if (mounted && version == request) setState(() => waiting = false);
    }
  }

  bool inRange(double n, bool latitude) =>
      latitude ? n > 4 && n < 11 : n > -9 && n < -2;
  double? value(String s) => double.tryParse(s.trim().replaceAll(',', '.'));
  Widget coordinate(bool latitude) => TextFormField(
    keyboardType: const TextInputType.numberWithOptions(
      decimal: true,
      signed: true,
    ),
    decoration: InputDecoration(labelText: latitude ? 'Latitude' : 'Longitude'),
    validator: (s) {
      final n = value(s ?? '');
      return n != null && inRange(n, latitude)
          ? null
          : 'Vérifiez cette coordonnée.';
    },
    onChanged: (s) {
      if (latitude) {
        lat = s;
      } else {
        lon = s;
      }
    },
  );
  void save() {
    if (!form.currentState!.validate()) return;
    final nearby = method == _Method.nearby;
    final exact = method != _Method.approximate && !nearby;
    final name = nearby
        ? widget.places.firstWhere((item) => item['id'] == landmark)['label']
        : '';
    Navigator.pop<Data>(context, {
      'label': nearby ? 'Près de $name' : label.trim(),
      if (nearby) 'near': landmark,
      'area': area,
      'confirmed': exact,
      'instructions': !exact
          ? ''
          : method == _Method.landmark && instructions.trim().isEmpty
          ? 'Rendez-vous au repère choisi'
          : instructions.trim(),
      if (method == _Method.landmark)
        'landmark': "${area == 'Cocody' ? 'cocody' : 'angre'}-$landmark",
      if (method == _Method.gps) ...{
        'lat': fix!.latitude,
        'lon': fix!.longitude,
      },
      if (method == _Method.manual) ...{'lat': value(lat), 'lon': value(lon)},
    });
  }

  @override
  Widget build(BuildContext context) {
    final valid = method == _Method.landmark || method == _Method.nearby
        ? landmark != null
        : method != _Method.gps || fix != null;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 26),
        child: Form(
          key: form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: bold('Où aura lieu le cours ?', 22)),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    tooltip: 'Fermer',
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              gap,
              txt(
                'Votre téléphone est peut-être loin du lieu du cours. Confirmez le quartier.',
                14,
                muted,
              ),
              space,
              if (method != _Method.nearby)
                TextFormField(
                  decoration: const InputDecoration(labelText: 'Nom du lieu'),
                  initialValue: label,
                  maxLength: 40,
                  validator: (s) =>
                      s == null || s.trim().isEmpty ? 'Nommez ce lieu.' : null,
                  onChanged: (s) => label = s,
                ),
              if (widget.areas.length > 6)
                AreaSelector(
                  areas: widget.areas,
                  initial: area,
                  onSelected: (v) => setState(() {
                    area = v;
                    clearPoint();
                  }),
                )
              else
                Wrap(
                  spacing: 8,
                  children: [
                    for (final item in widget.areas)
                      ChoiceChip(
                        label: Text(item),
                        selected: area == item,
                        onSelected: (_) {
                          if (area != item)
                            setState(() {
                              area = item;
                              clearPoint();
                            });
                        },
                      ),
                  ],
                ),
              space,
              bold('Précision du lieu'),
              gap,
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final entry in {
                    _Method.approximate: 'Quartier seul',
                    if (area == 'Cocody' && widget.places.isNotEmpty)
                      _Method.nearby: 'Repère public',
                    if (area == 'Cocody' || area == 'Angré')
                      _Method.landmark: 'Repère fictif',
                    _Method.manual: 'Point manuel',
                    _Method.gps: 'GPS ponctuel',
                  }.entries)
                    ChoiceChip(
                      label: Text(entry.value),
                      selected: method == entry.key,
                      onSelected: (_) {
                        if (method != entry.key)
                          setState(() {
                            clearPoint();
                            method = entry.key;
                          });
                      },
                    ),
                ],
              ),
              space,
              if (method == _Method.approximate)
                panel(
                  txt(
                    'Recherche depuis le centre de $area. Vous devrez confirmer un point précis avant de réserver.',
                    14,
                  ),
                  color: paper,
                  padding: 14,
                ),
              if (method == _Method.nearby) ...[
                panel(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      bold('Chercher à proximité', 16, green),
                      gap,
                      txt(
                        'Choisissez un repère sans partager votre GPS. Vous devrez confirmer le lieu du cours avant toute demande.',
                        14,
                      ),
                    ],
                  ),
                  color: mint,
                  padding: 14,
                ),
                gap,
                for (final place in widget.places)
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                    leading: Icon(
                      landmark == place['id']
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      color: green,
                    ),
                    title: Text(place['label']),
                    selected: landmark == place['id'],
                    onTap: () => setState(() => landmark = place['id']),
                  ),
                gap,
                if (landmark != null)
                  SelectableText(
                    'Source · ${widget.places.firstWhere((p) => p["id"] == landmark)["source"]}',
                    style: const TextStyle(fontSize: 13, color: muted),
                  ),
              ],
              if (method == _Method.landmark) ...[
                txt(
                  'Démonstration uniquement. Ces repères fictifs ne correspondent pas à des lieux de rendez-vous réels.',
                  14,
                  muted,
                ),
                gap,
                for (final entry in const {
                  'marche': 'Marché du quartier',
                  'place': 'Place du quartier',
                }.entries)
                  ListTile(
                    leading: Icon(
                      landmark == entry.key
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      color: green,
                    ),
                    title: Text(entry.value),
                    selected: landmark == entry.key,
                    onTap: () => setState(() => landmark = entry.key),
                  ),
              ],
              if (method == _Method.manual) ...[
                txt(
                  'Vérifiez que le point correspond bien à $area. Le rayon pilote est de 5 km autour du centre du quartier.',
                  14,
                  muted,
                ),
                space,
                coordinate(true),
                space,
                coordinate(false),
              ],
              if (method == _Method.gps) ...[
                txt(
                  'Uniquement si vous êtes sur le lieu du cours. Une seule mesure, sans suivi. Le quartier choisi reste à vérifier.',
                  14,
                  muted,
                ),
                gap,
                button(
                  waiting
                      ? 'Recherche en cours…'
                      : 'Je suis sur le lieu du cours',
                  waiting ? null : locate,
                  secondary: true,
                  icon: Icons.my_location,
                ),
                if (error != null)
                  Semantics(
                    liveRegion: true,
                    child: txt(error!, 14, const Color(0xffa12a34)),
                  ),
                if (fix != null) ...[
                  gap,
                  txt(
                    "Vérifiez le point à $area · ${fix!.latitude.toStringAsFixed(5)}, ${fix!.longitude.toStringAsFixed(5)} · précision ${fix!.accuracy.ceil()} m",
                  ),
                ],
              ],
              if (method != _Method.approximate &&
                  method != _Method.nearby) ...[
                space,
                TextFormField(
                  key: ValueKey(method),
                  maxLength: 100,
                  decoration: InputDecoration(
                    labelText: method == _Method.landmark
                        ? 'Indications facultatives'
                        : 'Indications de rendez-vous',
                  ),
                  validator: (v) =>
                      method != _Method.landmark && (v ?? '').trim().isEmpty
                      ? 'Ajoutez une indication de rendez-vous.'
                      : null,
                  onChanged: (v) => instructions = v,
                ),
              ],
              space,
              button(
                method == _Method.nearby
                    ? 'Enregistrer cette zone'
                    : method == _Method.approximate
                    ? 'Enregistrer le quartier'
                    : 'Confirmer ce point à $area',
                valid ? save : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// ListView.builder keeps a national catalogue from creating a chip per area.
class AreaSelector extends StatefulWidget {
  const AreaSelector({
    super.key,
    required this.areas,
    required this.initial,
    required this.onSelected,
  });
  final List<String> areas;
  final String initial;
  final ValueChanged<String> onSelected;
  @override
  State<AreaSelector> createState() => _AreaSelectorState();
}

class _AreaSelectorState extends State<AreaSelector> {
  late String current = widget.initial;
  Future<void> choose() async {
    var options = widget.areas;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => Dialog(
          insetPadding: const EdgeInsets.all(16),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 480, maxHeight: 480),
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                TextField(
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Rechercher un secteur',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (text) => update(() {
                    final query = text.trim().toLowerCase();
                    options = widget.areas
                        .where((a) => a.toLowerCase().contains(query))
                        .toList();
                  }),
                ),
                if (options.isEmpty)
                  const Text('Aucun secteur ouvert sous ce nom.'),
                Expanded(
                  child: ListView.builder(
                    itemCount: options.length,
                    itemBuilder: (_, i) => ListTile(
                      title: Text(options[i]),
                      selected: current == options[i],
                      onTap: () => Navigator.pop(ctx, options[i]),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Annuler'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (mounted && choice != null && choice != current) {
      setState(() => current = choice);
      widget.onSelected(choice);
    }
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: choose,
    icon: const Icon(Icons.place_outlined),
    label: Text('Secteur · $current'),
  );
}
