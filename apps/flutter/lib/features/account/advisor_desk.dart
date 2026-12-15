import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

/// Saisie guidée sans champ libre envoyé au service. Les brouillons restent
/// éditables localement. Aucune action métier ne découle de la réponse.
class AdvisorDesk extends StatefulWidget {
  const AdvisorDesk({
    super.key,
    required this.api,
    this.initialTask,
    this.manage = false,
  });

  final Api api;
  final String? initialTask;
  final bool manage;

  @override
  State<AdvisorDesk> createState() => _AdvisorState();
}

class _AdvisorState extends State<AdvisorDesk> {
  static const roles = {
    'parent': 'Parents',
    'teacher': 'Répétiteurs',
    'admin': 'Administration',
  };
  final draft = TextEditingController();
  final answers = <String, String>{};
  late final String session;
  String get path => widget.manage ? 'admin/advisor' : 'me/advisor';
  String? error;
  Data? data, task;
  bool busy = false;
  bool editing = false;
  bool consent = false;

  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
    request();
  }

  @override
  void dispose() {
    draft.dispose();
    super.dispose();
  }

  void select(Data? selection) {
    task = selection;
    answers.clear();
    consent = false;
  }

  Future<void> request([Data? body]) async {
    if (busy || editing) return;
    final generating = !widget.manage && body != null;
    setState(() {
      busy = true;
      error = null;
      consent = false;
      if (!generating) data = null;
    });
    try {
      if (session != widget.api.sessionId) throw SessionExpired();
      final Data response = await widget.api.call(path, body);
      if (!mounted) return;
      if (session != widget.api.sessionId) throw SessionExpired();
      if (generating) {
        final text = response['draft'];
        if (text is! String || text.trim().isEmpty)
          throw 'Aucun brouillon reçu. Réessayez plus tard.';
        draft.text = text;
        editing = true;
      } else {
        if (!widget.manage) {
          final tasks = (response['tasks'] as List).cast<Data>();
          select(
            tasks.where((t) => t['key'] == widget.initialTask).firstOrNull ??
                tasks.firstOrNull,
          );
        }
        data = response;
      }
    } catch (e) {
      if (!mounted) return;
      if (e is SessionExpired || session != widget.api.sessionId) {
        data = null;
        Navigator.pop(context, true);
        return;
      }
      error = e is String ? e : 'Service indisponible. Réessayez plus tard.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<bool> confirm(
    String title,
    String message,
    String confirmLabel,
  ) async {
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            scrollable: true,
            title: Text(title),
            content: Text(message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Annuler'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(confirmLabel),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> toggle(Data row, bool enabled) async {
    final role = row['role'];
    final label = enabled ? 'Activer' : 'Désactiver';
    final ok = await confirm(
      '$label pour ce rôle ?',
      enabled
          ? 'Les utilisateurs de cet espace pourront demander des brouillons. Chaque demande peut entraîner des frais selon le fournisseur configuré.'
          : 'Les nouvelles demandes de cet espace seront bloquées.',
      label,
    );
    if (ok && mounted)
      await request({
        'role': role,
        'enabled': enabled,
        'version': row['version'],
      });
  }

  Widget admin(Data d) {
    final bool configured = d['configured'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        txt(
          "Utilisation sur ${d['days']} jours. Les jetons sont une mesure de volume. Consultez votre fournisseur pour les coûts exacts.",
          14,
          muted,
        ),
        if (!configured) ...[
          space,
          badge('Service à configurer', bg: warm, fg: ink),
        ],
        for (final Data row in d['roles']) ...[
          space,
          panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: bold(roles[row['role']] ?? row['role']),
                  value: row['enabled'],
                  onChanged: configured || row['enabled']
                      ? (value) => toggle(row, value)
                      : null,
                ),
                gap,
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    badge("Demandes · ${row['calls']}"),
                    badge(
                      "Échecs · ${row['failures']}",
                      bg: row['failures'] == 0 ? paper : warm,
                      fg: ink,
                    ),
                    badge("Jetons · ${row['tokens']}", bg: paper, fg: ink),
                  ],
                ),
              ],
            ),
            padding: 16,
          ),
        ],
      ],
    );
  }

  Widget form(Data d) {
    if (!d['configured'] || !d['enabled'] || task == null) {
      return panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.info_outline, color: muted),
            gap,
            bold(
              !d['configured']
                  ? 'Service à configurer'
                  : 'Assistant désactivé pour cet espace',
            ),
            gap,
            txt(
              'Les autres outils restent accessibles. Aucune information n’a été envoyée au service de génération.',
              14,
              muted,
            ),
          ],
        ),
      );
    }
    final fields = (d['fields'] as List).cast<Data>();
    final requiredKeys = (task!['fields'] as List).cast<String>();
    final ready = requiredKeys.every(answers.containsKey) && consent && !busy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        txt(
          'Choisissez un objectif et les informations utiles. Vous pourrez relire et modifier le texte avant de l’utiliser.',
          14,
          muted,
        ),
        space,
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final Data t in d['tasks'])
              ChoiceChip(
                label: Text(t['label'], softWrap: true),
                selected: t['key'] == task!['key'],
                onSelected: busy
                    ? null
                    : (on) {
                        if (on) setState(() => select(t));
                      },
              ),
          ],
        ),
        space,
        panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final key in requiredKeys) ...[
                field(fields.firstWhere((item) => item['key'] == key)),
                space,
              ],
              CheckboxListTile(
                value: consent,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: txt(
                  'J’accepte que ces choix soient envoyés à Ollama, hébergé par l’exploitant, pour cette demande.',
                  14,
                ),
                onChanged: busy
                    ? null
                    : (value) => setState(() => consent = value ?? false),
              ),
              gap,
              button(
                'Préparer un brouillon',
                ready
                    ? () => request({
                        'task': task!['key'],
                        'answers': Map<String, String>.of(answers),
                      })
                    : null,
                icon: Icons.auto_awesome_outlined,
              ),
            ],
          ),
          padding: 16,
        ),
      ],
    );
  }

  Widget field(Data item) {
    final String key = item['key'];
    return DropdownButtonFormField<String>(
      key: ValueKey("${task!['key']}-$key"),
      isExpanded: true,
      initialValue: answers[key],
      decoration: InputDecoration(
        labelText: item['label'],
        border: const OutlineInputBorder(),
      ),
      items: [
        for (final String choice in item['choices'])
          DropdownMenuItem(
            value: choice,
            child: Text(choice, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: busy
          ? null
          : (v) {
              if (v != null)
                setState(() {
                  consent = false;
                  answers[key] = v;
                });
            },
    );
  }

  Widget editor() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      badge('Brouillon à vérifier', icon: Icons.edit_outlined),
      gap,
      txt(
        'Le contenu généré peut comporter des erreurs. Vérifiez les informations. Les modifications restent sur cet écran et disparaissent à sa fermeture.',
        14,
        muted,
      ),
      space,
      TextField(
        controller: draft,
        minLines: 6,
        maxLines: 18,
        keyboardType: TextInputType.multiline,
        decoration: const InputDecoration(
          labelText: 'Votre texte',
          alignLabelWithHint: true,
          border: OutlineInputBorder(),
        ),
      ),
      space,
      button('Nouvelle demande', () async {
        final ok = await confirm(
          'Effacer le brouillon ?',
          'Les modifications locales seront perdues.',
          'Effacer',
        );
        if (ok && mounted)
          setState(() {
            draft.clear();
            editing = false;
            consent = false;
          });
      }, secondary: true),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final d = data;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          key: ValueKey(editing),
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(
                  child: bold(
                    widget.manage ? 'Accès aux assistants' : 'Assistant IA',
                    21,
                  ),
                ),
                if (!editing)
                  IconButton(
                    tooltip: 'Actualiser',
                    onPressed: busy ? null : () => request(),
                    icon: const Icon(Icons.refresh),
                  ),
              ],
            ),
            gap,
            if (busy) ...[const LinearProgressIndicator(), space],
            if (error != null) ...[
              txt(error!),
              if (data == null)
                TextButton(
                  onPressed: () => request(),
                  child: const Text('Réessayer'),
                ),
              space,
            ],
            if (d != null)
              if (widget.manage)
                admin(d)
              else if (editing)
                editor()
              else
                form(d),
          ],
        ),
      ),
    );
  }
}
