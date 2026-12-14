import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

/// Feuille de candidature. Les modifications locales ne quittent pas la mémoire
/// avant un enregistrement explicite ou le passage à l’étape suivante.
class ApplicationForm extends StatefulWidget {
  const ApplicationForm({super.key, required this.api, required this.me});
  final Api api;
  final Data me;

  @override
  State<ApplicationForm> createState() => _ApplicationFormState();
}

class _ApplicationFormState extends State<ApplicationForm> {
  static const route = 'me/application-draft';
  static const captions = {
    'name': 'Prénom et initiale',
    'language': 'Langues',
    'bio': 'Présentation',
  };
  static const limits = {'name': 40, 'language': 100, 'bio': 500};
  final fields = {for (final k in captions.keys) k: TextEditingController()};
  final form = GlobalKey<FormState>();
  late final String session;
  int step = 0, version = 0;
  bool loading = true,
      working = false,
      dirty = false,
      uncertain = false,
      conflict = false;
  String? error;
  Data get values => {
    for (final pair in fields.entries) pair.key: pair.value.text.trim(),
  };

  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
    loadDraft();
  }

  @override
  void dispose() {
    for (final controller in fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<Data> request(String url, [Data? data, String? method]) async {
    if (session != widget.api.sessionId) throw SessionExpired();
    final value = await widget.api.call(url, data, method);
    if (session != widget.api.sessionId) throw SessionExpired();
    return value as Data;
  }

  Future<void> run(Future<void> Function() task) async {
    if (working) return;
    setState(() {
      working = true;
      error = null;
    });
    try {
      await task();
    } on SessionExpired {
      if (mounted) Navigator.pop(context, 'expired');
    } catch (e) {
      if (mounted) {
        if (e is String &&
            RegExp(
              "brouillon|version|modifi",
              caseSensitive: false,
            ).hasMatch(e))
          conflict = true;
        error = e is String
            ? e
            : 'Connexion interrompue. Réessayez sans fermer cette fenêtre.';
      }
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  void apply(Data draft) {
    version = draft['version'] as int;
    final source = version == 0 ? widget.me : draft;
    for (final k in fields.keys) {
      fields[k]!.text = source[k] ?? '';
    }
    step =
        version > 0 &&
            fields['name']!.text.isNotEmpty &&
            fields['language']!.text.isNotEmpty
        ? 1
        : 0;
    loading = dirty = uncertain = conflict = false;
  }

  Future<void> loadDraft() => run(() async {
    final draft = await request(route);
    if (mounted) apply(draft);
  });

  Future<void> save({bool advance = false}) => run(() async {
    if (advance && !(form.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    final copy = values;
    if (uncertain) {
      // La réponse d’un PUT peut se perdre après validation serveur.
      final current = await request(route);
      if (!mounted) return;
      if (current['version'] != version) {
        if (current['version'] > 0 &&
            copy.keys.every((k) => copy[k] == current[k])) {
          version = current['version'];
          dirty = false;
        } else {
          conflict = true;
          error =
              'Ce brouillon a changé dans une autre session. Vos saisies restent ici. Recharger remplace les champs par la version du serveur.';
          return;
        }
      }
      uncertain = false;
    }
    if (version == 0 || dirty) {
      uncertain = true;
      final result = await request(route, {...copy, 'version': version}, 'PUT');
      if (!mounted) return;
      version = result['version'];
      dirty = uncertain = false;
    }
    if (advance) step++;
  });

  Future<void> submit() => run(() async {
    final latest = await request(route);
    if (!mounted) return;
    if (latest['version'] != version) {
      conflict = true;
      error = latest['version'] == 0
          ? 'Ce brouillon n’est plus disponible. Fermez cette fenêtre et vérifiez le statut du dossier.'
          : 'Le brouillon a changé. Rechargez puis relisez le dossier.';
      return;
    }
    try {
      await request('tutors/applications', {
        ...values,
        'draft_version': version,
      });
    } on SessionExpired {
      rethrow;
    } catch (e) {
      if (e is String) rethrow;
      throw 'Envoi non confirmé. Vérifiez le statut du dossier avant de réessayer.';
    }
    if (mounted) Navigator.pop(context, 'sent');
  });

  Widget input(String k) => TextFormField(
    key: ValueKey(k),
    controller: fields[k],
    readOnly: working,
    maxLength: limits[k],
    minLines: k == 'bio' ? 4 : 1,
    maxLines: k == 'bio' ? 8 : 1,
    decoration: InputDecoration(labelText: captions[k]),
    onChanged: (_) {
      if (!dirty) setState(() => dirty = true);
    },
    validator: (s) => s == null || s.trim().isEmpty
        ? 'Champ obligatoire pour continuer.'
        : null,
  );

  @override
  Widget build(BuildContext context) {
    final ready = !working && !conflict;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (working)
          const LinearProgressIndicator(
            semanticsLabel: 'Synchronisation du dossier',
          ),
        if (!loading) ...[
          space,
          bold(
            [
              '1 sur 3 · Identité',
              '2 sur 3 · Expérience',
              '3 sur 3 · Aperçu',
            ][step],
            18,
          ),
          gap,
          Semantics(
            liveRegion: true,
            child: txt(
              dirty
                  ? 'Modifications non enregistrées'
                  : version > 0
                  ? 'Brouillon privé enregistré · v$version'
                  : 'Vos informations restent privées jusqu’à l’envoi du dossier.',
              14,
              muted,
            ),
          ),
          space,
          if (step < 2) ...[
            txt(
              step == 0
                  ? 'Utilisez votre prénom et l’initiale de votre nom. Précisez les langues dans lesquelles vous pouvez expliquer un cours.'
                  : 'Décrivez votre méthode et les niveaux enseignés. Évitez toute coordonnée et toute information sur vos élèves.',
              14,
              muted,
            ),
            space,
            Form(
              key: form,
              child: Column(
                children: [
                  if (step == 0) ...[
                    input('name'),
                    gap,
                    input('language'),
                  ] else
                    input('bio'),
                ],
              ),
            ),
            txt(
              'Enregistrez même une saisie incomplète pour la reprendre plus tard. Le profil publié reste inchangé.',
              14,
              muted,
            ),
          ] else ...[
            for (final k in captions.keys) ...[
              bold(captions[k]!, 14, green),
              txt(values[k]),
              space,
            ],
            panel(
              txt(
                'Après envoi, votre profil sera retiré des nouvelles recherches pendant la vérification. Les justificatifs se déposent séparément dans Compte.',
                14,
              ),
              color: warm,
              padding: 12,
            ),
          ],
        ],
        if (error != null) ...[
          space,
          Semantics(
            liveRegion: true,
            child: txt(error!, 14, const Color(0xffa12a34)),
          ),
        ],
        space,
        if (conflict || (loading && !working))
          button(
            conflict ? 'Recharger le brouillon' : 'Réessayer',
            working ? null : loadDraft,
          )
        else if (!loading) ...[
          if (step < 2) ...[
            button(
              step == 0 ? 'Enregistrer et continuer' : 'Enregistrer et relire',
              ready ? () => save(advance: true) : null,
            ),
            gap,
            button(
              'Enregistrer le brouillon',
              ready && (dirty || version == 0) ? () => save() : null,
              secondary: true,
            ),
          ] else
            button('Confirmer et envoyer', ready ? submit : null),
          if (step > 0) ...[
            gap,
            button(
              step == 2 ? 'Modifier le dossier' : 'Retour',
              ready
                  ? () => setState(() {
                      step = 0;
                      error = null;
                    })
                  : null,
              secondary: true,
            ),
          ],
        ],
      ],
    );
  }
}
