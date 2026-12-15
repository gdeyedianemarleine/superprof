# V11 · Planification, évaluations et justificatif

## Séances à domicile

[Choisir des semaines](v11-weekly.png) · [Vérifier la sélection](v11-review.png) · [Répondre à un report](v11-report.png) · [Consulter la progression](v11-scores.png)

Le pilote propose les quatre semaines suivant un rendez-vous confirmé à venir. Le parent peut sélectionner une à quatre dates. Le serveur contrôle les agendas, le déplacement, le tarif, l’élève et le lieu avant de créer des demandes. Si une date sélectionnée devient indisponible, tout le lot est annulé. Il faut actualiser et choisir de nouveau. Une répétition ne recopie ni l’objectif scolaire, ni l’accord sur les coordonnées, ni la demande exceptionnelle de cours en ligne. Chaque demande reste à domicile et exige sa propre confirmation. L’envoi ne déclenche aucun paiement.

Le report est proposé par l’un des deux adultes et accepté ou refusé par l’autre. L’auteur peut le retirer. Le nouvel horaire proposé ne réserve aucune place. La proposition expire au premier des deux horaires. En cas d’accord, le serveur contrôle de nouveau les comptes, l’offre, le prix et les disponibilités, déplace les allocations des deux agendas dans la même transaction et recalcule les rappels. Les demandes hebdomadaires déjà envoyées gardent leur date. Un aperçu antérieur au report doit être actualisé.

## Évaluations

Une séance terminée peut recevoir une seule note confirmée par le répétiteur. Le pilote accepte les barèmes sur 10, 20 ou 100 avec deux décimales au maximum. Le commentaire obligatoire est limité à 400 caractères et filtré. Les écarts en points portent uniquement sur le même enfant, la même matière et le même barème, par date du cours. L’enseignant voit seulement les évaluations de ses séances. Les données d’un répétiteur bloqué sont exclues de l’historique. Les notes et commentaires ne figurent ni dans la liste générale des séances ni dans les reçus techniques de rejeu. L’historique du pilote est chargé en entier.

## Justificatif de paiement

Le justificatif texte reprend la référence unique du règlement MINPROF, la date de séance, l’heure de confirmation serveur, le montant en XOF et le moyen de paiement. Le serveur exige la session SMS du parent propriétaire, une séance terminée, une confirmation Jèko cohérente avec le montant du devis et son événement de confirmation. Une déclaration de paiement direct, un retour navigateur, un état en attente, un litige ouvert ou un compte fictif ne donnent pas accès à ce document.

Ce justificatif ne vaut ni facture fiscale ni preuve de reversement. Le test utilise une réponse simulée du prestataire. Aucun encaissement, remboursement, envoi externe ou accès marchand réel. Les essais sur téléphones physiques et le téléchargement de bout en bout avec un règlement réel restent à effectuer.

## Reproduire le parcours Chromium

Utiliser une base PostgreSQL/PostGIS dédiée vide `minprof_ui11`, un cache de test et une compilation Web récente. Depuis la racine avec l’environnement Python actif, lancer dans un terminal dédié les commandes suivantes.

```sh
cd apps/services/api
export DB_NAME=minprof_ui11 MINPROF_ENV=test
python manage.py migrate
python manage.py shell < ../../tests/dashboard_data.py
uvicorn core.asgi:application --host 127.0.0.1 --port 3211 --no-access-log
```

Dans un autre terminal, lancer `python tests/lessons11_web.py` depuis la racine. Les données sont fictives. Le répétiteur propose un report par API, le parent l’accepte sur le Web à 390 px, sélectionne deux semaines et vérifie le récapitulatif sans envoyer le lot. Le scénario vérifie ensuite la progression de 12 à 16 sur 20. Les tests API couvrent l’envoi des dates, la concurrence, les conflits et les rejouements.

## Résultats

227 tests Django et 111 tests Flutter réussis, analyse Flutter sans anomalie, compilation Web locale et parcours Chromium réussis. Les migrations 0016 et 0017 sont appliquées sur le pilote. Les 70 chemins du contrat OpenAPI ont été synchronisés. La compilation à distance est suivie dans [GitHub Actions](https://github.com/gdeyedianemarleine/superprof/actions/workflows/flutter.yml).
