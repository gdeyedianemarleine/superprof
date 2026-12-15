import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';
import 'public_tutor.dart';

const _labels = {
  'title': ('Titre', 80),
  'presentation': ('Présentation', 500),
  'years': ('Expérience en années', 2),
  'degree': ('Diplômes', 120),
  'certifications': ('Certifications', 180),
  'methods': ('Méthodes pédagogiques', 400),
  'streams': ('Séries enseignées', 100),
  'languages': ('Langues de travail', 100),
  'career': ('Parcours professionnel', 400),
};

class ProfessionalCard extends StatelessWidget {
  final Data fields;
  const ProfessionalCard({super.key, required this.fields});
  @override
  Widget build(BuildContext context) => panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bold(
          fields['title'] == '' ? 'Profil professionnel' : fields['title'],
          18,
          green,
        ),
        txt('Informations déclarées par le répétiteur', 13, muted),
        for (final e in _labels.entries.skip(1))
          if (fields[e.key] != null && fields[e.key] != '') ...[
            gap,
            bold(e.value.$1, 14),
            txt('${fields[e.key]}', 14, muted),
          ],
      ],
    ),
    padding: 14,
    color: paper,
  );
}

class ProfessionalDesk extends StatefulWidget {
  const ProfessionalDesk({super.key, required this.api});
  final Api api;
  @override
  State<ProfessionalDesk> createState() => _ProfessionalDeskState();
}

class _ProfessionalDeskState extends State<ProfessionalDesk> {
  final controls = {for (final k in _labels.keys) k: TextEditingController()};
  final scroll = ScrollController();
  Data? data;
  bool waiting = false;
  String? error;
  @override
  void initState() {
    super.initState();
    request();
  }

  @override
  void dispose() {
    for (final c in controls.values) {
      c.dispose();
    }
    scroll.dispose();
    super.dispose();
  }

  Future<void> request([Data? payload]) async {
    if (waiting) return;
    setState(() {
      waiting = true;
      error = null;
    });
    try {
      final result =
          await widget.api.call(
                'me/professional',
                payload,
                payload != null ? 'PUT' : null,
              )
              as Data;
      if (!mounted) return;
      data = result;
      for (final entry in controls.entries) {
        entry.value.text = result['fields'][entry.key]?.toString() ?? '';
      }
      if (payload != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result['published']
                  ? 'Fiche publiée'
                  : 'Fiche enregistrée en privé',
            ),
          ),
        );
      }
    } on SessionExpired {
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      error = e is String ? e : 'Connexion interrompue. Réessayez.';
    } finally {
      if (mounted) {
        setState(() => waiting = false);
        if (scroll.hasClients) scroll.jumpTo(0);
      }
    }
  }

  Future<void> save(bool publish) async {
    final years = controls['years']!.text.trim();
    if (years.isNotEmpty &&
        (!RegExp(r'^[0-9]{1,2}$').hasMatch(years) || int.parse(years) > 80)) {
      setState(() => error = 'Indiquez de 0 à 80 années.');
      scroll.jumpTo(0);
      return;
    }
    final fields = <String, dynamic>{
      for (final c in controls.entries) c.key: c.value.text.trim(),
      'years': int.tryParse(years),
    };
    if (publish || data!['published']) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(publish ? 'Aperçu côté parent' : 'Retirer la fiche ?'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (publish) ...[
                  txt(
                    'La fiche sera visible avec vos offres pour les familles autorisées. Vérifiez qu’elle ne contient aucune donnée personnelle.',
                  ),
                  gap,
                  ProfessionalCard(fields: fields),
                ] else
                  txt(
                    'Les offres restent actives. Seule cette fiche complémentaire redevient privée.',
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
              child: Text(publish ? 'Publier' : 'Retirer'),
            ),
          ],
        ),
      );
      if (!mounted || ok != true) return;
    }
    await request({
      'fields': fields,
      'version': data!['version'],
      'published': publish,
    });
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    controller: scroll,
    padding: const EdgeInsets.all(16),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (waiting) const LinearProgressIndicator(),
            if (error != null) ...[
              Semantics(liveRegion: true, child: txt(error!)),
              TextButton(
                onPressed: waiting ? null : () => request(),
                child: const Text('Recharger la fiche enregistrée'),
              ),
            ],
            if (data case final Data row) ...[
              panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    bold(
                      row['published'] ? 'Fiche publiée' : 'Fiche privée',
                      20,
                      Colors.white,
                    ),
                    gap,
                    txt("Profil complété à ${row['completion']} %", 14, mint),
                    gap,
                    LinearProgressIndicator(
                      value: row['completion'] / 100,
                      color: mint,
                      backgroundColor: Colors.white24,
                    ),
                    space,
                    txt(
                      "${row['stats']['offers']} offre(s) active(s) · ${row['stats']['lessons']} séance(s) terminée(s)",
                      14,
                      Colors.white,
                    ),
                  ],
                ),
                color: green,
              ),
              space,
              txt(
                'Pour publier, précisez le titre, la présentation et vos méthodes. Évitez les noms, coordonnées et adresses. Limite de 8 chiffres au total hors expérience.',
                14,
                muted,
              ),
              if (row['published']) ...[
                gap,
                OutlinedButton.icon(
                  onPressed: waiting
                      ? null
                      : () async {
                          final expired = await Navigator.push<bool>(
                            context,
                            MaterialPageRoute(
                              builder: (_) => Scaffold(
                                appBar: AppBar(
                                  title: const Text('Lien public'),
                                ),
                                body: SafeArea(
                                  child: TutorLinkDesk(api: widget.api),
                                ),
                              ),
                            ),
                          );
                          if (mounted && expired == true)
                            Navigator.pop(this.context, true);
                        },
                  icon: const Icon(Icons.link),
                  label: const Text('Gérer mon lien public'),
                ),
              ],
              if (!row['approved']) ...[
                gap,
                bold(
                  'Publication possible après validation de la candidature.',
                  14,
                ),
              ],
              space,
              for (final field in _labels.entries) ...[
                TextField(
                  controller: controls[field.key],
                  enabled: !waiting,
                  maxLength: field.value.$2,
                  keyboardType: field.key == 'years'
                      ? TextInputType.number
                      : TextInputType.text,
                  maxLines: field.value.$2 > 120 ? 3 : 1,
                  decoration: InputDecoration(labelText: field.value.$1),
                ),
                gap,
              ],
              if (row['approved']) ...[
                button(
                  'Prévisualiser avant publication',
                  waiting ? null : () => save(true),
                  icon: Icons.visibility_outlined,
                ),
                gap,
              ],
              button(
                row['published']
                    ? 'Retirer et enregistrer en privé'
                    : 'Enregistrer en privé',
                waiting ? null : () => save(false),
                secondary: true,
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
