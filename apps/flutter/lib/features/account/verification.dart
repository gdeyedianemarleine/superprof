part of '../../main.dart';

extension TeacherVerification on AppState {
  Widget verificationCard(Data item) {
    final approved = item['approved'] == true;
    final count = (item['docs'] as List).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bold(item['name'], 18),
        txt(
          '${approved ? 'Profil validé' : 'À vérifier'} · $count/2 justificatifs · v${item['version']}',
          14,
          muted,
        ),
        if ((item['reason'] ?? '').isNotEmpty) ...[gap, txt(item['reason'])],
        space,
        button(
          'Examiner le dossier',
          () => run(() async {
            final outcome = await sheet<String>(
              'Vérification du dossier',
              (_) => VerificationForm(api: api, item: item),
            );
            if (outcome == 'expired') throw SessionExpired();
            if (outcome == 'saved' || outcome == 'refresh') {
              await load();
              say(
                outcome == 'saved'
                    ? 'Décision enregistrée.'
                    : 'Dossier actualisé. Vérifiez la dernière version avant toute nouvelle décision.',
              );
            }
          }),
        ),
      ],
    );
  }
}

class VerificationForm extends StatefulWidget {
  const VerificationForm({
    super.key,
    required this.api,
    required this.item,
    this.savePdf,
  });
  final Api api;
  final Data item;
  final Future<void> Function(String fileName, String base64Content)? savePdf;
  @override
  State<VerificationForm> createState() => _VerificationFormState();
}

class _VerificationFormState extends State<VerificationForm> {
  static const names = {'identity': 'Identité', 'diploma': 'Diplôme'};
  final checked = <String>{}, downloaded = <String>{};
  final reason = TextEditingController();
  final form = GlobalKey<FormState>();
  late final String session;
  late final documents = {for (final d in widget.item['docs']) d['kind']: d};
  bool busy = false, expired = false;
  String? error;
  bool get approved => widget.item['approved'] == true;

  @override
  void initState() {
    super.initState();
    // Figer la session d’ouverture avant toute interaction asynchrone.
    session = widget.api.sessionId;
  }

  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy || expired) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (session != widget.api.sessionId) throw SessionExpired();
      await action();
    } on SessionExpired {
      if (mounted) Navigator.pop(context, 'expired');
    } catch (e) {
      if (!mounted) return;
      if (e is String &&
          RegExp(
            'modifi|version|périm|obsolète|introuvable|actualis|recharg|remplac|409',
            caseSensitive: false,
          ).hasMatch(e)) {
        expired = true;
        checked.clear();
        downloaded.clear();
        Navigator.pop(context, 'refresh');
      } else {
        error = e is String
            ? e
            : 'Opération non confirmée. Vérifiez la connexion ou actualisez le dossier.';
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> download(String key) => run(() async {
    final doc = documents[names[key]];
    final data = await widget.api.call("documents/${doc['id']}");
    if (!mounted) return;
    if (session != widget.api.sessionId) throw SessionExpired();
    final name = key == 'identity' ? 'identite.pdf' : 'diplome.pdf';
    if (widget.savePdf != null) {
      await widget.savePdf!(name, data['data']);
    } else {
      await FilePicker.platform.saveFile(
        fileName: name,
        bytes: base64Decode(data['data']),
      );
    }
    if (mounted) downloaded.add(key);
  });

  Future<void> decision(bool approve) async {
    if (busy || expired || !(form.currentState?.validate() ?? false)) return;
    if (approve && (approved || checked.length != 3)) return;
    FocusScope.of(context).unfocus();
    final verb = approve
        ? 'Valider'
        : approved
        ? 'Révoquer'
        : 'Refuser';
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text('$verb le dossier de ${widget.item["name"]} ?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            txt(
              approve
                  ? 'Le profil pourra apparaître dans les recherches.'
                  : 'Le profil ne sera plus proposé pour de nouveaux cours.',
            ),
            space,
            bold('Motif transmis'),
            gap,
            txt(reason.text.trim()),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Revenir'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirmer'),
          ),
        ],
      ),
    );
    if (!mounted || confirm != true) return;
    await run(() async {
      await widget.api.call(
        "admin/applications/${widget.item['id']}/decision",
        {
          'version': widget.item['version'],
          'approve': approve,
          'reason': reason.text.trim(),
          if (approve)
            'checks': {
              for (final key in names.keys) key: documents[names[key]]['id'],
              'profile': true,
            },
        },
      );
      if (mounted) Navigator.pop(context, 'saved');
    });
  }

  Widget check(String key, String label) => CheckboxListTile(
    contentPadding: EdgeInsets.zero,
    controlAffinity: ListTileControlAffinity.leading,
    title: txt(label),
    value: checked.contains(key),
    onChanged: busy || (!downloaded.contains(key) && key != 'profile')
        ? null
        : (value) => setState(() {
            if (value == true) {
              checked.add(key);
            } else {
              checked.remove(key);
            }
          }),
  );

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bold(item['name'], 20),
        txt(
          "Version ${item['version']} · ${item['language'] ?? ''}",
          14,
          muted,
        ),
        gap,
        txt(item['bio'] ?? ''),
        if (!approved)
          check('profile', 'J’ai vérifié la présentation et les langues.'),
        const Divider(height: 24),
        bold('Justificatifs privés'),
        gap,
        txt(
          'Démo · Utilisez uniquement des PDF fictifs de confiance. Vérifiez chaque fichier avant de cocher le contrôle. Supprimez les copies locales après examen.',
          14,
          muted,
        ),
        for (final key in names.keys) ...[
          space,
          if (documents[names[key]] == null)
            txt('${names[key]} · Pièce manquante', 15, const Color(0xffa12a34))
          else ...[
            if (documents[names[key]]['created'] != null)
              txt(
                'Dépôt du ${dateStr(documents[names[key]]['created'])}',
                14,
                muted,
              ),
            gap,
            button(
              'Télécharger · ${names[key]}',
              busy ? null : () => download(key),
              secondary: true,
            ),
            if (!approved)
              check(
                key,
                key == 'identity' ? 'Identité vérifiée' : 'Diplôme vérifié',
              ),
          ],
        ],
        space,
        Form(
          key: form,
          child: TextFormField(
            controller: reason,
            readOnly: busy,
            minLines: 2,
            maxLines: 5,
            maxLength: 400,
            decoration: const InputDecoration(
              labelText: 'Motif de la décision',
              helperText:
                  'Visible par le répétiteur. Évitez les données personnelles.',
              helperMaxLines: 5,
            ),
            validator: (s) => s == null || s.trim().isEmpty
                ? 'Un motif est obligatoire.'
                : null,
          ),
        ),
        if (busy) const LinearProgressIndicator(),
        if (error != null) ...[
          Semantics(
            liveRegion: true,
            child: txt(error!, 14, const Color(0xffa12a34)),
          ),
          button(
            'Actualiser le dossier',
            () => Navigator.pop(context, 'refresh'),
            secondary: true,
          ),
          gap,
        ],
        if (!approved) ...[
          if (checked.length < 3)
            txt('Validation disponible après les trois contrôles.', 14, muted),
          gap,
          button(
            'Valider le dossier',
            busy || checked.length != 3 ? null : () => decision(true),
          ),
          gap,
        ],
        button(
          approved ? 'Révoquer la validation' : 'Refuser le dossier',
          busy ? null : () => decision(false),
          secondary: true,
        ),
      ],
    );
  }
}
