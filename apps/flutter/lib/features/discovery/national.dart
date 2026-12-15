import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../network.dart';
import '../../ui.dart';

Stream<Position> _watch() async* {
  // On the web, watchPosition itself asks for permission, including on Safari.
  if (!kIsWeb) {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw 'Activez la localisation dans les réglages du téléphone.';
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission != LocationPermission.always &&
        permission != LocationPermission.whileInUse) {
      throw 'GPS refusé. Vous pouvez chercher un lieu par son nom.';
    }
  }
  yield* Geolocator.getPositionStream(
    locationSettings: const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 50,
    ),
  );
}

class NationalLocator extends StatefulWidget {
  const NationalLocator({
    super.key,
    required this.api,
    required this.city,
    required this.areas,
    this.allowAddress = false,
    this.watch = _watch,
  });

  final Api api;
  final String city;
  final List<String> areas;
  final bool allowAddress;
  final Stream<Position> Function() watch;

  @override
  State<NationalLocator> createState() => _NationalLocatorState();
}

class _NationalLocatorState extends State<NationalLocator>
    with WidgetsBindingObserver {
  final query = TextEditingController();
  StreamSubscription<Position>? subscription;
  Timer? debounce, timeout, end;
  List<Data> results = [];
  String? notice;
  int generation = 0;
  bool tracking = false;
  bool loading = false;
  Timer? cooldown;
  Position? pending;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (tracking &&
        (state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden ||
            state == AppLifecycleState.detached)) {
      stop('Localisation suspendue en arrière-plan.');
    }
  }

  void cancel() {
    generation++;
    tracking = loading = false;
    cooldown?.cancel();
    pending = null;
    subscription?.cancel();
    subscription = null;
    debounce?.cancel();
    timeout?.cancel();
    end?.cancel();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    cancel();
    query.dispose();
    super.dispose();
  }

  void stop(String reason) {
    cancel();
    setState(() {
      results = [];
      notice = reason;
    });
  }

  void start() {
    FocusScope.of(context).unfocus();
    query.clear();
    cancel();
    setState(() {
      tracking = true;
      notice = 'Recherche du signal…';
      results = [];
    });
    timeout = Timer(
      const Duration(seconds: 30),
      () => stop('Signal indisponible. Vérifiez vos réglages ou tapez un nom.'),
    );
    end = Timer(
      const Duration(minutes: 5),
      () => stop('Localisation terminée.'),
    );
    subscription = widget.watch().listen(
      resolve,
      onError: (Object error) => stop(
        error is String
            ? error
            : 'Localisation indisponible. Vérifiez la permission ou tapez un nom.',
      ),
      onDone: () => stop('Localisation terminée.'),
      cancelOnError: true,
    );
  }

  Future<void> resolve(Position fix) async {
    if (!mounted || !tracking || ModalRoute.of(context)?.isCurrent == false)
      return;
    final now = DateTime.now();
    if (!fix.accuracy.isFinite ||
        fix.accuracy <= 0 ||
        fix.accuracy > 500 ||
        now.difference(fix.timestamp).inSeconds.abs() > 45) {
      generation++;
      pending = null;
      setState(() {
        notice = 'Signal imprécis ou trop ancien.';
        results = [];
      });
      return;
    }
    if (!(fix.latitude > 4 &&
        fix.latitude < 11 &&
        fix.longitude > -9 &&
        fix.longitude < -2)) {
      stop('Position hors de la zone de recherche ivoirienne.');
      return;
    }
    timeout?.cancel();
    if (cooldown?.isActive == true) {
      pending = fix;
      return;
    }
    cooldown = Timer(const Duration(seconds: 2), () {
      final next = pending;
      pending = null;
      if (next != null) resolve(next);
    });
    final lookup = ++generation;
    try {
      final Data point = await widget.api.call('locations/reverse', {
        'consent': true,
        'lat': double.parse(fix.latitude.toStringAsFixed(3)),
        'lon': double.parse(fix.longitude.toStringAsFixed(3)),
      });
      if (lookup != generation) return;
      setState(() {
        notice =
            'Repère proche · ${two(now.hour)} h ${two(now.minute)} · '
            'précision du capteur ±${fix.accuracy.ceil()} m';
        results = [point];
      });
    } catch (_) {
      if (lookup == generation)
        stop('Repère introuvable ou service indisponible. Essayez par nom.');
    }
  }

  void search(String text) {
    final term = text.trim();
    cancel();
    setState(() {
      notice = null;
      results = [];
      loading = term.length >= 2;
    });
    if (!loading) return;
    final lookup = generation;
    debounce = Timer(const Duration(milliseconds: 350), () async {
      try {
        final Data data = await widget.api.call(
          'locations?q=${Uri.encodeQueryComponent(term)}',
        );
        if (lookup != generation) return;
        setState(() {
          results = List<Data>.from(data['items']);
          loading = false;
          if (results.isEmpty)
            notice = 'Aucun repère trouvé. Essayez un autre nom.';
        });
      } catch (_) {
        if (lookup == generation) stop('Recherche indisponible. Réessayez.');
      }
    });
  }

  Widget source(String name, String link) => TextButton(
    onPressed: () async {
      if (tracking) stop('Localisation arrêtée.');
      try {
        if (await launchUrl(Uri.parse(link))) return;
      } catch (_) {
        // Keep the attribution accessible even without an external browser.
      }
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: SelectableText(link)));
    },
    child: txt(name, 12, green),
  );

  Widget place(Data item) {
    final name = item['name'] as String;
    final boundary = item['boundary'] as String? ?? '';
    final area = widget.areas
        .where((a) => a.toLowerCase() == name.toLowerCase())
        .firstOrNull;
    final details = [
      item['kind'],
      if (item['nearby_city'] is String && item['nearby_city'] != '')
        "près de ${item['nearby_city']}",
      item['region'],
      if (item['distance_m'] != null) 'à environ ${item['distance_m']} m',
    ].whereType<String>().where((v) => v.isNotEmpty).join(' · ');
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            bold(name, 18, green),
            txt(details, 14, muted),
            if (boundary.isNotEmpty) ...[
              gap,
              txt('Zone indicative · $boundary', 14, green),
              if (item['kind'] == 'ville' &&
                  boundary.toLowerCase() != name.toLowerCase())
                txt(
                  'Les deux sources indiquent des noms différents. Vérifiez la commune avant de choisir votre lieu.',
                  13,
                  muted,
                )
              else if (item['boundary_uncertain'] == true)
                txt('Limites à confirmer sur place.', 13, muted),
            ],
            if (item['kind'] == 'ville' && item['distance_m'] != null)
              txt('Quartier à préciser', 14, muted),
            if (area != null && widget.allowAddress)
              TextButton(
                onPressed: () {
                  cancel();
                  Navigator.pop(context, area);
                },
                child: const Text('Préparer un lieu de cours ici'),
              ),
          ],
        ),
        color: mint,
        padding: 14,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      txt(
        'Le GPS envoie à MINPROF une position arrondie au millième de degré pendant 5 minutes au maximum, sur cet écran. Fermez pour arrêter. Votre adresse de cours reste inchangée.',
        14,
        muted,
      ),
      gap,
      button(
        tracking ? 'Arrêter la localisation' : 'Accepter et me localiser',
        tracking ? () => stop('Localisation arrêtée.') : start,
        icon: tracking ? Icons.stop_circle_outlined : Icons.my_location,
      ),
      space,
      TextField(
        controller: query,
        onChanged: search,
        maxLength: 80,
        textInputAction: TextInputAction.search,
        decoration: const InputDecoration(
          prefixIcon: Icon(Icons.search),
          labelText: 'Ville ou quartier',
          hintText: 'Ex. Grand-Lahou',
          counterText: '',
        ),
      ),
      gap,
      txt(
        'Les repères indiquent une proximité. Confirmez le quartier avant de choisir le lieu du cours.',
        13,
        muted,
      ),
      gap,
      Wrap(
        children: [
          source('GeoNames (CC BY 4.0)', 'https://www.geonames.org'),
          source(
            '© les contributeurs d’OpenStreetMap (ODbL)',
            'https://www.openstreetmap.org/copyright',
          ),
        ],
      ),
      if (loading) const LinearProgressIndicator(),
      if (notice != null) Semantics(liveRegion: true, child: bold(notice!, 14)),
      for (final result in results) place(result),
    ],
  );
}
