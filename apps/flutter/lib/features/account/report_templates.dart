import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

const _admin = 'admin/report-templates';
const _prompts = {
  'acquis': 'Acquis',
  'difficultés': 'Difficultés',
  'devoirs': 'Devoirs',
  'suite': 'Prochaine étape',
};

class TemplatePicker extends StatefulWidget {
  const TemplatePicker({super.key, required this.api, required this.onChanged});
  final Api api;
  final ValueChanged<Map<String, String>> onChanged;
  @override
  State<TemplatePicker> createState() => _Picker();
}

class _Picker extends State<TemplatePicker> {
  String? title;
  Map<String, String> prompts = {};

  Future<void> choose() async {
    final session = widget.api.sessionId;
    final value = await showDialog<Data>(
      context: context,
      builder: (_) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ReportTemplates(api: widget.api, picker: true),
        ),
      ),
    );
    if (!mounted || value == null || widget.api.sessionId != session) return;
    setState(() {
      title = value['title'];
      prompts = Map<String, String>.from(value['prompts']);
    });
    widget.onChanged(Map.of(prompts));
  }

  Future<void> customize() async {
    final result = await showDialog<Data>(
      context: context,
      builder: (_) => _Editor(
        api: widget.api,
        original: {'title': title, 'prompts': prompts},
        local: true,
      ),
    );
    if (!mounted || result == null) return;
    setState(() => prompts = Map<String, String>.from(result['prompts']));
    widget.onChanged(Map.of(prompts));
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        button(
          title == null ? 'Choisir un canevas' : 'Changer de canevas',
          choose,
          secondary: true,
        ),
        if (title != null) ...[
          gap,
          bold(title!, 15, green),
          txt(
            'Les consignes guident votre saisie. Seuls les constats que vous rédigez sont communiqués à la famille.',
            13,
            muted,
          ),
          Wrap(
            children: [
              TextButton(
                onPressed: customize,
                child: const Text('Personnaliser'),
              ),
              TextButton(
                onPressed: () {
                  setState(() {
                    title = null;
                    prompts = {};
                  });
                  widget.onChanged({});
                },
                child: const Text('Retirer'),
              ),
            ],
          ),
        ],
      ],
    ),
  );
}

class ReportTemplates extends StatefulWidget {
  const ReportTemplates({
    super.key,
    required this.api,
    this.picker = false,
    this.history,
  });
  final Api api;
  final bool picker;
  final String? history;
  @override
  State<ReportTemplates> createState() => _Templates();
}

class _Templates extends State<ReportTemplates> {
  int page = 1, pages = 1;
  bool loading = false;
  String? error;
  List<Data> rows = [];
  late final String session;
  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
    load();
  }

  Future<void> load() async {
    if (loading) return;
    setState(() {
      error = null;
      rows = [];
      loading = true;
    });
    try {
      if (session != widget.api.sessionId) throw SessionExpired();
      final base = widget.picker
          ? 'me/report-templates'
          : widget.history == null
          ? _admin
          : '$_admin/${widget.history}';
      final Data response = await widget.api.call('$base?page=$page');
      if (!mounted) return;
      if (session != widget.api.sessionId) throw SessionExpired();
      rows = (response['items'] as List).cast<Data>();
      page = response['page'];
      pages = response['pages'];
    } catch (e) {
      if (!mounted) return;
      if (e is SessionExpired || session != widget.api.sessionId) {
        if (widget.picker) {
          Navigator.of(context).pop();
        } else {
          Navigator.of(context).pop(true);
        }
        return;
      }
      error = e is String ? e : 'Chargement impossible.';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> edit([Data? row]) async {
    final result = await showDialog<Data>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _Editor(api: widget.api, original: row),
    );
    if (!mounted) return;
    if (result?['expired'] == true || session != widget.api.sessionId) {
      Navigator.of(context).pop(true);
      return;
    }
    if (result != null) await load();
  }

  Future<void> history(Data row) async {
    final expired = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Historique du modèle')),
          body: SafeArea(
            child: ReportTemplates(api: widget.api, history: row['id']),
          ),
        ),
      ),
    );
    if (mounted && expired == true) Navigator.of(context).pop(true);
  }

  Widget card(Data row) => panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bold(row['title'], 17),
        gap,
        txt(
          'Version ${row["version"]} · ${dateStr(row["created"])}',
          13,
          muted,
        ),
        if (!widget.picker)
          txt(row['published'] ? 'Publié' : 'Non publié', 14, green),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Consignes'),
          expandedAlignment: Alignment.centerLeft,
          children: [
            for (final entry in _prompts.entries)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: txt(
                    '${entry.value} · ${row["prompts"][entry.key]}',
                    14,
                  ),
                ),
              ),
          ],
        ),
        if (widget.picker)
          button('Utiliser ce canevas', () => Navigator.of(context).pop(row))
        else if (widget.history == null)
          Wrap(
            children: [
              TextButton(
                onPressed: () => edit(row),
                child: const Text('Modifier'),
              ),
              TextButton(
                onPressed: () => history(row),
                child: const Text('Historique'),
              ),
            ],
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 760),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(
                child: bold(
                  widget.picker
                      ? 'Canevas de bilan'
                      : widget.history == null
                      ? 'Modèles de bilan'
                      : 'Versions enregistrées',
                  20,
                ),
              ),
              if (widget.picker)
                IconButton(
                  tooltip: 'Fermer',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                )
              else
                IconButton(
                  tooltip: 'Actualiser',
                  onPressed: loading ? null : load,
                  icon: const Icon(Icons.refresh),
                ),
            ],
          ),
          if (widget.history == null) ...[
            gap,
            txt(
              widget.picker
                  ? 'Vos réponses déjà saisies sont conservées.'
                  : 'Rédigez des questions générales pour orienter le bilan, sans identité ni observation sur un élève.',
              14,
              muted,
            ),
            space,
            if (!widget.picker)
              button('Créer un modèle', loading ? null : () => edit()),
          ],
          space,
          if (loading)
            const LinearProgressIndicator()
          else if (error != null) ...[
            txt(error!),
            gap,
            button('Réessayer', load),
          ] else ...[
            if (rows.isEmpty)
              txt(
                widget.picker
                    ? 'Aucun canevas publié. Vous pouvez rédiger le bilan librement.'
                    : 'Aucun modèle disponible.',
              ),
            for (final row in rows) ...[card(row), space],
            if (pages > 1)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    tooltip: 'Précédent',
                    onPressed: page > 1
                        ? () {
                            page--;
                            load();
                          }
                        : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Flexible(child: txt('$page / $pages')),
                  IconButton(
                    tooltip: 'Suivant',
                    onPressed: page < pages
                        ? () {
                            page++;
                            load();
                          }
                        : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
          ],
        ],
      ),
    ),
  );
}

