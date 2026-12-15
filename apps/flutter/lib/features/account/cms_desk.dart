import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';
import 'contact.dart';
import 'public_tutor.dart';
import 'package:flutter/services.dart';
export 'contact.dart' show ContactForm;

const _kinds = {
  'home': 'À la une',
  'page': 'Pages',
  'article': 'Articles',
  'faq': 'FAQ',
  'testimonial': 'Témoignages',
  'cgu': 'Conditions d’utilisation',
  'privacy': 'Confidentialité',
};

class CmsDesk extends StatefulWidget {
  const CmsDesk({
    super.key,
    required this.api,
    this.reader = false,
    this.public = false,
    this.category,
    this.slug,
  });
  final Api api;
  final bool reader, public;
  final String? category, slug;
  @override
  State<CmsDesk> createState() => _CmsDeskState();
}

class _CmsDeskState extends State<CmsDesk> {
  bool get editor => !widget.public && !widget.reader;
  String get base => widget.public
      ? 'public/cms'
      : editor
      ? 'admin/cms'
      : 'cms';
  late String? category = widget.category;
  final query = TextEditingController();
  final scroll = ScrollController();
  String? history, error;
  bool waiting = false, more = false;
  String updated = '';
  int page = 1;
  List<Data> items = [];
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    query.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> load({int index = 1}) async {
    if (waiting) return;
    setState(() {
      waiting = true;
      error = null;
      items = [];
      more = false;
      updated = '';
    });
    final url = Uri(
      path: history == null ? base : '$base/$history',
      queryParameters: {
        'page': '$index',
        if (widget.slug != null) 'slug': widget.slug!,
        if (history == null && category != null) 'kind': category!,
        if (history == null && query.text.trim().isNotEmpty)
          'q': query.text.trim(),
      },
    ).toString();
    try {
      final Data data = await widget.api.call(url);
      if (!mounted) return;
      items = (data['items'] as List).cast<Data>();
      page = data['page'];
      more = data['more'];
      updated = dateStr(data['updated']);
      if (scroll.hasClients) scroll.jumpTo(0);
    } catch (e) {
      error = '$e';
    } finally {
      if (mounted) setState(() => waiting = false);
    }
  }

  Future<void> edit([Data? original]) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _Editor(api: widget.api, original: original, category: category),
    );
    if (!mounted || result != true) return;
    if (original == null) {
      category = null;
      query.clear();
    }
    await load();
  }

  Future<void> publish(Data row, {bool withdraw = false}) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          withdraw
              ? 'Retirer de la publication ?'
              : 'Publier la version ${row['number']} ?',
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              txt(
                withdraw
                    ? 'La page ne sera plus visible. Les versions seront conservées.'
                    : 'Le contenu sera visible par tous. Vérifiez les droits de publication et l’absence de données personnelles.',
                14,
                muted,
              ),
              space,
              bold(row['title']),
              gap,
              Text(row['description']),
              gap,
              Text(row['body']),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(withdraw ? 'Retirer' : 'Publier'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted || waiting) return;
    setState(() => waiting = true);
    try {
      await widget.api.call('admin/cms/${row['id']}', {
        'action': withdraw ? 'withdraw' : 'publish',
        'version': row['version'],
        if (!withdraw) 'number': row['number'],
      });
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => waiting = false);
    }
    if (mounted) await load(index: page);
  }

  Widget card(Data item) {
    final live = item['published'] == item['number'];
    final url =
        widget.public && item['kind'] == 'article' && item['slug'] is String
        ? publicWebLink(widget.api, '/article', {'slug': item['slug']})
        : '';
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              badge(_kinds[item['kind']] ?? 'Contenu'),
              if (editor)
                badge(
                  live
                      ? 'Publié · v${item['number']}'
                      : 'Version ${item['number']}',
                  bg: live ? mint : paper,
                ),
            ],
          ),
          ExpansionTile(
            initiallyExpanded: widget.slug != null,
            tilePadding: EdgeInsets.zero,
            title: bold(item['title'], 18),
            subtitle: item['description'] == ''
                ? null
                : txt(item['description'], 14, muted),
            expandedAlignment: Alignment.centerLeft,
            childrenPadding: const EdgeInsets.only(bottom: 16),
            children: [
              SelectableText(
                item['body'],
                style: const TextStyle(fontSize: 16, height: 1.5),
              ),
            ],
          ),
          if (url.isNotEmpty)
            TextButton.icon(
              icon: const Icon(Icons.link),
              label: const Text('Copier le lien de l’article'),
              onPressed: () async {
                try {
                  await Clipboard.setData(ClipboardData(text: url));
                  if (mounted)
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Lien copié.')),
                    );
                } catch (_) {
                  if (mounted)
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(SnackBar(content: SelectableText(url)));
                }
              },
            ),
          if (editor) ...[
            txt(
              "${item['slug']} · ${item['published'] == null ? 'Hors ligne' : 'En ligne · v${item['published']}'}",
              13,
              muted,
            ),
            Wrap(
              spacing: 8,
              children: [
                if (history == null) ...[
                  TextButton(
                    onPressed: waiting ? null : () => edit(item),
                    child: const Text('Modifier'),
                  ),
                  TextButton(
                    onPressed: waiting
                        ? null
                        : () {
                            history = item['id'];
                            load();
                          },
                    child: const Text('Versions'),
                  ),
                ],
                if (!live)
                  TextButton(
                    onPressed: waiting ? null : () => publish(item),
                    child: const Text('Prévisualiser et publier'),
                  ),
                if (item['published'] != null && (history == null || live))
                  TextButton(
                    onPressed: waiting
                        ? null
                        : () => publish(item, withdraw: true),
                    child: const Text('Retirer'),
                  ),
              ],
            ),
          ] else if (item['published_at'] != null)
            txt('Publié le ${dateStr(item['published_at'])}', 13, muted),
        ],
      ),
      padding: 16,
    );
  }

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 880),
      child: ListView(
        controller: scroll,
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(
                child: bold(
                  history != null
                      ? 'Versions'
                      : editor
                      ? 'Publications'
                      : 'Ressources',
                  24,
                ),
              ),
              IconButton(
                tooltip: 'Actualiser',
                onPressed: waiting ? null : () => load(index: page),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          if (updated.isNotEmpty) txt('Mis à jour le $updated', 13, muted),
          space,
          if (history != null)
            button(
              'Retour aux publications',
              waiting
                  ? null
                  : () {
                      history = null;
                      load();
                    },
              secondary: true,
            )
          else if (widget.slug == null) ...[
            if (editor) ...[
              button(
                'Nouveau brouillon',
                waiting ? null : () => edit(),
                icon: Icons.add,
              ),
              TextButton.icon(
                icon: const Icon(Icons.inbox_outlined),
                label: const Text("Demandes de contact"),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ContactInbox(api: widget.api),
                  ),
                ),
              ),
              space,
            ],
            TextField(
              controller: query,
              enabled: !waiting,
              maxLength: 80,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => load(),
              decoration: InputDecoration(
                labelText: 'Rechercher un titre ou un résumé',
                suffixIcon: IconButton(
                  tooltip: 'Rechercher',
                  onPressed: waiting ? null : () => load(),
                  icon: const Icon(Icons.search),
                ),
              ),
            ),
            Wrap(
              spacing: 6,
              children: [
                for (final option in <String?, String>{
                  null: 'Tout',
                  ..._kinds,
                }.entries)
                  ChoiceChip(
                    label: Text(option.value),
                    selected: category == option.key,
                    onSelected: waiting
                        ? null
                        : (_) {
                            category = option.key;
                            load();
                          },
                  ),
              ],
            ),
          ],
          space,
          if (waiting)
            const LinearProgressIndicator()
          else if (error != null) ...[
            txt(error!),
            gap,
            button('Réessayer', () => load(index: page)),
          ] else if (items.isEmpty)
            txt(
              widget.slug == null
                  ? 'Aucun contenu pour cette sélection.'
                  : 'Cet article est indisponible.',
            )
          else
            for (final item in items) ...[card(item), space],
          if (!waiting && error == null && (page > 1 || more))
            Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (page > 1)
                  TextButton(
                    onPressed: () => load(index: page - 1),
                    child: const Text('Précédent'),
                  ),
                txt('Page $page'),
                if (more)
                  TextButton(
                    onPressed: () => load(index: page + 1),
                    child: const Text('Suivant'),
                  ),
              ],
            ),
        ],
      ),
    ),
  );
}

