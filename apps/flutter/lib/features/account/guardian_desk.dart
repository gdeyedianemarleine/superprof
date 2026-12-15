import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

class GuardianDesk extends StatefulWidget {
  const GuardianDesk({super.key, required this.api});
  final Api api;
  @override
  State<GuardianDesk> createState() => _GuardianState();
}

class _GuardianState extends State<GuardianDesk> {
  static const root = 'me/guardians';
  bool busy = false;
  Data? page;
  String? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> message(String title, List<Widget> children) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: children,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Fermer'),
          ),
        ],
      ),
    );
  }

  Future<void> load({String? path, Data? input}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (path != null) {
        final data = await widget.api.call(path, input);
        if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
        if (path == root) {
          await message('Invitation valable 24 h', [
            txt(
              'Communiquez ce code en privé à la personne choisie. Il ne sera affiché qu’une fois.',
            ),
            space,
            SelectableText(
              data['code'],
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 19,
                color: green,
              ),
            ),
            space,
            txt(
              'Dossier • ${data["id"].toString().substring(0, 8)}',
              14,
              muted,
            ),
          ]);
        } else if (input == null) {
          await message('Bilan des 30 derniers jours', [
            bold('Séances terminées • ${data["completed"]}'),
            gap,
            txt('Avec évaluation • ${data["assessed"]}'),
            space,
            txt('Actualisé le ${dateStr(data["updated"])} UTC', 13, muted),
          ]);
        }
      }
      if (!mounted) return;
      page = await widget.api.call(root) as Data;
    } on SessionExpired {
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      page = null;
      error = e is String
          ? e
          : 'Connexion interrompue. Actualisez les accès avant de recommencer.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> ask([Data? child]) async {
    final invite = child != null;
    String value = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          invite
              ? 'Inviter pour ${child["nickname"]}'
              : 'Accepter une invitation',
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              txt(
                invite
                    ? 'Confirmez que cette personne est habilitée. Elle pourra consulter pendant 30 jours uniquement les nombres de séances terminées et évaluées pour cet enfant. Aucun SMS ne sera envoyé.'
                    : 'Seul le compte parent lié au numéro invité peut accepter le code. Vous pourrez consulter les compteurs de séances pendant 30 jours.',
                14,
              ),
              space,
              TextField(
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: invite
                    ? TextInputType.phone
                    : TextInputType.visiblePassword,
                obscureText: !invite,
                onChanged: (v) => value = v.trim(),
                decoration: InputDecoration(
                  labelText: invite ? 'Téléphone (+225)' : 'Code privé',
                ),
              ),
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
            child: Text(invite ? 'Créer le code' : 'Accepter'),
          ),
        ],
      ),
    );
    if (!mounted || ok != true) return;
    await load(
      path: invite ? root : '$root/accept',
      input: invite ? {'child': child['id'], 'phone': value} : {'code': value},
    );
  }

  Future<void> remove(Data row) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Mettre fin au partage ?'),
        content: const Text(
          'L’accès et son code seront immédiatement invalidés. Une nouvelle invitation sera nécessaire.',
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
    if (mounted && ok == true)
      await load(path: '$root/${row["id"]}', input: {'action': 'revoke'});
  }

  Widget item(Data row) => panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        badge(
          row['active'] ? 'Lecture seule' : 'En attente',
          icon: Icons.lock_outline,
        ),
        gap,
        bold(
          row['owned']
              ? '${row["nickname"]} · ${row["grade"]}'
              : 'Partage reçu',
        ),
        txt('Dossier • ${row["id"].toString().substring(0, 8)}', 14, muted),
        txt('Fin le ${dateStr(row["expires"])} UTC', 14, muted),
        gap,
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            if (row['active'])
              button(
                'Lire le bilan',
                busy ? null : () => load(path: '$root/${row["id"]}'),
              ),
            TextButton(
              onPressed: busy ? null : () => remove(row),
              child: Text(
                row['owned'] ? 'Retirer l’accès' : 'Quitter le partage',
              ),
            ),
          ],
        ),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 700),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                bold('Suivi familial partagé', 22, Colors.white),
                gap,
                txt(
                  'Un second responsable par enfant. Seuls les compteurs de séances des 30 derniers jours sont visibles. Vous pouvez retirer l’accès à tout moment.',
                  15,
                  mint,
                ),
              ],
            ),
            color: green,
          ),
          space,
          if (busy && ModalRoute.of(context)?.isCurrent == true)
            const LinearProgressIndicator(),
          if (error != null) Semantics(liveRegion: true, child: txt(error!)),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              button(
                'J’ai un code',
                busy ? null : () => ask(),
                icon: Icons.key,
              ),
              TextButton.icon(
                onPressed: busy ? null : load,
                icon: const Icon(Icons.refresh),
                label: const Text('Actualiser'),
              ),
            ],
          ),
          if (page case final Data data) ...[
            space,
            bold('Accès et invitations', 18),
            gap,
            if ((data['items'] as List).isEmpty)
              txt('Aucun partage en cours.', 15, muted),
            for (final row in data['items']) ...[item(row), gap],
            space,
            bold('Inviter un responsable', 18),
            gap,
            if ((data['children'] as List).isEmpty)
              txt(
                'Ajoutez un enfant depuis votre compte pour créer une invitation.',
                15,
                muted,
              ),
            for (final child in data['children']) ...[
              button(
                '${child["nickname"]} · ${child["grade"]}',
                busy ? null : () => ask(child),
                secondary: true,
                icon: Icons.person_add_alt,
              ),
              gap,
            ],
          ],
        ],
      ),
    ),
  );
}