class _Editor extends StatefulWidget {
  const _Editor({
    required this.api,
    required this.original,
    this.local = false,
  });
  final Api api;
  final Data? original;
  final bool local;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  final key = GlobalKey<FormState>();
  final values = <String, String>{};
  late final String session;
  late bool published = widget.original?['published'] ?? false;
  bool saving = false;
  String? error;
  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
  }

  Future<void> save() async {
    if (saving || !key.currentState!.validate()) return;
    key.currentState!.save();
    final data = <String, dynamic>{
      'prompts': {for (final name in _prompts.keys) name: values[name]!},
    };
    if (widget.local) {
      Navigator.pop(context, data);
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      if (session != widget.api.sessionId) throw SessionExpired();
      final original = widget.original;
      final Data saved = await widget.api
          .call(original == null ? _admin : '$_admin/${original["id"]}', {
            ...data,
            'version': original?['version'] ?? 0,
            'title': values['title'],
            'published': published,
          });
      if (mounted) Navigator.pop(context, saved);
    } catch (e) {
      if (!mounted) return;
      if (e is SessionExpired) {
        Navigator.pop(context, <String, dynamic>{'expired': true});
        return;
      }
      setState(() {
        error = e is String ? e : 'Enregistrement impossible.';
        saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: AlertDialog(
      insetPadding: const EdgeInsets.all(12),
      scrollable: true,
      title: Text(widget.local ? 'Consignes pour ce bilan' : 'Modèle de bilan'),
      content: SizedBox(
        width: 520,
        child: Form(
          key: key,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.local)
                txt('Ces modifications restent dans ce formulaire.', 14, muted),
              for (final entry in {
                if (!widget.local) 'title': 'Titre',
                ..._prompts,
              }.entries)
                TextFormField(
                  key: ValueKey('prompt-${entry.key}'),
                  enabled: !saving,
                  initialValue: entry.key == 'title'
                      ? (widget.original?['title'])
                      : (widget.original?['prompts'][entry.key]),
                  maxLength: entry.key == 'title' ? 70 : 180,
                  maxLines: entry.key == 'title' ? 1 : 3,
                  decoration: InputDecoration(labelText: entry.value),
                  validator: (v) =>
                      (v ?? '').trim().isEmpty ? 'Champ requis' : null,
                  onSaved: (v) => values[entry.key] = v!.trim(),
                ),
              if (!widget.local)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Publier pour les répétiteurs'),
                  value: published,
                  onChanged: saving
                      ? null
                      : (v) => setState(() => published = v),
                ),
              if (error != null) txt(error!, 14),
              if (saving) const LinearProgressIndicator(),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: saving ? null : save,
          child: Text(widget.local ? 'Appliquer' : 'Enregistrer'),
        ),
      ],
    ),
  );
}
