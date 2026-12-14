part of '../../main.dart';

extension LessonMaterials on AppState {
  List<Widget> materialControls(Data b) {
    if ((!teacher && !parent) ||
        b['blocked'] == true ||
        !const {
          'Confirmée',
          'En route',
          'Sur place',
          'En cours',
          'À valider',
          'Terminée',
        }.contains(b['state']))
      return [];
    return [
      gap,
      button(
        'Fiches pédagogiques',
        () => run(() async {
          final session = api.sessionId;
          final route = "materials/${b['id']}";
          final list = await api.call(route) as Data;
          if (!mounted || session != api.sessionId) return;
          final result = await sheet<String>(
            'Fiches pédagogiques',
            (_) => MaterialsPanel(
              api: api,
              initial: list,
              route: route,
              teacher: teacher,
              lesson: "${b['subject']} · ${dateStr(b['start'])}",
            ),
          );
          if (result == 'expired') throw SessionExpired();
        }),
        secondary: true,
        icon: Icons.description_outlined,
      ),
    ];
  }
}

const _materialMax = 32768;

const _binaryMax = 1024 * 1024;
const _formats = {'pdf': 'PDF', 'png': 'PNG', 'jpg': 'JPEG'};
const _privacyNotice =
    'Protégez les mineurs. Retirez les noms, portraits, coordonnées, noms d’école et autres signes permettant d’identifier un enfant, y compris dans les propriétés du document.';

bool _matchesFormat(String format, List<int> bytes) {
  final signature = switch (format) {
    'pdf' => [37, 80, 68, 70, 45],
    'png' => [137, 80, 78, 71, 13, 10, 26, 10],
    'jpg' => [255, 216, 255],
    _ => <int>[],
  };
  if (signature.isEmpty || bytes.length <= signature.length) return false;
  for (var i = 0; i < signature.length; i++) {
    if (bytes[i] != signature[i]) return false;
  }
  return true;
}

Future<List<int>> _boundedRead(
  PlatformFile file,
  int limit,
  String message,
) async {
  if (file.size > limit) throw message;
  final bytes = <int>[];
  final input = file.readStream;
  if (input == null) throw 'Impossible de lire ce fichier.';
  await for (final chunk in input) {
    if (bytes.length + chunk.length > limit) throw message;
    bytes.addAll(chunk);
  }
  return bytes;
}

// Contrôle local pour le choix du fichier. Seul le serveur autorise le partage.
Future<({String format, int size, String encoded})> readBinaryMaterial(
  PlatformFile file,
  int maxBytes,
) async {
  final extension = file.extension?.toLowerCase();
  final format = extension == 'jpeg' ? 'jpg' : extension;
  if (format == null || !_formats.containsKey(format))
    throw 'Choisissez un PDF ou une image JPEG ou PNG.';
  final bytes = await _boundedRead(
    file,
    maxBytes.clamp(0, _binaryMax),
    'Ce document dépasse la taille autorisée.',
  );
  if (!_matchesFormat(format, bytes))
    throw 'Le contenu du fichier ne correspond pas à son extension.';
  return (format: format, size: bytes.length, encoded: base64Encode(bytes));
}

Future<String> readMaterialFile(PlatformFile file) async {
  if (!file.name.toLowerCase().endsWith('.txt'))
    throw 'Choisissez un fichier .txt.';
  final bytes = await _boundedRead(
    file,
    _materialMax,
    'La fiche dépasse 32 Ko.',
  );
  try {
    final value = utf8
        .decode(bytes)
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');
    if (value.trim().isEmpty) throw 'La fiche est vide.';
    if (RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]').hasMatch(value))
      throw const FormatException();
    return value;
  } on FormatException {
    throw 'Choisissez un fichier texte encodé en UTF-8.';
  }
}

class MaterialsPanel extends StatefulWidget {
  const MaterialsPanel({
    super.key,
    required this.api,
    required this.initial,
    required this.route,
    required this.teacher,
    required this.lesson,
    this.save,
    this.pickBinary,
    this.saveBinary,
  });
  final Future<PlatformFile?> Function()? pickBinary;
  final Future<void> Function(String, List<int>)? saveBinary;
  final Api api;
  final Data initial;
  final String route, lesson;
  final bool teacher;
  final Future<void> Function(String name, String text)? save;
  @override
  State<MaterialsPanel> createState() => _MaterialsPanelState();
}

