import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../network.dart';
import '../../ui.dart';

bool canOpenExport(Data request) =>
    request['kind'] == 'export' && request['state'] == 'Réponse transmise';

Future<void> _saveJson(String contents) async {
  await FilePicker.platform.saveFile(
    fileName: 'minprof-donnees.json',
    bytes: utf8.encode(contents),
  );
}

class PrivacyExport extends StatefulWidget {
  const PrivacyExport({
    super.key,
    required this.api,
    required this.requestId,
    this.web = kIsWeb,
    this.download = _saveJson,
  });
  final Api api;
  final String requestId;
  final bool web;
  final Future<void> Function(String) download;
  @override
  State<PrivacyExport> createState() => _PrivacyExportState();
}

class _PrivacyExportState extends State<PrivacyExport>
    with WidgetsBindingObserver {
  final code = TextEditingController();
  late final String session;
  String? error, message, localCode, json, scope;
  List<String>? preview;
  bool busy = false, sent = false, confirmCopy = false, concealed = false;

  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    code.dispose();
    json = null;
    preview = null;
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Autoriser la lecture du SMS, mais ne jamais rouvrir un export en arrière-plan.
    if (state != AppLifecycleState.resumed && json != null) {
      setState(() {
        json = null;
        preview = null;
        concealed = true;
      });
      if (ModalRoute.of(context)?.isCurrent == true) Navigator.pop(context);
    }
  }

  bool get active =>
      mounted && !concealed && ModalRoute.of(context)?.isCurrent == true;
  void checkSession() {
    if (widget.api.sessionId != session) throw SessionExpired();
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy || !active) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = message = null;
    });
    try {
      checkSession();
      await task();
    } on SessionExpired {
      if (mounted && active) Navigator.pop(context, 'expired');
    } catch (e) {
      if (active) error = e is String ? e : 'Action impossible. Réessayez.';
    } finally {
      if (active) setState(() => busy = false);
    }
  }

  void requestCode() => run(() async {
    final result = await widget.api.call('me/privacy/challenge', {
      'kind': 'export',
      'request_id': widget.requestId,
    });
    if (!mounted || !active) return;
    checkSession();
    localCode = result['localCode'];
    code.clear();
    sent = true;
  });

  void verify() => run(() async {
    final pin = code.text.trim();
    if (!RegExp(r'^[0-9]{6}$').hasMatch(pin))
      throw 'Entrez les six chiffres du code.';
    final data = await widget.api.call(
      'me/privacy/${widget.requestId}/export',
      {'code': pin},
    );
    if (!mounted || !active) return;
    checkSession();
    code.clear();
    localCode = null;
    if (data is! Data || data['schema'] != 'minprof.personal.v1') {
      throw 'Format de fichier inattendu. Contactez l’assistance.';
    }
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      Navigator.pop(context);
      return;
    }
    scope = data["scope"] as String?;
    json = const JsonEncoder.withIndent('  ').convert(data);
  });

  void save() => run(() async {
    if (widget.web) {
      await widget.download(json!);
      message =
          'Téléchargement demandé. Vérifiez les téléchargements du navigateur.';
    } else if (confirmCopy) {
      await Clipboard.setData(ClipboardData(text: json!));
      confirmCopy = false;
      message = 'Données copiées. Videz votre presse-papiers après usage.';
    }
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      bold('Protégez vos informations', 17),
      gap,
      txt(
        'Ce fichier JSON peut contenir vos coordonnées, vos adresses et des informations sur vos enfants. Utilisez un appareil personnel et gardez le fichier dans un espace sécurisé.',
        14,
        muted,
      ),
      space,
      if (!sent) ...[
        txt(
          'Un nouveau code à usage unique est nécessaire pour accéder à vos données.',
        ),
        space,
        button('Demander le code', busy ? null : requestCode),
      ] else if (json == null) ...[
        txt(
          localCode == null
              ? 'Saisissez le code reçu par SMS.'
              : 'Code simulé · $localCode',
        ),
        txt('Valable 5 minutes', 14, muted),
        gap,
        TextField(
          controller: code,
          enabled: !busy,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          maxLength: 6,
          decoration: const InputDecoration(labelText: 'Code à six chiffres'),
        ),
        button('Préparer mon export', busy ? null : verify),
        TextButton(
          onPressed: busy ? null : requestCode,
          child: const Text('Demander un nouveau code'),
        ),
      ] else ...[
        bold('Export prêt', 17, green),
        if (scope != null) txt(scope!, 14, muted),
        gap,
        txt(
          'Fermer cette fenêtre efface l’aperçu. Les copies que vous créez restent sur l’appareil.',
          14,
          muted,
        ),
        space,
        if (widget.web)
          button(
            'Télécharger le fichier JSON',
            busy ? null : save,
            icon: Icons.download_outlined,
          )
        else if (confirmCopy) ...[
          txt(
            'D’autres applications ou appareils synchronisés peuvent lire votre presse-papiers. Copier toutes les données ?',
          ),
          gap,
          button('Confirmer la copie', busy ? null : save),
          TextButton(
            onPressed: busy ? null : () => setState(() => confirmCopy = false),
            child: const Text('Annuler'),
          ),
        ] else
          button(
            'Copier mes données',
            busy
                ? null
                : () => setState(() {
                    message = null;
                    confirmCopy = true;
                  }),
          ),
        gap,
        button(
          preview == null ? 'Consulter mes données' : 'Masquer mes données',
          busy
              ? null
              : () => setState(
                  () => preview = preview == null
                      ? const LineSplitter().convert(json!)
                      : null,
                ),
          secondary: true,
        ),
        if (preview case final lines?) ...[
          gap,
          SizedBox(
            height: 260,
            child: ListView.builder(
              primary: false,
              itemCount: lines.length,
              itemBuilder: (_, index) => Text(
                lines[index],
                style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
              ),
            ),
          ),
        ],
      ],
      if (busy) const LinearProgressIndicator(),
      if (error != null || message != null) ...[
        gap,
        Semantics(
          liveRegion: true,
          child: txt(
            error ?? message!,
            14,
            error != null ? Theme.of(context).colorScheme.error : green,
          ),
        ),
      ],
    ],
  );
}
