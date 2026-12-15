import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr/qr.dart';
import '../../network.dart';
import '../../ui.dart';

part 'tutor_qr.dart';

String publicWebLink(Api api, String path, Map<String, String> query) {
  final base = Uri.tryParse(api.origin);
  if (base == null ||
      base.scheme != 'https' ||
      base.userInfo.isNotEmpty ||
      base.host.isEmpty)
    return '';
  return base
      .replace(path: path, queryParameters: query, fragment: null)
      .toString();
}

Widget _courses(List rows) {
  final courses = <String, List<String>>{};
  for (final item in rows) {
    courses.putIfAbsent(item['subject'], () => []).add(item['grade']);
  }
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final e in courses.entries) ...[
        space,
        panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              bold(e.key, 17),
              gap,
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [for (final grade in e.value) badge(grade)],
              ),
            ],
          ),
        ),
      ],
    ],
  );
}

class TutorLinkDesk extends StatefulWidget {
  const TutorLinkDesk({super.key, required this.api});
  final Api api;

  @override
  State<TutorLinkDesk> createState() => _TutorLinkDeskState();
}

class _TutorLinkDeskState extends State<TutorLinkDesk> {
  bool busy = false;
  Data? data;
  String error = '';
  late final session = widget.api.sessionId;

  @override
  void initState() {
    super.initState();
    read();
  }

  Future<void> read([bool? publish]) async {
    if (busy) return;
    final version = data?['version'];
    setState(() {
      busy = true;
      error = '';
      data = null;
    });
    try {
      if (session != widget.api.sessionId) throw SessionExpired();
      final result = await widget.api.call(
        'me/tutor-link',
        publish == null ? null : {'version': version, 'publish': publish},
      );
      if (session != widget.api.sessionId) throw SessionExpired();
      data = result;
    } on SessionExpired {
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      error = e is String ? e : 'Lecture impossible. Vérifiez votre connexion.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> change(bool publish) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          !publish
              ? 'Désactiver le lien ?'
              : 'Partager mes matières et niveaux ?',
        ),
        content: SingleChildScrollView(
          child: Text(
            publish
                ? 'Toute personne ayant ce lien ou ce QR code pourra consulter et partager les matières et les classes de vos offres actives, même après leur mise à jour. Aucun nom, tarif ou contact ne sera publié. Les anciens liens et codes cesseront de fonctionner.'
                : 'Le lien actuel et son QR code cesseront de fonctionner. Votre fiche professionnelle restera visible dans les recherches autorisées.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(publish ? 'Autoriser le partage' : 'Désactiver'),
          ),
        ],
      ),
    );
    if (mounted && ok == true) await read(publish);
  }

  @override
  Widget build(BuildContext context) {
    final link =
        data?['active'] == true &&
            session == widget.api.sessionId &&
            (data?['items'] as List?)?.isNotEmpty == true
        ? _catalogLink(widget.api, data?['key'])
        : '';
    return _Page(
      children: [
        bold('Votre catalogue public', 22),
        gap,
        txt(
          'Ce partage facultatif est indépendant de votre fiche professionnelle. Vous pouvez le retirer à tout moment. La mise en privé de la fiche le désactive.',
          14,
          muted,
        ),
        space,
        if (busy) const LinearProgressIndicator(),
        if (error.isNotEmpty) ...[
          txt(error),
          TextButton(onPressed: read, child: const Text('Actualiser')),
        ],
        if (data case final Data row) ...[
          if (link.isNotEmpty) ...[
            panel(
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SelectableText(link),
                  gap,
                  button('Copier le lien', () {
                    if (session == widget.api.sessionId)
                      _copyLink(context, link);
                  }, icon: Icons.copy_outlined),
                  gap,
                  button(
                    'Afficher le QR code',
                    () {
                      if (session == widget.api.sessionId)
                        _showCode(context, link);
                    },
                    secondary: true,
                    icon: Icons.qr_code_2,
                  ),
                ],
              ),
              color: mint,
            ),
            gap,
          ],
          if ((row['items'] as List).isEmpty)
            txt(
              'Publiez votre fiche et une offre active avec une classe reconnue pour partager votre catalogue.',
            )
          else if (_canShare(widget.api))
            button(
              row['active'] ? 'Remplacer le lien' : 'Créer mon lien public',
              () => change(true),
              secondary: row['active'],
              icon: Icons.link,
            )
          else
            txt('Un domaine HTTPS est requis pour le partage.'),
          if (row['active'])
            TextButton(
              onPressed: () => change(false),
              child: const Text('Désactiver le lien'),
            ),
          _courses(row['items']),
        ],
      ],
    );
  }
}

class PublicTutor extends StatefulWidget {
  const PublicTutor({
    super.key,
    required this.api,
    required this.token,
    required this.browse,
  });
  final Api api;
  final String token;
  final VoidCallback browse;
  @override
  State<PublicTutor> createState() => _PublicTutorState();
}

class _PublicTutorState extends State<PublicTutor> {
  List? items;
  bool loading = true;
  int revision = 0;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didUpdateWidget(PublicTutor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.token != oldWidget.token || widget.api != oldWidget.api) load();
  }

  Future<void> load() async {
    final request = ++revision;
    setState(() {
      loading = true;
      items = null;
    });
    try {
      if (!_validKey(widget.token)) return;
      final result = await widget.api.call('public/tutor?key=${widget.token}');
      if (request == revision) items = result['items'];
    } catch (_) {
      if (request == revision) items = null;
    } finally {
      if (mounted && request == revision) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => _Page(
    children: [
      if (loading)
        const LinearProgressIndicator()
      else if (items?.isNotEmpty == true) ...[
        badge('Répétiteur validé', icon: Icons.verified_outlined),
        space,
        bold('Cours à domicile', 24),
        gap,
        txt(
          'Ce répétiteur partage les matières et les classes de ses offres actives. Ses coordonnées restent privées.',
          15,
          muted,
        ),
        _courses(items!),
        if (_catalogLink(widget.api, widget.token) case final link
            when link.isNotEmpty) ...[
          space,
          button(
            'Partager cette fiche',
            () => _showCode(context, link),
            secondary: true,
            icon: Icons.qr_code_2,
          ),
        ],
      ] else ...[
        bold('Fiche indisponible', 22),
        gap,
        txt(
          'Vérifiez le lien ou demandez au répétiteur de vous en transmettre un nouveau.',
        ),
        if (widget.token.isNotEmpty)
          TextButton(onPressed: load, child: const Text('Réessayer')),
      ],
      space,
      button('Explorer les matières', widget.browse, icon: Icons.search),
    ],
  );
}

class _Page extends StatelessWidget {
  const _Page({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 680),
      child: ListView(padding: const EdgeInsets.all(20), children: children),
    ),
  );
}
