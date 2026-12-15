import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../network.dart';

const _types = [
  'Cours',
  'Exercice',
  'Fiche',
  'Questionnaire',
  'QCM',
  'Interrogation',
  'Devoir surveillé',
  'Corrigé',
];

Future<void> _download(String contents) async {
  await FilePicker.platform.saveFile(
    fileName: 'minprof-support.txt',
    bytes: utf8.encode(contents),
  );
}

// Seuls les champs de l'énoncé sont autorisés dans le fichier local.
String _statement(Data row) {
  final result = StringBuffer()
    ..writeln(row['title'])
    ..writeln("${row['kind']} · ${row['subject']} · ${row['grade']}")
    ..writeln()
    ..writeln(row['body']);
  int index = 0;
  for (final question in row['questions']) {
    result
      ..writeln()
      ..writeln("${++index}. ${question['prompt']}");
    for (final choice in question['choices']) {
      result.writeln("• $choice");
    }
  }
  return result.toString();
}

class LibraryDesk extends StatefulWidget {
  const LibraryDesk({super.key, required this.api, this.download = _download});
  final Future<void> Function(String) download;
  final Api api;
  @override
  State<LibraryDesk> createState() => _LibraryState();
}

class _LibraryState extends State<LibraryDesk> {
  bool busy = false, editing = false, more = false;
  String? error, filter;
  int page = 1;
  List<Data> items = [];
  Data? document;
  final scroll = ScrollController();
  late final String session;

  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
    fetch();
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void top() {
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Future<void> request(Future<void> Function() work) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await work();
    } on SessionExpired {
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      error = e is String ? e : 'Connexion interrompue. Réessayez.';
    } finally {
      if (mounted) {
        setState(() => busy = false);
        top();
      }
    }
  }

  Future<void> fetch({int number = 1, String? type, bool change = false}) =>
      request(() async {
        final selected = change ? type : filter;
        final query = Uri(
          queryParameters: {
            'page': '$number',
            if (selected != null) 'kind': selected,
          },
        ).query;
        final row = await widget.api.call('me/library?$query');
        items = List<Data>.from(row['items']);
        more = row['more'] == true;
        filter = selected;
        page = number;
        document = null;
        editing = false;
      });

  void read(Data summary, {bool answers = false, bool edit = false}) =>
      request(() async {
        final Data row = await widget.api.call(
          "me/library/${summary['id']}${answers || edit ? '?answers=1' : ''}",
        );
        if (edit) {
          final questions = row['questions'] as List;
          for (int i = 0; i < questions.length; i++)
            questions[i]['answer'] = row['answers'][i];
        }
        editing = edit;
        document = row;
      });
  Data question() => {
    'prompt': '',
    'choices': <String>['', ''],
    'answer': null,
  };
  void create() {
    top();
    setState(() {
      error = null;
      editing = true;
      document = {
        'kind': filter ?? _types.first,
        'title': '',
        'grade': '',
        'subject': '',
        'body': '',
        'correction': '',
        'questions': [if (filter == 'QCM') question()],
      };
    });
  }

  void save(Data row) {
    final questions = row['questions'] as List;
    final payload = <String, dynamic>{
      for (final field in [
        'title',
        'kind',
        'grade',
        'subject',
        'body',
        'correction',
        'version',
      ])
        if (row.containsKey(field)) field: row[field],
      'questions': row['kind'] == 'QCM' ? questions : [],
    };
    request(() async {
      final id = row['id'];
      final Data saved = await widget.api.call(
        id == null ? 'me/library' : 'me/library/$id',
        payload,
        id == null ? 'POST' : 'PUT',
      );
      editing = false;
      document = {
        ...saved,
        'body': row['body'],
        'questions': [
          for (final q in payload['questions'])
            {'prompt': q['prompt'], 'choices': q['choices']},
        ],
      };
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Document privé enregistré')),
        );
    });
  }

  Widget heading(String text) =>
      Text(text, style: Theme.of(context).textTheme.titleLarge);
  Widget field(
    String label,
    String value,
    int limit,
    ValueChanged<String> update, {
    int lines = 1,
  }) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: TextFormField(
      initialValue: value,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        alignLabelWithHint: true,
      ),
      minLines: lines,
      maxLines: lines > 1 ? null : 1,
      maxLength: limit,
      onChanged: update,
    ),
  );
  List<Widget> catalog() => [
    heading('Ma bibliothèque'),
    const Text(
      'Cet espace est privé. Aucun document ni corrigé n’est transmis aux familles.',
    ),
    const SizedBox(height: 14),
    FilledButton.icon(
      onPressed: create,
      icon: const Icon(Icons.add),
      label: const Text('Créer un document'),
    ),
    const SizedBox(height: 12),
    Wrap(
      spacing: 6,
      children: [
        for (final type in [null, ..._types])
          ChoiceChip(
            label: Text(type ?? 'Tout'),
            selected: filter == type,
            onSelected: (_) => fetch(change: true, type: type),
          ),
      ],
    ),
    if (!busy && items.isEmpty && error == null)
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 32),
        child: Text('Aucun document dans cette sélection.'),
      ),
    for (final row in items)
      Card(
        child: ListTile(
          title: Text(row['title']),
          subtitle: Text(
            "${row['kind']} · ${row['subject']} · ${row['grade']}",
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => read(row),
        ),
      ),
    Wrap(
      alignment: WrapAlignment.spaceBetween,
      children: [
        if (page > 1)
          TextButton(
            onPressed: () => fetch(number: page - 1),
            child: const Text('Précédent'),
          ),
        if (more)
          TextButton(
            onPressed: () => fetch(number: page + 1),
            child: const Text('Suivant'),
          ),
        IconButton(
          onPressed: () => fetch(number: page),
          tooltip: 'Actualiser',
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
  ];
  Future<void> export(Data row) async {
    if (busy) return;
    final consent = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Copie hors connexion'),
        content: const Text(
          'L’énoncé sera enregistré en texte lisible sur cet appareil, sans le corrigé. Toute personne ayant accès au fichier pourra le lire après déconnexion. Utilisez un appareil personnel et supprimez la copie après usage. Vérifiez que le texte ne contient aucun nom d’élève, aucune coordonnée ni information privée.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('J’ai vérifié le texte'),
          ),
        ],
      ),
    );
    if (!mounted || consent != true) return;
    await request(() async {
      if (session != widget.api.sessionId) throw SessionExpired();
      final Data fresh = await widget.api.call(
        "me/library/${row['id']}?offline=1",
      );
      if (!mounted) return;
      if (session != widget.api.sessionId) throw SessionExpired();
      if (fresh['id'] != row['id'] ||
          fresh['version'] != row['version'] ||
          fresh['kind'] == 'Corrigé' ||
          _statement(fresh) != _statement(row)) {
        throw 'Le support a changé. Rouvrez-le et vérifiez son contenu.';
      }
      await widget.download(_statement(fresh));
    });
  }

  List<Widget> view(Data row) {
    final questions = row['questions'] as List;
    final reveal = row.containsKey('answers');
    return [
      heading(row['title']),
      Text(
        "${row['kind']} · ${row['subject']} · ${row['grade']} · v${row['version']}",
      ),
      const Divider(height: 32),
      SelectableText(row['body']),
      for (int i = 0; i < questions.length; i++) ...[
        const SizedBox(height: 16),
        Text(
          "${i + 1}. ${questions[i]['prompt']}",
          style: Theme.of(context).textTheme.titleMedium,
        ),
        for (int j = 0; j < questions[i]['choices'].length; j++)
          Text(
            "${reveal && row['answers'][i] == j ? '✓ ' : '• '}${questions[i]['choices'][j]}",
          ),
      ],
      if (reveal) ...[
        const Divider(height: 32),
        heading('Corrigé privé'),
        SelectableText(
          row['correction'] == ''
              ? 'Aucune explication ajoutée.'
              : row['correction'],
        ),
      ],
      const SizedBox(height: 16),
      OutlinedButton.icon(
        onPressed: () {
          if (!reveal) {
            read(row, answers: true);
            return;
          }
          setState(() {
            row.remove('answers');
            row.remove('correction');
          });
        },
        icon: Icon(reveal ? Icons.visibility_off : Icons.visibility),
        label: Text(reveal ? 'Masquer le corrigé' : 'Voir le corrigé privé'),
      ),
      if (row['kind'] != 'Corrigé')
        OutlinedButton.icon(
          onPressed: () => export(row),
          icon: const Icon(Icons.download_outlined),
          label: const Text('Enregistrer hors connexion'),
        ),
      FilledButton(
        onPressed: () => read(row, edit: true),
        child: const Text('Modifier'),
      ),
    ];
  }

  Widget questionEditor(List questions, int index) {
    final q = questions[index];
    final choices = q['choices'] as List;
    return Card(
      key: ObjectKey(q),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Question ${index + 1}'),
            field(
              'Question',
              q['prompt'],
              500,
              (v) => q['prompt'] = v,
              lines: 2,
            ),
            const Text('Cochez la bonne réponse.'),
            for (int n = 0; n < choices.length; n++)
              Row(
                children: [
                  Checkbox(
                    value: q['answer'] == n,
                    onChanged: (_) => setState(() => q['answer'] = n),
                    semanticLabel: 'Bonne réponse ${n + 1}',
                  ),
                  Expanded(
                    child: field(
                      'Choix ${n + 1}',
                      choices[n],
                      200,
                      (v) => choices[n] = v,
                    ),
                  ),
                ],
              ),
            Wrap(
              children: [
                if (choices.length < 6)
                  TextButton(
                    onPressed: () => setState(() => choices.add('')),
                    child: const Text('Ajouter un choix'),
                  ),
                if (choices.length > 2)
                  TextButton(
                    onPressed: () => setState(() {
                      choices.removeLast();
                      if (q['answer'] == choices.length) q['answer'] = null;
                    }),
                    child: const Text('Retirer le dernier choix'),
                  ),
                if (questions.length > 1)
                  TextButton(
                    onPressed: () => setState(() => questions.removeAt(index)),
                    child: const Text('Retirer la question'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> editor(Data row) {
    final questions = row['questions'] as List;
    return [
      heading(row['id'] == null ? 'Nouveau document' : 'Modifier le document'),
      const SizedBox(height: 16),
      DropdownButtonFormField<String>(
        initialValue: row['kind'],
        decoration: const InputDecoration(labelText: 'Format'),
        items: [
          for (final type in _types)
            DropdownMenuItem(value: type, child: Text(type)),
        ],
        onChanged: questions.isNotEmpty
            ? null
            : (v) => setState(() {
                row['kind'] = v;
                if (v == 'QCM') questions.add(question());
              }),
      ),
      for (final e in {
        'title': 'Titre',
        'subject': 'Matière',
        'grade': 'Niveau',
      }.entries)
        field(
          e.value,
          row[e.key],
          {'title': 100, 'subject': 64, 'grade': 40}[e.key]!,
          (v) => row[e.key] = v,
        ),
      field(
        'Contenu ou consigne',
        row['body'],
        12000,
        (v) => row['body'] = v,
        lines: 4,
      ),
      if (row['kind'] == 'QCM') ...[
        for (int i = 0; i < questions.length; i++) questionEditor(questions, i),
        if (questions.length < 20)
          OutlinedButton(
            onPressed: () => setState(() => questions.add(question())),
            child: const Text('Ajouter une question'),
          ),
      ],
      field(
        'Corrigé privé (facultatif)',
        row['correction'],
        8000,
        (v) => row['correction'] = v,
        lines: 3,
      ),
      FilledButton(
        onPressed: () => save(row),
        child: const Text('Enregistrer'),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: AbsorbPointer(
          absorbing: busy,
          child: ListView(
            controller: scroll,
            padding: const EdgeInsets.all(16),
            children: [
              if (busy) const LinearProgressIndicator(),
              if (error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              if (document == null)
                ...catalog()
              else ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => fetch(number: page),
                    icon: const Icon(Icons.arrow_back),
                    label: Text(editing ? 'Annuler' : 'Bibliothèque'),
                  ),
                ),
                if (editing) ...editor(document!) else ...view(document!),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}
