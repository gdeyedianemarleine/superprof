import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../network.dart';
import '../../ui.dart';

class FneDesk extends StatefulWidget {
  const FneDesk({
    super.key,
    required this.api,
    required this.admin,
    required this.month,
    required this.document,
    required this.session,
  });
  final Api api;
  final bool admin;
  final String month, session;
  final Data document;
  @override
  State<FneDesk> createState() => _FneState();
}

class _FneState extends State<FneDesk> {
  final form = GlobalKey<FormState>();
  final link = TextEditingController();
  final reference = TextEditingController();
  Data? record;
  String? error;
  bool busy = false, checked = false;
  String get path => widget.admin ? 'admin/fne' : 'me/fne';
  bool get credit => widget.document['kind'] == 'credit';

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    link.dispose();
    reference.dispose();
    super.dispose();
  }

  void checkSession() {
    if (widget.session != widget.api.sessionId) throw SessionExpired();
  }

  Future<void> load({bool submit = false}) async {
    if (busy || (submit && !widget.admin)) return;
    setState(() {
      busy = true;
      error = null;
      record = null;
    });
    final criteria = {
      'number': widget.document['number'] as String,
      'month': widget.month,
    };
    try {
      checkSession();
      final Data result = submit
          ? await widget.api.call(path, {
              ...criteria,
              'amount': widget.document['amount'],
              'reference': reference.text.trim(),
              'url': link.text.trim(),
              'checked': true,
            })
          : await widget.api.call(
              Uri(path: path, queryParameters: criteria).toString(),
            );
      if (!mounted) return;
      checkSession();
      if ([
            'number',
            'amount',
            'kind',
            'source',
            'original',
          ].any((field) => result[field] != widget.document[field]) ||
          result['linked'] is! bool ||
          (result['linked'] &&
              (officialFneLink(result['url']) == null ||
                  (result['reference'] as String).isEmpty)))
        throw const FormatException();
      record = result;
      checked = false;
      if (result['linked']) {
        reference.clear();
        link.clear();
      }
    } on SessionExpired {
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (!mounted) return;
      if (widget.session != widget.api.sessionId) {
        Navigator.pop(context, true);
      } else {
        error = submit
            ? 'Rattachement non confirmé. Actualisez le dossier pour vérifier son état avant de réessayer.'
            : 'Dossier indisponible. Vérifiez votre accès et actualisez.';
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> attach() async {
    if (!widget.admin || !checked || busy || !form.currentState!.validate())
      return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Confirmer le rattachement ?'),
        content: Text(
          "La référence ${reference.text.trim()} sera associée définitivement au justificatif ${widget.document['number']} pour ${money(widget.document['amount'])} CFA. Le parent pourra consulter le lien officiel.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirmer'),
          ),
        ],
      ),
    );
    if (!mounted || yes != true) return;
    await load(submit: true);
  }

  Future<void> open(String value) async {
    final uri = officialFneLink(value);
    if (widget.session != widget.api.sessionId) {
      Navigator.pop(context, true);
      return;
    }
    if (uri == null) return;
    try {
      if (await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
        webOnlyWindowName: '_blank',
      ))
        return;
    } catch (_) {}
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Ouverture impossible. Vérifiez le navigateur.'),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final data = record;
    return Scaffold(
      appBar: AppBar(
        title: Text(credit ? 'Avoir normalisé' : 'Facture normalisée'),
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                panel(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      txt('Justificatif MINPROF', 14, muted),
                      gap,
                      SelectableText(widget.document['number']),
                      gap,
                      bold(
                        "${money(widget.document['amount'])} CFA",
                        22,
                        green,
                      ),
                      if (credit) ...[
                        space,
                        txt('Reçu d’origine', 14, muted),
                        SelectableText(widget.document['original']),
                      ],
                    ],
                  ),
                  color: mint,
                ),
                space,
                if (busy) const LinearProgressIndicator(),
                if (error != null) txt(error!),
                if (data != null) ...[
                  if (credit && data['originalReference'] != '') ...[
                    txt('Facture normalisée d’origine', 14, muted),
                    SelectableText(data['originalReference']),
                    space,
                  ],
                  if (data['linked']) ...[
                    bold('Pièce rattachée', 19),
                    gap,
                    SelectableText(data['reference']),
                    gap,
                    txt(
                      'Consultez la pièce auprès de la Direction générale des Impôts de Côte d’Ivoire pour vérifier son authenticité.',
                      14,
                      muted,
                    ),
                    space,
                    FilledButton.icon(
                      onPressed: () => open(data['url']),
                      icon: const Icon(Icons.open_in_new),
                      label: const Text('Consulter sur le site de la DGI'),
                    ),
                  ] else if (!widget.admin) ...[
                    bold('Pièce en attente', 19),
                    gap,
                    txt(
                      'Aucune pièce normalisée n’est encore associée à ce justificatif. Contactez l’assistance avec la référence MINPROF si nécessaire.',
                    ),
                  ] else if (credit && data['originalReference'] == '') ...[
                    txt(
                      'Rattachez d’abord la facture normalisée au reçu d’origine.',
                    ),
                  ] else ...[
                    bold('Rattacher une pièce existante', 19),
                    gap,
                    txt(
                      'Saisissez les informations de la pièce certifiée par la DGI. Cette opération ne crée aucune facture.',
                      14,
                      muted,
                    ),
                    space,
                    editor(),
                  ],
                ],
                if (!busy) ...[
                  space,
                  TextButton.icon(
                    onPressed: () => load(),
                    icon: const Icon(Icons.refresh),
                    label: const Text('Actualiser le dossier'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  void changed(String _) {
    if (checked) setState(() => checked = false);
  }

  Widget editor() => Form(
    key: form,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          controller: reference,
          autocorrect: false,
          enableSuggestions: false,
          onChanged: changed,
          maxLength: 100,
          decoration: const InputDecoration(labelText: 'Référence DGI'),
          validator: (v) =>
              RegExp(r'^[A-Za-z0-9][A-Za-z0-9._/-]{3,99}$').hasMatch(v!.trim())
              ? null
              : 'Référence invalide (4 à 100 caractères).',
        ),
        gap,
        TextFormField(
          controller: link,
          autocorrect: false,
          enableSuggestions: false,
          onChanged: changed,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            labelText: 'Lien du QR fiscal',
            helperText: 'Domaine officiel fne.dgi.gouv.ci',
            helperMaxLines: 2,
            errorMaxLines: 3,
          ),
          validator: (v) => officialFneLink(v!.trim()) != null
              ? null
              : 'Saisissez le lien HTTPS officiel de la pièce.',
        ),
        gap,
        OutlinedButton.icon(
          onPressed: () {
            if (form.currentState!.validate()) open(link.text.trim());
          },
          icon: const Icon(Icons.open_in_new),
          label: const Text('Vérifier sur le site de la DGI'),
        ),
        gap,
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: checked,
          onChanged: (v) => setState(() => checked = v == true),
          title: Text(
            'J’ai vérifié sur le portail DGI le vendeur, le client, le type de pièce, la référence et le montant${credit ? ' ainsi que la facture d’origine' : ''}.',
          ),
        ),
        gap,
        FilledButton(
          onPressed: checked ? attach : null,
          child: const Text('Rattacher la pièce'),
        ),
      ],
    ),
  );
}

Uri? officialFneLink(String value) {
  final direct = RegExp(
    r'^https://(?:www\.)?fne\.dgi\.gouv\.ci(/[^/?#][!-~]*)$',
  ).firstMatch(value);
  if (direct == null ||
      value.length > 2056 ||
      value.contains(RegExp(r'[^!-~]|[\\#]')))
    return null;
  try {
    final decoded = Uri.decodeComponent(direct.group(1)!);
    if (RegExp(
      r'[\\%:\x00-\x1f\x7f]|//|(?:^|/)\.{1,2}(?:/|\?|$)',
    ).hasMatch(decoded))
      return null;
    final uri = Uri.parse(value);
    final keys = uri.queryParametersAll.keys
        .map((k) => k.toLowerCase())
        .toSet();
    if (keys.length > 12 ||
        keys.length != uri.queryParametersAll.length ||
        uri.queryParametersAll.values.any((v) => v.length != 1) ||
        keys.any(
          (k) => RegExp(
            'redirect|url|return|next|continue|callback|target|dest|forward',
          ).hasMatch(k),
        ))
      return null;
    return uri;
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
}
