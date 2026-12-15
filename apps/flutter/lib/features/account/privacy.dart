part of '../../main.dart';

extension PrivacyPanel on AppState {
  Future<void> sessionsPanel() async {
    final rows = await api.call('me/sessions') as List;
    final selected = await sheet<String>(
      'Sessions ouvertes',
      (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          txt(
            'Vérifiez les heures de connexion à Abidjan. Fermer une session coupe aussi son partage de position.',
            14,
            muted,
          ),
          space,
          for (final x in rows) ...[
            panel(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  bold(x['current'] ? 'Cet appareil' : 'Autre session'),
                  txt('Ouverte le ${dateStr(x['created'])}'),
                  txt('Expire le ${dateStr(x['expires'])}', 14, muted),
                  if (!x['current']) ...[
                    gap,
                    button(
                      'Fermer la session',
                      () => Navigator.pop(ctx, x['id']),
                      secondary: true,
                    ),
                  ],
                ],
              ),
            ),
            gap,
          ],
        ],
      ),
    );
    if (selected == null) return;
    await api.call('me/sessions/$selected', {}, 'DELETE');
    say('Session fermée.');
  }

  Future<void> privacyPanel() async {
    final info = await api.call('me/privacy');
    String? exportId;
    final action = await sheet<String>(
      'Mes données',
      (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          txt(info['retention']),
          space,
          txt(
            'Quand l’assistance a répondu à votre demande d’export, ouvrez le dossier ici et confirmez votre identité avec un nouveau code. Aucun fichier ne sera envoyé par e-mail.',
            14,
            muted,
          ),
          space,
          for (final r in info['requests']) ...[
            panel(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  bold(
                    r['kind'] == 'export'
                        ? 'Export des données'
                        : 'Fermeture du compte',
                  ),
                  txt("${dateStr(r['created'])} · ${r['state']}", 14, green),
                  SelectableText(r['id']),
                  if (r['decision'] != '') txt(r['decision']),
                  if (canOpenExport(r)) ...[
                    gap,
                    button('Accéder à mes données', () {
                      exportId = r['id'];
                      Navigator.pop(ctx, 'open');
                    }),
                  ],
                ],
              ),
            ),
            gap,
          ],
          for (final kind in ['export', 'fermeture'])
            if (!info['requests'].any(
              (x) => x['kind'] == kind && x['state'] != 'Réponse transmise',
            )) ...[
              button(
                kind == 'export'
                    ? 'Demander un export'
                    : 'Demander la fermeture',
                () => Navigator.pop(ctx, kind),
                secondary: kind == 'fermeture',
              ),
              gap,
            ],
        ],
      ),
    );
    if (action == null) return;
    if (action == 'open') {
      final result = await sheet<String>(
        'Mon export privé',
        (_) => PrivacyExport(api: api, requestId: exportId!),
      );
      if (result == 'expired') throw SessionExpired();
      return;
    }
    final verification = await api.call('me/privacy/challenge', {
      'kind': action,
    });
    requireSms(verification);
    final data = await form(
      'Confirmer la demande',
      {'code': 'Code à six chiffres'},
      note:
          'Demande de type $action. Entrez le code reçu par SMS. Valable 5 minutes.',
      action: 'Transmettre à l’assistance',
    );
    if (data == null) return;
    final receipt = await api.call('me/privacy', {...data, 'kind': action});
    await sheet(
      'Demande enregistrée',
      (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          txt('Retrouvez la réponse dans Mon compte, puis Mes données.'),
          space,
          SelectableText(receipt['id']),
        ],
      ),
    );
  }

  Future<void> privacyQueue() async {
    final cases = await api.call('admin/privacy') as List;
    final selected = await sheet<Data>(
      'Demandes de confidentialité',
      (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (cases.isEmpty) txt('Aucune demande attribuée.'),
          for (final r in cases) ...[
            panel(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  bold(
                    r['kind'] == 'export'
                        ? 'Export des données'
                        : 'Fermeture du compte',
                  ),
                  txt(r['id'], 13, muted),
                  txt("${dateStr(r['created'])} · ${r['state']}"),
                  if (r['decision'] != '') txt(r['decision']),
                  if (r['state'] != 'Réponse transmise') ...[
                    gap,
                    button('Traiter', () => Navigator.pop(ctx, r)),
                  ],
                ],
              ),
            ),
            gap,
          ],
        ],
      ),
    );
    if (selected == null) return;
    final state = await choose('Suivi', ['En cours', 'Réponse transmise']);
    if (state == null) return;
    final data = await form(
      'Répondre',
      {'decision': 'Réponse visible par le demandeur'},
      note:
          'Ne joignez aucune donnée privée ici. Pour un export, « Réponse transmise » permet au demandeur de récupérer ses données après vérification. Aucun effacement automatique.',
    );
    if (data != null) {
      await api.call("admin/privacy/${selected['id']}", {
        ...data,
        'state': state,
        'version': selected['version'],
      });
      say('Réponse enregistrée.');
    }
  }
}