class _MaterialsPanelState extends State<MaterialsPanel>
    with WidgetsBindingObserver {
  late final String session;
  late Data list = widget.initial;
  final title = TextEditingController(), content = TextEditingController();
  bool busy = false, composing = false, review = false;
  String? message, error;
  Data? reading, removing;
  ({String format, int size, String encoded})? attachment;
  bool privacyConfirmed = false;
  bool get binaryEnabled =>
      list['binary_enabled'] == true &&
      list['max_binary_bytes'] is int &&
      list['max_binary_bytes'] > 0;
  int get maxBinary => (list['max_binary_bytes'] as int).clamp(0, _binaryMax);
  bool get binaryView => reading?['format'] != null;
  int readGeneration = 0;
  bool get active =>
      mounted &&
      session == widget.api.sessionId &&
      ModalRoute.of(context)?.isCurrent == true;
  List<Data> get items => (list['items'] as List).cast<Data>();
  bool get canUpload =>
      widget.teacher &&
      list['can_upload'] == true &&
      items.length < list['limit'];

  @override
  void initState() {
    super.initState();
    // Capture the session before any asynchronous action.
    session = widget.api.sessionId;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      readGeneration++;
      if (reading != null) setState(() => reading = null);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    title.dispose();
    content.dispose();
    super.dispose();
  }

  void reset() {
    reading = null;
    removing = null;
    attachment = null;
    privacyConfirmed = false;
    composing = false;
    review = false;
    message = null;
    error = null;
    content.clear();
    title.clear();
  }

  Future<void> perform(Future<void> Function() action) async {
    if (busy || !active) return;
    setState(() {
      busy = true;
      error = null;
      message = null;
    });
    try {
      await action();
    } on SessionExpired {
      if (mounted && ModalRoute.of(context)?.isCurrent == true)
        Navigator.pop(context, 'expired');
    } catch (e) {
      if (active)
        error = e is String
            ? e
            : 'Opération non confirmée. Vérifiez la connexion et réessayez.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> refresh() async {
    final updated = await widget.api.call(widget.route) as Data;
    if (active) list = updated;
  }

  Future<void> importFile() => perform(() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['txt'],
      withReadStream: true,
      withData: false,
    );
    if (!active || result == null) return;
    final text = await readMaterialFile(result.files.single);
    if (active) content.text = text;
  });

  Future<void> attach() => perform(() async {
    if (!canUpload || !binaryEnabled || content.text.isNotEmpty) return;
    final file = widget.pickBinary != null
        ? await widget.pickBinary!()
        : (await FilePicker.platform.pickFiles(
            type: FileType.custom,
            allowedExtensions: ['pdf', 'png', 'jpg', 'jpeg'],
            withReadStream: true,
            withData: false,
          ))?.files.single;
    if (!active || file == null) return;
    final selected = await readBinaryMaterial(file, maxBinary);
    if (active) {
      attachment = selected;
      privacyConfirmed = false;
    }
  });

  void preview() {
    setState(() {
      error = null;
      if (title.text.trim().isEmpty || title.text.trim().runes.length > 80) {
        error = 'Précisez un titre de 1 à 80 caractères.';
      } else if (attachment != null) {
        privacyConfirmed = false;
        review = true;
      } else if (content.text.trim().isEmpty) {
        error = 'Ajoutez le contenu de la fiche.';
      } else if (utf8.encode(content.text.trim()).length > _materialMax) {
        error = 'La fiche dépasse 32 Ko.';
      } else {
        review = true;
      }
    });
  }

  Future<void> publish() => perform(() async {
    if (!review || !canUpload) return;
    final document = attachment;
    if (document != null && (!binaryEnabled || !privacyConfirmed)) return;
    final receipt = await widget.api.call(widget.route, {
      'title': title.text.trim(),
      if (document == null)
        'text': content.text.trim()
      else ...{
        'format': document.format,
        'base64': document.encoded,
      },
    });
    if (!active) return;
    if (receipt['id'] is! String)
      throw 'Actualisez la liste avant de réessayer.';
    reset();
    message = 'Fiche partagée avec la famille.';
    await refresh();
  });

  Future<void> remove() => perform(() async {
    if (!widget.teacher || removing == null) return;
    final id = removing!['id'];
    final result = await widget.api.call(
      'materials/$id/remove',
      null,
      'DELETE',
    );
    if (!active) return;
    if (result['removed'] != true)
      throw 'Vérifiez la liste avant de réessayer.';
    list = {...list, 'items': items.where((item) => item['id'] != id).toList()};
    reset();
    message = 'Fiche retirée.';
    await refresh();
  });

  Future<void> saveDocument(Data item, Data response) async {
    final format = item['format'];
    final encoded = response['base64'];
    const invalid = 'Document invalide ou incomplet. Actualisez la liste.';
    if (!_formats.containsKey(format) ||
        response['format'] != format ||
        encoded is! String ||
        encoded.length > 4 * ((_binaryMax + 2) ~/ 3))
      throw invalid;
    final bytes = base64Decode(encoded);
    if (bytes.length != item['size'] ||
        bytes.length > _binaryMax ||
        !_matchesFormat(format, bytes))
      throw invalid;
    final name = "fiche-${item['id']}.$format";
    if (widget.saveBinary != null) {
      await widget.saveBinary!(name, bytes);
    } else {
      await FilePicker.platform.saveFile(fileName: name, bytes: bytes);
    }
  }

  Future<void> open(Data item, {bool download = false}) => perform(() async {
    final format = item['format'];
    if (item['id'] is! String ||
        !RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(item['id']))
      throw 'Référence de fiche invalide.';
    if (format != null) {
      if (!_formats.containsKey(format))
        throw 'Format de document non reconnu.';
      if (!download) {
        reading = item;
        return;
      }
    }
    final generation = readGeneration;
    final route = "materials/${item['id']}";
    if (download) reading = null;
    final grant = await widget.api.call('$route/access', {});
    if (!active || generation != readGeneration) return;
    final response = await widget.api.call('$route/download', {
      'token': grant['access_token'],
    });
    if (!active || generation != readGeneration) return;
    if (format != null) {
      await saveDocument(item, response as Data);
      if (active && generation == readGeneration) {
        reading = item;
        message = 'Vérifiez le fichier dans vos téléchargements.';
      }
      return;
    }
    final text = response['text'] as String;
    if (!download) {
      reading = {...item, 'text': text};
      return;
    }
    // Ne jamais utiliser un chemin fourni par le répétiteur.
    final filename = "fiche-${item['id']}.txt";
    if (widget.save != null) {
      await widget.save!(filename, text);
    } else {
      await FilePicker.platform.saveFile(
        fileName: filename,
        bytes: utf8.encode(text),
      );
    }
    if (active && generation == readGeneration) {
      reading = {...item, 'text': text};
      message = 'Vérifiez le fichier dans vos téléchargements.';
    }
  });

  Widget details(String format, int size) => panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bold("${_formats[format]} · $size octets", 16, green),
        gap,
        txt(
          'Aucun aperçu dans l’application. Le fichier ne s’ouvre pas automatiquement.',
          14,
          muted,
        ),
      ],
    ),
    color: paper,
    padding: 14,
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      bold(widget.lesson, 16, green),
      space,
      if (composing) ...[
        if (review) ...[
          bold(title.text.trim(), 20),
          gap,
          if (attachment == null)
            SelectableText(content.text.trim())
          else ...[
            details(attachment!.format, attachment!.size),
            space,
            txt(_privacyNotice, 14),
            CheckboxListTile(
              value: privacyConfirmed,
              onChanged: busy
                  ? null
                  : (value) => setState(() => privacyConfirmed = value == true),
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
              title: txt(
                'J’ai vérifié ce document et retiré les données personnelles.',
                14,
              ),
            ),
          ],
          space,
          txt(
            'Cette fiche sera accessible à la famille de cette séance.',
            14,
            muted,
          ),
          gap,
          button(
            'Partager avec la famille',
            busy || attachment != null && !privacyConfirmed ? null : publish,
          ),
          gap,
          button(
            'Modifier',
            busy
                ? null
                : () => setState(() {
                    review = false;
                    error = null;
                  }),
            secondary: true,
          ),
        ] else ...[
          txt(
            'Rédigez un exercice ou importez un fichier .txt en UTF-8 de 32 Ko maximum. Évitez les noms, coordonnées, liens et informations privées.',
            14,
            muted,
          ),
          space,
          TextField(
            controller: title,
            enabled: !busy,
            maxLength: 80,
            decoration: const InputDecoration(labelText: 'Titre'),
          ),
          gap,
          if (attachment != null) ...[
            details(attachment!.format, attachment!.size),
            gap,
            button(
              'Enlever le fichier',
              busy
                  ? null
                  : () => setState(() {
                      attachment = null;
                      privacyConfirmed = false;
                    }),
              secondary: true,
            ),
          ] else ...[
            TextField(
              controller: content,
              enabled: !busy,
              minLines: 5,
              maxLines: 12,
              keyboardType: TextInputType.multiline,
              decoration: const InputDecoration(
                labelText: 'Contenu de la fiche',
                alignLabelWithHint: true,
              ),
            ),
            gap,
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: content,
              builder: (_, value, _) => value.text.isEmpty
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        button(
                          'Importer un fichier TXT',
                          busy ? null : importFile,
                          secondary: true,
                          icon: Icons.upload_file,
                        ),
                        if (binaryEnabled) ...[
                          gap,
                          button(
                            'Joindre un PDF ou une image',
                            busy ? null : attach,
                            secondary: true,
                            icon: Icons.attach_file,
                          ),
                          gap,
                          txt(
                            'PDF simple sans mot de passe de 20 pages maximum, JPEG ou PNG fixe de 8 mégapixels maximum. Limite de ${maxBinary ~/ 1024} Kio. Analyse avant partage.',
                            13,
                            muted,
                          ),
                          gap,
                          txt(_privacyNotice, 13, muted),
                        ],
                      ],
                    )
                  : txt(
                      "${utf8.encode(value.text).length} / 32 768 octets",
                      13,
                      muted,
                    ),
            ),
            gap,
          ],
          button(
            attachment == null ? 'Relire la fiche' : 'Vérifier le document',
            busy ? null : preview,
          ),
        ],
        gap,
        button('Annuler', busy ? null : () => setState(reset), secondary: true),
      ] else if (reading != null) ...[
        bold(reading!['title'], 20),
        gap,
        if (binaryView)
          details(reading!['format'], reading!['size'])
        else
          SelectableText(reading!['text']),
        space,
        txt(
          'Conservez ce fichier sur un appareil privé. Une copie téléchargée reste sur cet appareil même après retrait de la fiche.',
          14,
          muted,
        ),
        gap,
        button(
          binaryView
              ? "Télécharger le fichier ${_formats[reading!['format']]}"
              : 'Télécharger le fichier TXT',
          busy ? null : () => open(reading!, download: true),
          icon: Icons.download_outlined,
        ),
        gap,
        button(
          'Retour aux fiches',
          busy ? null : () => setState(reset),
          secondary: true,
        ),
      ] else if (removing != null) ...[
        bold("Retirer « ${removing!['title']} » ?", 18),
        gap,
        txt(
          'La famille perdra l’accès à cette fiche. Les copies déjà enregistrées resteront sur les appareils.',
        ),
        space,
        button('Confirmer le retrait', busy ? null : remove),
        gap,
        button('Annuler', busy ? null : () => setState(reset), secondary: true),
      ] else ...[
        if (items.isEmpty) txt('Aucune fiche partagée pour cette séance.'),
        if (canUpload) ...[
          gap,
          button(
            'Nouveau document',
            busy
                ? null
                : () => setState(() {
                    reset();
                    composing = true;
                  }),
            icon: Icons.add,
          ),
        ],
        if (widget.teacher) ...[
          gap,
          txt("${items.length} / ${list['limit']} fiches", 14, muted),
        ],
        for (final item in items) ...[
          space,
          panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (item['format'] != null) ...[
                  bold(_formats[item['format']] ?? 'Document', 14, green),
                  gap,
                ],
                bold(item['title'], 17),
                gap,
                txt(
                  "${dateStr(item['created'])} · ${item['size']} octets",
                  13,
                  muted,
                ),
                gap,
                button(
                  item['format'] == null
                      ? 'Lire la fiche'
                      : 'Détails du document',
                  busy ? null : () => open(item),
                  secondary: true,
                ),
                if (widget.teacher)
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => setState(() {
                            reset();
                            removing = item;
                          }),
                    child: const Text('Retirer la fiche'),
                  ),
              ],
            ),
            padding: 14,
            color: paper,
          ),
        ],
        gap,
        button(
          'Actualiser',
          busy ? null : () => perform(refresh),
          secondary: true,
        ),
      ],
      if (busy) ...[gap, const LinearProgressIndicator()],
      if (message != null) ...[
        space,
        Semantics(liveRegion: true, child: txt(message!, 15, green)),
      ],
      if (error != null) ...[
        space,
        Semantics(
          liveRegion: true,
          child: txt(error!, 15, Theme.of(context).colorScheme.error),
        ),
      ],
    ],
  );
}