class _Editor extends StatefulWidget {
  const _Editor({required this.api, this.original, this.category});
  final Api api;
  final Data? original;
  final String? category;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  bool busy = false, preview = false;
  String? error;
  late String kind = widget.original?['kind'] ?? widget.category ?? 'page';
  late final fields = <String, String>{
    for (final key in ['title', 'slug', 'description', 'body'])
      key: widget.original?[key] ?? '',
  };
  Future<void> save() async {
    if (busy) return;
    if (fields['title']!.trim().isEmpty || fields['body']!.trim().isEmpty) {
      setState(() => error = 'Saisissez un titre et un texte.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    final original = widget.original;
    try {
      await widget.api.call(
        original == null ? 'admin/cms' : "admin/cms/${original['id']}",
        {
          'title': fields['title'],
          'description': fields['description'],
          'body': fields['body'],
          if (original == null) ...{
            'kind': kind,
            'slug': fields['slug'],
          } else ...{
            'action': 'save',
            'version': original['version'],
          },
        },
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted)
        setState(() {
          busy = false;
          error = '$e';
        });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      scrollable: true,
      title: Text(preview ? 'Aperçu' : 'Brouillon'),
      content: SizedBox(
        width: 540,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (preview) ...[
              bold(fields['title']!, 20),
              gap,
              txt(fields['description']!, 14, muted),
              space,
              Text(fields['body']!),
            ] else ...[
              if (widget.original == null) ...[
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: kind,
                  items: [
                    for (final k in _kinds.entries)
                      DropdownMenuItem(value: k.key, child: Text(k.value)),
                  ],
                  onChanged: busy ? null : (v) => setState(() => kind = v!),
                ),
                space,
              ],
              for (final (key, label, max) in [
                ('title', 'Titre ou question', 140),
                if (widget.original == null)
                  ('slug', 'Identifiant facultatif', 90),
                ('description', 'Résumé facultatif', 180),
                ('body', 'Texte ou réponse', 12000),
              ])
                TextFormField(
                  key: ValueKey(key),
                  initialValue: fields[key],
                  enabled: !busy,
                  maxLength: max,
                  minLines: key == 'body' ? 5 : 1,
                  maxLines: key == 'body' ? null : 1,
                  decoration: InputDecoration(labelText: label),
                  onChanged: (v) => fields[key] = v,
                ),
            ],
            if (error != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (busy) const LinearProgressIndicator(),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        TextButton(
          onPressed: busy ? null : () => setState(() => preview = !preview),
          child: Text(preview ? 'Modifier' : 'Aperçu'),
        ),
        FilledButton(
          onPressed: busy ? null : save,
          child: const Text('Enregistrer le brouillon'),
        ),
      ],
    ),
  );
}
